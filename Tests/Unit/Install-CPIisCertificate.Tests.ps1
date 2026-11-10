BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Write-CPLog.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Targets\IIS.ps1"

    # Lege versie van een cmdlet uit de module IISAdministration, die op WEB1 bestaat
    # maar niet op deze pc of de CI-server.
    function Get-IISServerManager { }

    $script:oldThumbprint = 'A' * 40
    $script:newThumbprint = 'B' * 40

    function New-IssuedCertificate {
        $pfx = Join-Path -Path $TestDrive -ChildPath 'fullchain.pfx'
        Set-Content -Path $pfx -Value 'nep'
        [PSCustomObject]@{
            PSTypeName  = 'CertPilot.IssuedCertificate'
            Thumbprint  = $script:newThumbprint.ToLowerInvariant()
            PfxPath     = $pfx
            PfxPassword = (ConvertTo-SecureString 'geheim' -AsPlainText -Force)
        }
    }

    function ConvertTo-HashBytes([string]$Hex) {
        [byte[]]($Hex -split '(..)' | Where-Object { $_ } | ForEach-Object { [Convert]::ToByte($_, 16) })
    }

    # Een nagebootste ServerManager van IIS: sites met bindings en een CommitChanges.
    function New-FakeServerManager {
        param([object[]]$Sites)
        $manager = [PSCustomObject]@{ Sites = $Sites }
        $manager | Add-Member -MemberType ScriptMethod -Name CommitChanges -Value { $script:commits++ }
        $manager
    }

    function New-FakeBinding {
        param([string]$Protocol = 'https', [string]$Information, [string]$Thumbprint)
        [PSCustomObject]@{
            Protocol             = $Protocol
            BindingInformation   = $Information
            CertificateHash      = $(if ($Thumbprint) { ConvertTo-HashBytes $Thumbprint } else { $null })
            CertificateStoreName = 'My'
        }
    }
}

Describe 'Install-CPIisCertificate' {
    BeforeEach {
        $script:certificate = New-IssuedCertificate
        $script:calls = New-Object System.Collections.Generic.List[string]
        $script:switchResult = @([PSCustomObject]@{ SiteName = 'ok-01'; BindingInformation = '*:443:ok-01.certpilot.local'; Address = '*'; Port = 443; HostName = 'ok-01.certpilot.local' })
        $script:mismatches = @()
        $script:removeResult = $true

        Mock Write-CPLog { }
        Mock New-PSSession { [PSCustomObject]@{ Id = 7; ComputerName = $ComputerName } }
        Mock Remove-PSSession -RemoveParameterType Session { }
        Mock Invoke-Command -RemoveParameterType Session {
            $text = $ScriptBlock.ToString()
            switch -Regex ($text) {
                'CertPilot:import' { $script:calls.Add('import'); return 1 }
                'CertPilot:switch' { $script:calls.Add("switch $($ArgumentList[0].Substring(0,1))->$($ArgumentList[1].Substring(0,1))"); return $script:switchResult }
                'CertPilot:verify' { $script:calls.Add('verify'); return $script:mismatches }
                'CertPilot:remove' { $script:calls.Add('remove'); return $script:removeResult }
            }
        }
        $script:installParameters = @{ ComputerName = 'WEB1'; Certificate = $script:certificate; OldThumbprint = $script:oldThumbprint }
    }

    Context 'een geslaagde installatie' {
        It 'doorloopt de stappen in de juiste volgorde en sluit de sessie' {
            $null = Install-CPIisCertificate @installParameters
            $script:calls | Should -Be @('import', 'switch A->B', 'verify')
            Should -Invoke Remove-PSSession -Times 1 -Exactly
        }

        It 'geeft de PFX-bytes, het wachtwoord en de verwachte thumbprint mee aan de import' {
            $null = Install-CPIisCertificate @installParameters
            Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter {
                $ScriptBlock.ToString() -match 'CertPilot:import' -and
                ($ArgumentList[0] -is [byte[]]) -and [System.Text.Encoding]::ASCII.GetString($ArgumentList[0]).StartsWith('nep') -and
                $ArgumentList[1] -is [securestring] -and $ArgumentList[2] -eq $script:newThumbprint
            }
        }

        It 'controleert de omgezette bindings tegen het nieuwe certificaat' {
            $null = Install-CPIisCertificate @installParameters
            Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter {
                $ScriptBlock.ToString() -match 'CertPilot:verify' -and
                $ArgumentList[0][0].HostName -eq 'ok-01.certpilot.local' -and $ArgumentList[1] -eq $script:newThumbprint
            }
        }

        It 'geeft een CertPilot.InstallResult terug' {
            $result = Install-CPIisCertificate @installParameters
            $result.PSObject.TypeNames[0] | Should -Be 'CertPilot.InstallResult'
            $result.ComputerName | Should -Be 'WEB1'
            $result.Thumbprint | Should -Be $script:newThumbprint
            $result.Bindings | Should -Be @('ok-01 (*:443:ok-01.certpilot.local)')
            $result.OldCertificateRemoved | Should -BeFalse
        }

        It 'geeft Credential alleen door als die is opgegeven' {
            $adminCredential = New-Object System.Management.Automation.PSCredential ('CERTPILOT\admin', (ConvertTo-SecureString 'x' -AsPlainText -Force))
            $null = Install-CPIisCertificate @installParameters
            $null = Install-CPIisCertificate @installParameters -Credential $adminCredential
            Should -Invoke New-PSSession -Times 1 -Exactly -ParameterFilter { -not $PesterBoundParameters.ContainsKey('Credential') }
            Should -Invoke New-PSSession -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\admin' }
        }

        It 'verwijdert het oude certificaat alleen met -RemoveOldCertificate' {
            $result = Install-CPIisCertificate @installParameters -RemoveOldCertificate
            $script:calls[-1] | Should -Be 'remove'
            $result.OldCertificateRemoved | Should -BeTrue

            $script:calls.Clear()
            $null = Install-CPIisCertificate @installParameters
            $script:calls | Should -Not -Contain 'remove'
        }

        It 'logt dat het oude certificaat blijft als een andere binding het nog gebruikt' {
            $script:removeResult = $false
            $result = Install-CPIisCertificate @installParameters -RemoveOldCertificate
            $result.OldCertificateRemoved | Should -BeFalse
            Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Message -like '*blijft staan*' }
        }

        It 'waarschuwt als geen binding het oude certificaat gebruikte, en controleert of verwijdert dan niets' {
            $script:switchResult = @()
            $result = Install-CPIisCertificate @installParameters -RemoveOldCertificate -WarningVariable warnings -WarningAction SilentlyContinue
            "$warnings" | Should -BeLike '*geen enkele HTTPS-binding gebruikte*'
            $script:calls | Should -Not -Contain 'verify'
            $script:calls | Should -Not -Contain 'remove'
            $result.Bindings.Count | Should -Be 0
        }
    }

    Context 'fouten' {
        It 'zet de bindings terug als de controle een ander certificaat ziet' {
            $script:mismatches = @([PSCustomObject]@{ BindingInformation = '*:443:ok-01.certpilot.local'; Seen = $script:oldThumbprint; Problem = $null })
            { Install-CPIisCertificate @installParameters -RemoveOldCertificate } |
                Should -Throw -ExpectedMessage "Installatie op WEB1 mislukt: Controle mislukt, bindings teruggezet naar $($script:oldThumbprint): *:443:ok-01.certpilot.local toont $($script:oldThumbprint)"
            $script:calls | Should -Contain 'switch B->A'
            $script:calls | Should -Not -Contain 'remove'
            Should -Invoke Remove-PSSession -Times 1 -Exactly
        }

        It 'meldt het probleem als de controle geen verbinding kreeg' {
            $script:mismatches = @([PSCustomObject]@{ BindingInformation = '*:443:ok-01.certpilot.local'; Seen = $null; Problem = 'actively refused' })
            { Install-CPIisCertificate @installParameters } | Should -Throw -ExpectedMessage '*toont geen certificaat (actively refused)*'
        }

        It 'zet geen bindings om als de import mislukt, en sluit de sessie' {
            Mock Invoke-Command -RemoveParameterType Session -ParameterFilter { $ScriptBlock.ToString() -match 'CertPilot:import' } { throw 'Het PFX-bestand bevat C in plaats van B.' }
            { Install-CPIisCertificate @installParameters } | Should -Throw -ExpectedMessage 'Installatie op WEB1 mislukt: Het PFX-bestand bevat*'
            $script:calls | Should -Not -Contain 'switch A->B'
            Should -Invoke Remove-PSSession -Times 1 -Exactly
            Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' }
        }

        It 'geeft een duidelijke fout als de server niet bereikbaar is' {
            Mock New-PSSession { throw 'WinRM cannot complete the operation' }
            { Install-CPIisCertificate @installParameters } | Should -Throw -ExpectedMessage 'Installatie op WEB1 mislukt: WinRM cannot complete the operation'
            Should -Invoke Remove-PSSession -Times 0
        }

        It 'stopt voor er iets gebeurt als het PFX-bestand ontbreekt' {
            $script:certificate.PfxPath = Join-Path $TestDrive 'bestaatniet.pfx'
            { Install-CPIisCertificate @installParameters } | Should -Throw -ExpectedMessage 'PFX-bestand niet gevonden*'
            Should -Invoke New-PSSession -Times 0
        }

        It 'weigert een object dat geen CertPilot.IssuedCertificate is' {
            { Install-CPIisCertificate -ComputerName 'WEB1' -Certificate ([PSCustomObject]@{ Thumbprint = 'B' }) -OldThumbprint $script:oldThumbprint } | Should -Throw
        }

        It 'weigert een ongeldige oude thumbprint' {
            { Install-CPIisCertificate @installParameters -OldThumbprint 'geen-thumbprint' } | Should -Throw
        }
    }

    It 'doet niets met -WhatIf' {
        Install-CPIisCertificate @installParameters -WhatIf
        Should -Invoke New-PSSession -Times 0
    }

    Context 'het scriptblok dat controleert, lokaal uitgevoerd' {
        It 'meldt een binding waarop geen TLS-verbinding lukt' {
            # Een vrije poort zoeken: daar luistert zeker niets.
            $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
            $listener.Start(); $freePort = $listener.LocalEndpoint.Port; $listener.Stop()
            $script:switchResult = @([PSCustomObject]@{ SiteName = 'dicht'; BindingInformation = "*:$($freePort):"; Address = '*'; Port = $freePort; HostName = '' })
            Mock Invoke-Command -RemoveParameterType Session -ParameterFilter { $ScriptBlock.ToString() -match 'CertPilot:verify' } { & $ScriptBlock @ArgumentList }

            { Install-CPIisCertificate @installParameters } | Should -Throw -ExpectedMessage "*:$($freePort): toont geen certificaat (*"
            $script:calls | Should -Contain 'switch B->A'
        }
    }

    Context 'het scriptblok dat de bindings omzet, lokaal uitgevoerd' {
        BeforeEach {
            $script:commits = 0
            # Pester 6 voert een aanroep die niet aan een filter voldoet niet meer zelf uit; deze mocks geven ze door.
            Mock Import-Module { & (Get-Command -Name Import-Module -CommandType Cmdlet) @PesterBoundParameters }
            Mock Test-Path { & (Get-Command -Name Test-Path -CommandType Cmdlet) @PesterBoundParameters }
            Mock Remove-Item { & (Get-Command -Name Remove-Item -CommandType Cmdlet) @PesterBoundParameters }
            Mock Import-Module -ParameterFilter { $Name -eq 'IISAdministration' } { }
            # Voert alleen het switch- en remove-scriptblok echt uit, met de nagebootste ServerManager.
            Mock Invoke-Command -RemoveParameterType Session -ParameterFilter { $ScriptBlock.ToString() -match 'CertPilot:(switch|remove)' } { & $ScriptBlock @ArgumentList }
            Mock Test-Path -ParameterFilter { $LiteralPath -like 'Cert:*' } { $true }
            Mock Remove-Item -ParameterFilter { $LiteralPath -like 'Cert:*' } { }

            $script:sites = @(
                [PSCustomObject]@{ Name = 'ok-01'; Bindings = @(
                        (New-FakeBinding -Information '*:443:ok-01.certpilot.local' -Thumbprint $script:oldThumbprint)
                        (New-FakeBinding -Protocol 'http' -Information '*:80:')
                    )
                }
                [PSCustomObject]@{ Name = 'ipv6'; Bindings = @((New-FakeBinding -Information '[::1]:8443:' -Thumbprint $script:oldThumbprint)) }
                [PSCustomObject]@{ Name = 'ander'; Bindings = @((New-FakeBinding -Information '*:443:ander.certpilot.local' -Thumbprint ('C' * 40))) }
            )
            Mock Get-IISServerManager { New-FakeServerManager -Sites $script:sites }
        }

        It 'zet alleen de HTTPS-bindings met het oude certificaat om, in een CommitChanges' {
            $result = Install-CPIisCertificate @installParameters
            $result.Bindings | Should -Be @('ok-01 (*:443:ok-01.certpilot.local)', 'ipv6 ([::1]:8443:)')
            ([System.BitConverter]::ToString($script:sites[0].Bindings[0].CertificateHash) -replace '-') | Should -Be $script:newThumbprint
            ([System.BitConverter]::ToString($script:sites[2].Bindings[0].CertificateHash) -replace '-') | Should -Be ('C' * 40)
            $script:sites[0].Bindings[1].CertificateHash | Should -BeNullOrEmpty
            $script:commits | Should -Be 1
        }

        It 'geeft adres, poort en hostnaam door aan de controle, ook bij IPv6' {
            $null = Install-CPIisCertificate @installParameters
            Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter {
                $ScriptBlock.ToString() -match 'CertPilot:verify' -and
                $ArgumentList[0][1].Address -eq '[::1]' -and $ArgumentList[0][1].Port -eq 8443 -and $ArgumentList[0][1].HostName -eq ''
            }
        }

        It 'bewaart niets als geen binding overeenkomt' {
            $installParameters.OldThumbprint = 'D' * 40
            $null = Install-CPIisCertificate @installParameters -WarningAction SilentlyContinue
            $script:commits | Should -Be 0
        }

        It 'verwijdert het oude certificaat als geen binding het nog gebruikt' {
            $result = Install-CPIisCertificate @installParameters -RemoveOldCertificate
            $result.OldCertificateRemoved | Should -BeTrue
            Should -Invoke Remove-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq "Cert:\LocalMachine\My\$($script:oldThumbprint)" }
        }

        It 'laat het oude certificaat staan als een binding het nog gebruikt' {
            # De derde site gebruikt het oude certificaat ook, maar via http (dus niet omgezet).
            $script:sites[2].Bindings += New-FakeBinding -Protocol 'http' -Information '*:8080:' -Thumbprint $script:oldThumbprint
            $result = Install-CPIisCertificate @installParameters -RemoveOldCertificate
            $result.OldCertificateRemoved | Should -BeFalse
            Should -Invoke Remove-Item -Times 0 -ParameterFilter { $LiteralPath -like 'Cert:*' }
        }
    }
}
