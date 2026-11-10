BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force

    $script:oldThumbprint = 'A' * 40

    # Een resultaat zoals Invoke-CPCertificateRenewal het teruggeeft.
    function New-RenewalResult {
        param([string]$Name = 'kritiek-01', [string]$Computer = 'WEB1', [string]$Result = 'Aangevraagd', [string]$NewThumbprint = ('B' * 40))
        [PSCustomObject]@{
            PSTypeName    = 'CertPilot.RenewalResult'
            ComputerName  = $Computer
            Subject       = "CN=$Name.certpilot.local"
            Sites         = [string[]]@($Name)
            OldThumbprint = $script:oldThumbprint
            Result        = $Result
            Certificate   = $(if ($Result -eq 'Aangevraagd') {
                    [PSCustomObject]@{
                        PSTypeName = 'CertPilot.IssuedCertificate'; DnsNames = [string[]]@("$Name.certpilot.local"); Thumbprint = $NewThumbprint
                        NotAfter = [datetime]'2026-12-27'; PfxPath = 'C:\posh\fullchain.pfx'; PfxPassword = (ConvertTo-SecureString 'x' -AsPlainText -Force)
                    }
                })
        }
    }

    function New-Binding([string]$Site, [string]$Thumbprint) {
        [PSCustomObject]@{ PSTypeName = 'CertPilot.Binding'; SiteName = $Site; BindingInformation = "*:443:$Site.certpilot.local"; Address = '*'; Port = 443; HostName = "$Site.certpilot.local"; Thumbprint = $Thumbprint }
    }
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'Install-CPCertificate' {
    BeforeEach {
        $script:steps = New-Object System.Collections.Generic.List[string]
        $script:mismatches = @()
        $script:stillUsed = @()

        Mock Write-CPLog -ModuleName CertPilot { }
        Mock New-PSSession -ModuleName CertPilot { $script:steps.Add("session $ComputerName"); [PSCustomObject]@{ ComputerName = $ComputerName } }
        Mock Remove-PSSession -ModuleName CertPilot -RemoveParameterType Session { $script:steps.Add('close') }
        Mock Import-CPRemoteCertificate -ModuleName CertPilot { $script:steps.Add("import $($Thumbprint.Substring(0,1))"); 1 }
        Mock Set-CPIisBinding -ModuleName CertPilot {
            $script:steps.Add("set $($OldThumbprint.Substring(0,1))->$($NewThumbprint.Substring(0,1))")
            New-Binding -Site 'kritiek-01' -Thumbprint $NewThumbprint
        }
        Mock Test-CPRemoteTlsCertificate -ModuleName CertPilot { $script:steps.Add('verify'); $script:mismatches }
        Mock Get-CPIisBinding -ModuleName CertPilot { $script:steps.Add('get'); $script:stillUsed }
        Mock Remove-CPRemoteCertificate -ModuleName CertPilot { $script:steps.Add('remove'); $true }
    }

    It 'is een publieke functie met help en voorbeelden' {
        @((Get-Help Install-CPCertificate).Examples.Example).Count | Should -BeGreaterOrEqual 3
    }

    Context 'een geslaagde installatie' {
        It 'doorloopt de stappen in de juiste volgorde en sluit de sessie' {
            $null = New-RenewalResult | Install-CPCertificate
            $script:steps | Should -Be @('session WEB1', 'import B', 'set A->B', 'verify', 'close')
        }

        It 'geeft een CertPilot.InstallResult met de omgezette bindings' {
            $result = New-RenewalResult | Install-CPCertificate
            $result.PSObject.TypeNames[0] | Should -Be 'CertPilot.InstallResult'
            $result.Result | Should -Be 'Geinstalleerd'
            $result.Thumbprint | Should -Be ('B' * 40)
            $result.OldThumbprint | Should -Be $script:oldThumbprint
            $result.Bindings | Should -Be @('kritiek-01 (*:443:kritiek-01.certpilot.local)')
            $result.Message | Should -Be '1 binding(s) omgezet'
        }

        It 'geeft het PFX, het wachtwoord en de thumbprint door aan de import' {
            $null = New-RenewalResult | Install-CPCertificate
            Should -Invoke Import-CPRemoteCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $PfxPath -eq 'C:\posh\fullchain.pfx' -and $PfxPassword -is [securestring] -and $Thumbprint -eq ('B' * 40) -and $Session.ComputerName -eq 'WEB1'
            }
        }

        It 'controleert de omgezette bindings tegen het nieuwe certificaat' {
            $null = New-RenewalResult | Install-CPCertificate
            Should -Invoke Test-CPRemoteTlsCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $Binding[0].SiteName -eq 'kritiek-01' -and $Thumbprint -eq ('B' * 40)
            }
        }

        It 'opent een sessie per server, ook bij meerdere certificaten' {
            $items = @(
                New-RenewalResult -Name 'kritiek-01' -Computer 'WEB1'
                New-RenewalResult -Name 'kritiek-02' -Computer 'WEB1' -NewThumbprint ('C' * 40)
                New-RenewalResult -Name 'site-03' -Computer 'WEB2' -NewThumbprint ('D' * 40)
            )
            $results = @($items | Install-CPCertificate)
            $results | Should -HaveCount 3
            Should -Invoke New-PSSession -ModuleName CertPilot -Times 2 -Exactly
            Should -Invoke Remove-PSSession -ModuleName CertPilot -Times 2 -Exactly
        }

        It 'geeft Credential alleen door als die is opgegeven' {
            $adminCredential = New-Object System.Management.Automation.PSCredential ('CERTPILOT\admin', (ConvertTo-SecureString 'x' -AsPlainText -Force))
            $null = New-RenewalResult | Install-CPCertificate
            $null = New-RenewalResult | Install-CPCertificate -Credential $adminCredential
            Should -Invoke New-PSSession -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { -not $PesterBoundParameters.ContainsKey('Credential') }
            Should -Invoke New-PSSession -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\admin' }
        }

        It 'slaat resultaten over die niet Aangevraagd zijn' {
            $items = @(
                (New-RenewalResult -Name 'mislukt-01' -Result 'Mislukt')
                (New-RenewalResult -Name 'ongebruikt' -Result 'Overgeslagen')
            )
            $results = @($items | Install-CPCertificate)
            $results | Should -HaveCount 0
            Should -Invoke New-PSSession -ModuleName CertPilot -Times 0
        }
    }

    Context 'het oude certificaat' {
        It 'verwijdert het met -RemoveOldCertificate als geen binding het nog gebruikt' {
            $result = New-RenewalResult | Install-CPCertificate -RemoveOldCertificate
            $script:steps | Should -Be @('session WEB1', 'import B', 'set A->B', 'verify', 'get', 'remove', 'close')
            Should -Invoke Get-CPIisBinding -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Thumbprint -eq $script:oldThumbprint }
            $result.OldCertificateRemoved | Should -BeTrue
            $result.Message | Should -Be '1 binding(s) omgezet, oud certificaat verwijderd'
        }

        It 'laat het staan als een andere binding het nog gebruikt' {
            $script:stillUsed = @(New-Binding -Site 'nog-oud' -Thumbprint $script:oldThumbprint)
            $result = New-RenewalResult | Install-CPCertificate -RemoveOldCertificate
            $script:steps | Should -Not -Contain 'remove'
            $result.OldCertificateRemoved | Should -BeFalse
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -like '*blijft staan*' }
        }

        It 'laat het staan zonder -RemoveOldCertificate' {
            $null = New-RenewalResult | Install-CPCertificate
            $script:steps | Should -Not -Contain 'get'
            $script:steps | Should -Not -Contain 'remove'
        }
    }

    Context 'fouten' {
        It 'zet de bindings terug als de controle een ander certificaat ziet, en laat het oude staan' {
            $script:mismatches = @([PSCustomObject]@{ BindingInformation = '*:443:kritiek-01.certpilot.local'; Seen = $script:oldThumbprint; Problem = $null })
            $result = New-RenewalResult | Install-CPCertificate -RemoveOldCertificate -WarningAction SilentlyContinue
            $script:steps | Should -Be @('session WEB1', 'import B', 'set A->B', 'verify', 'set B->A', 'close')
            $result.Result | Should -Be 'Mislukt'
            $result.Message | Should -Be "Controle mislukt, bindings teruggezet naar $($script:oldThumbprint): *:443:kritiek-01.certpilot.local toont $($script:oldThumbprint)"
            $result.Bindings.Count | Should -Be 0
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' }
        }

        It 'meldt het als ook het terugzetten mislukt' {
            $script:mismatches = @([PSCustomObject]@{ BindingInformation = '*:443:x'; Seen = $null; Problem = 'actively refused' })
            Mock Set-CPIisBinding -ModuleName CertPilot -ParameterFilter { $NewThumbprint -eq $script:oldThumbprint } { throw 'IIS antwoordt niet' }
            $result = New-RenewalResult | Install-CPCertificate -WarningAction SilentlyContinue
            $result.Message | Should -BeLike '*toont geen certificaat (actively refused)*terugzetten naar*mislukte ook: IIS antwoordt niet*Controleer de bindings met de hand*'
        }

        It 'waarschuwt als geen binding het oude certificaat gebruikte, en controleert dan niets' {
            Mock Set-CPIisBinding -ModuleName CertPilot { }
            $result = New-RenewalResult | Install-CPCertificate -RemoveOldCertificate -WarningVariable warnings -WarningAction SilentlyContinue
            "$warnings" | Should -BeLike '*geen enkele binding gebruikte*'
            $script:steps | Should -Not -Contain 'verify'
            $script:steps | Should -Not -Contain 'remove'
            $result.Result | Should -Be 'Geinstalleerd'
            $result.Message | Should -Be '0 binding(s) omgezet'
        }

        It 'gaat verder met het volgende certificaat als de import van een certificaat mislukt' {
            Mock Import-CPRemoteCertificate -ModuleName CertPilot -ParameterFilter { $Thumbprint -eq ('B' * 40) } { throw 'Het PFX-bestand bevat X in plaats van B.' }
            $items = @(
                New-RenewalResult -Name 'kritiek-01' -NewThumbprint ('B' * 40)
                New-RenewalResult -Name 'kritiek-02' -NewThumbprint ('C' * 40)
            )
            $results = @($items | Install-CPCertificate -WarningAction SilentlyContinue)
            $results.Result | Should -Be @('Mislukt', 'Geinstalleerd')
            Should -Invoke Set-CPIisBinding -ModuleName CertPilot -Times 1 -Exactly
        }

        It 'markeert alle certificaten van een onbereikbare server als mislukt, en gaat verder met de volgende server' {
            Mock New-PSSession -ModuleName CertPilot -ParameterFilter { $ComputerName -eq 'WEB2' } { throw 'WinRM cannot complete the operation' }
            $items = @(
                New-RenewalResult -Name 'site-a' -Computer 'WEB2'
                New-RenewalResult -Name 'site-b' -Computer 'WEB2' -NewThumbprint ('C' * 40)
                New-RenewalResult -Name 'kritiek-01' -Computer 'WEB1'
            )
            $results = @($items | Install-CPCertificate -WarningAction SilentlyContinue)
            ($results | Where-Object ComputerName -eq 'WEB2').Result | Should -Be @('Mislukt', 'Mislukt')
            ($results | Where-Object ComputerName -eq 'WEB2')[0].Message | Should -Be 'geen verbinding met WEB2: WinRM cannot complete the operation'
            ($results | Where-Object ComputerName -eq 'WEB1').Result | Should -Be 'Geinstalleerd'
            Should -Invoke New-PSSession -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'WEB2' }
        }

        It 'slaat invoer van het verkeerde type over met een fout' {
            $results = @('tekst', (New-RenewalResult) | Install-CPCertificate -ErrorAction SilentlyContinue -ErrorVariable inputErrors)
            $inputErrors | Should -HaveCount 1
            "$inputErrors" | Should -BeLike '*Verwacht een CertPilot.RenewalResult*'
            $results | Should -HaveCount 1
        }
    }

    It 'verandert niets met -WhatIf, maar toont wat er zou gebeuren' {
        $result = New-RenewalResult | Install-CPCertificate -WhatIf
        $result.Result | Should -Be 'Gesimuleerd'
        Should -Invoke New-PSSession -ModuleName CertPilot -Times 0
        Should -Invoke Import-CPRemoteCertificate -ModuleName CertPilot -Times 0
    }
}
