BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force

    function New-StatusItem {
        param(
            [string]$Name,
            [int]$DaysRemaining,
            [string]$Status,
            [string[]]$Sites = @($Name),
            [string[]]$DnsNames = @("$Name.certpilot.local"),
            [string]$Computer = 'WEB1'
        )
        [PSCustomObject]@{
            PSTypeName    = 'CertPilot.CertificateInventoryItem'
            ComputerName  = $Computer
            Thumbprint    = ('{0:X40}' -f [math]::Abs($DaysRemaining + 100))
            Subject       = "CN=$Name.certpilot.local"
            DnsNames      = $DnsNames
            DaysRemaining = $DaysRemaining
            Sites         = $Sites
            Status        = $Status
        }
    }

    $script:settings = @{
        DirectoryUrl = 'https://localhost:9000/acme/acme/directory'
        ZoneName     = 'certpilot.local'
        DnsServer    = '192.168.56.10'
    }
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'Invoke-CPCertificateRenewal' {
    BeforeEach {
        $script:requested = New-Object System.Collections.Generic.List[string]
        $script:adminCredential = New-Object System.Management.Automation.PSCredential ('CERTPILOT\admin', (ConvertTo-SecureString 'x' -AsPlainText -Force))

        Mock Write-CPLog -ModuleName CertPilot { }
        # Pester 6 voert een aanroep die niet aan een filter voldoet niet meer zelf uit; deze mock geeft ze door.
        Mock Test-Path -ModuleName CertPilot { & (Get-Command -Name Test-Path -CommandType Cmdlet) @PesterBoundParameters }
        Mock Test-Path -ModuleName CertPilot -ParameterFilter { $LiteralPath -like '*Config\CertPilot.psd1' } { $false }
        Mock Request-CPAcmeCertificate -ModuleName CertPilot {
            $script:requested.Add($DnsName[0])
            [PSCustomObject]@{
                PSTypeName = 'CertPilot.IssuedCertificate'; DnsNames = $DnsName; Thumbprint = ('N' + $DnsName[0]).PadRight(40, '0').Substring(0, 40)
                NotAfter = [datetime]'2026-12-27'; PfxPath = 'C:\posh\fullchain.pfx'
            }
        }
        $script:items = @(
            New-StatusItem -Name 'ok-01' -DaysRemaining 35 -Status 'OK'
            New-StatusItem -Name 'waarschuwing-01' -DaysRemaining 12 -Status 'Waarschuwing'
            New-StatusItem -Name 'vervallen-01' -DaysRemaining -30 -Status 'Vervallen'
            New-StatusItem -Name 'kritiek-01' -DaysRemaining 3 -Status 'Kritiek'
        )
    }

    It 'is een publieke functie met help en voorbeelden' {
        $help = Get-Help Invoke-CPCertificateRenewal
        @($help.Examples.Example).Count | Should -BeGreaterOrEqual 3
    }

    Context 'welke certificaten' {
        It 'vraagt aan voor Waarschuwing, Kritiek en Vervallen, de meest dringende eerst' {
            $results = @($script:items | Invoke-CPCertificateRenewal @settings -Credential $adminCredential)
            $script:requested | Should -Be @('vervallen-01.certpilot.local', 'kritiek-01.certpilot.local', 'waarschuwing-01.certpilot.local')
            $results.Result | Should -Be @('Aangevraagd', 'Aangevraagd', 'Aangevraagd')
        }

        It 'geeft geen resultaat voor een certificaat dat OK is' {
            $results = @($script:items | Invoke-CPCertificateRenewal @settings)
            $results.Subject | Should -Not -Contain 'CN=ok-01.certpilot.local'
        }

        It 'vraagt alleen aan voor de gekozen statussen' {
            $null = $script:items | Invoke-CPCertificateRenewal @settings -Status 'Vervallen'
            $script:requested | Should -Be @('vervallen-01.certpilot.local')
        }

        It 'slaat een certificaat zonder site over' {
            $unused = New-StatusItem -Name 'ongebruikt' -DaysRemaining 2 -Status 'Kritiek' -Sites @()
            $result = $unused | Invoke-CPCertificateRenewal @settings
            $result.Result | Should -Be 'Overgeslagen'
            $result.Message | Should -Be 'geen enkele site gebruikt dit certificaat'
            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 0
        }

        It 'slaat een certificaat met een naam buiten de zone over' {
            $outside = New-StatusItem -Name 'extern' -DaysRemaining 2 -Status 'Kritiek' -DnsNames @('www.example.com')
            $result = $outside | Invoke-CPCertificateRenewal @settings
            $result.Result | Should -Be 'Overgeslagen'
            $result.Message | Should -Be 'www.example.com valt niet onder de zone certpilot.local'
            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 0
        }

        It 'gebruikt de CN uit het Subject als het certificaat geen DNS-namen heeft' {
            $noSan = New-StatusItem -Name 'oud-01' -DaysRemaining 2 -Status 'Kritiek' -DnsNames @()
            $null = $noSan | Invoke-CPCertificateRenewal @settings
            $script:requested | Should -Be @('oud-01.certpilot.local')
        }
    }

    Context 'de stappen' {
        It 'vraagt aan met de namen van het oude certificaat en de instellingen' {
            $item = New-StatusItem -Name 'kritiek-02' -DaysRemaining 3 -Status 'Kritiek' -DnsNames @('kritiek-02.certpilot.local', 'www.certpilot.local') -Computer '192.168.56.20'
            $null = $item | Invoke-CPCertificateRenewal @settings

            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                ($DnsName -join ',') -eq 'kritiek-02.certpilot.local,www.certpilot.local' -and
                $DirectoryUrl -eq 'https://localhost:9000/acme/acme/directory' -and $ZoneName -eq 'certpilot.local' -and $DnsServer -eq '192.168.56.10' -and
                $Challenge -eq 'Dns01' -and -not $PesterBoundParameters.ContainsKey('WebServer')
            }
        }

        It 'gebruikt -Credential als account voor de challenge' {
            $null = $script:items[1] | Invoke-CPCertificateRenewal @settings -Credential $adminCredential
            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\admin' }
        }

        It 'aanvaardt ook -DnsCredential als naam voor dat account' {
            $null = $script:items[1] | Invoke-CPCertificateRenewal @settings -DnsCredential $adminCredential
            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\admin' }
        }

        It 'installeert zelf niets' {
            (Get-Command Invoke-CPCertificateRenewal).Parameters.Keys | Should -Not -Contain 'RemoveOldCertificate'
            # Kijkt naar de echte aanroepen in de code, niet naar de help of de meldingen.
            $calls = (Get-Command Invoke-CPCertificateRenewal).ScriptBlock.Ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true) |
                ForEach-Object { $_.GetCommandName() }
            $calls | Should -Contain 'Request-CPAcmeCertificate'
            $calls | Where-Object { $_ -like 'Install-CP*' -or $_ -like 'Set-CP*Binding' } | Should -BeNullOrEmpty
        }

        It 'geeft een CertPilot.RenewalResult met de server, het oude en het nieuwe certificaat' {
            $result = $script:items[3] | Invoke-CPCertificateRenewal @settings
            $result.PSObject.TypeNames[0] | Should -Be 'CertPilot.RenewalResult'
            $result.Result | Should -Be 'Aangevraagd'
            $result.ComputerName | Should -Be 'WEB1'
            $result.OldStatus | Should -Be 'Kritiek'
            $result.OldThumbprint | Should -Be $script:items[3].Thumbprint
            $result.Certificate.PSObject.TypeNames[0] | Should -Be 'CertPilot.IssuedCertificate'
            $result.NewThumbprint | Should -Be $result.Certificate.Thumbprint
            $result.NewNotAfter | Should -Be ([datetime]'2026-12-27')
            $result.Message | Should -Be 'klaar om te installeren met Install-CPCertificate'
        }

        It 'logt het begin en een samenvatting' {
            $null = $script:items | Invoke-CPCertificateRenewal @settings
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Aanvraag gestart voor 3 certificaat/certificaten' }
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Aanvraag klaar: 3 Aangevraagd' }
        }
    }

    Context 'fouten' {
        It 'gaat verder met het volgende certificaat als er een mislukt' {
            Mock Request-CPAcmeCertificate -ModuleName CertPilot -ParameterFilter { $DnsName[0] -like 'kritiek-01*' } {
                throw 'ACME-aanvraag voor kritiek-01.certpilot.local mislukt: De CA keurde de DNS-01-challenge af.'
            }
            $results = @($script:items | Invoke-CPCertificateRenewal @settings -WarningVariable warnings -WarningAction SilentlyContinue)
            $results.Result | Should -Be @('Aangevraagd', 'Mislukt', 'Aangevraagd')
            $results[1].Message | Should -BeLike '*De CA keurde de DNS-01-challenge af*'
            "$warnings" | Should -BeLike '*kritiek-01.certpilot.local op WEB1*'
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Aanvraag klaar: 2 Aangevraagd, 1 Mislukt' }
        }

        It 'zegt welke instellingen ontbreken zonder parameters en zonder configuratie' {
            { $script:items | Invoke-CPCertificateRenewal } |
                Should -Throw -ExpectedMessage 'Er ontbreken instellingen om te vernieuwen met Dns01: -DirectoryUrl (Acme.DirectoryUrl), -ZoneName (Acme.DnsZone), -DnsServer (Acme.DnsServer).*'
        }

        It 'neemt ontbrekende instellingen uit het blok Acme van de configuratie' {
            $configPath = 'TestDrive:\CertPilot.psd1'
            Set-Content -Path $configPath -Value @(
                "@{ Servers = @('WEB1'); CriticalDays = 7; WarningDays = 16; LogPath = 'logs'; ReportPath = 'rapporten'"
                "   Acme = @{ DirectoryUrl = 'https://ca.example/dir'; DnsZone = 'certpilot.local'; DnsServer = 'dc1' } }"
            )
            $null = $script:items[1] | Invoke-CPCertificateRenewal -ConfigurationPath $configPath -DnsServer '192.168.56.10'
            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $DirectoryUrl -eq 'https://ca.example/dir' -and $ZoneName -eq 'certpilot.local' -and $DnsServer -eq '192.168.56.10'
            }
        }

        It 'weigert een object zonder Status en verwijst naar Test-CPCertificateExpiry' {
            $item = New-StatusItem -Name 'x' -DaysRemaining 3 -Status 'Kritiek'
            $item.PSObject.Properties.Remove('Status')
            { $item | Invoke-CPCertificateRenewal @settings } | Should -Throw -ExpectedMessage '*Test-CPCertificateExpiry*'
        }

        It 'slaat invoer van het verkeerde type over met een fout' {
            $results = @('tekst', $script:items[3] | Invoke-CPCertificateRenewal @settings -ErrorAction SilentlyContinue -ErrorVariable inputErrors)
            $inputErrors | Should -HaveCount 1
            $script:requested | Should -Be @('kritiek-01.certpilot.local')
        }
    }

    Context 'HTTP-01' {
        It 'vraagt aan met HTTP-01 op de server uit de inventaris, zonder DNS-instellingen' {
            $item = New-StatusItem -Name 'kritiek-02' -DaysRemaining 3 -Status 'Kritiek' -Computer '192.168.56.20'
            $result = $item | Invoke-CPCertificateRenewal -DirectoryUrl 'https://ca/dir' -Challenge Http01
            $result.Result | Should -Be 'Aangevraagd'
            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $Challenge -eq 'Http01' -and $WebServer -eq '192.168.56.20' -and
                -not $PesterBoundParameters.ContainsKey('ZoneName') -and -not $PesterBoundParameters.ContainsKey('DnsServer')
            }
        }

        It 'slaat een certificaat met een wildcardnaam over' {
            $item = New-StatusItem -Name 'wild' -DaysRemaining 3 -Status 'Kritiek' -DnsNames @('*.certpilot.local', 'certpilot.local')
            $result = $item | Invoke-CPCertificateRenewal -DirectoryUrl 'https://ca/dir' -Challenge Http01
            $result.Result | Should -Be 'Overgeslagen'
            $result.Message | Should -Be 'HTTP-01 kan geen wildcard aanvragen (*.certpilot.local)'
            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 0
        }

        It 'controleert de zone niet: een naam buiten DnsZone kan met HTTP-01' {
            $item = New-StatusItem -Name 'x' -DaysRemaining 3 -Status 'Kritiek' -DnsNames @('www.voorbeeld.be')
            $result = $item | Invoke-CPCertificateRenewal @settings -Challenge Http01
            $result.Result | Should -Be 'Aangevraagd'
        }

        It 'neemt de challenge uit de configuratie, en dan zijn DnsZone en DnsServer niet nodig' {
            $configPath = 'TestDrive:\CertPilot-http.psd1'
            Set-Content -Path $configPath -Value @(
                "@{ Servers = @('WEB1'); CriticalDays = 7; WarningDays = 16; LogPath = 'logs'; ReportPath = 'rapporten'"
                "   Acme = @{ DirectoryUrl = 'https://ca.example/dir'; Challenge = 'Http01' } }"
            )
            $null = $script:items[1] | Invoke-CPCertificateRenewal -ConfigurationPath $configPath
            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $Challenge -eq 'Http01' -and $WebServer -eq 'WEB1' -and $DirectoryUrl -eq 'https://ca.example/dir'
            }
        }

        It 'geeft de parameter voorrang op de configuratie' {
            $configPath = 'TestDrive:\CertPilot-http2.psd1'
            Set-Content -Path $configPath -Value @(
                "@{ Servers = @('WEB1'); CriticalDays = 7; WarningDays = 16; LogPath = 'logs'; ReportPath = 'rapporten'"
                "   Acme = @{ DirectoryUrl = 'https://ca.example/dir'; Challenge = 'Http01'; DnsZone = 'certpilot.local'; DnsServer = 'dc1' } }"
            )
            $null = $script:items[1] | Invoke-CPCertificateRenewal -ConfigurationPath $configPath -Challenge Dns01
            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $Challenge -eq 'Dns01' -and $DnsServer -eq 'dc1'
            }
        }

        It 'vraagt voor DNS-01 nog altijd DnsZone en DnsServer' {
            { $script:items | Invoke-CPCertificateRenewal -DirectoryUrl 'https://ca/dir' -Challenge Dns01 } |
                Should -Throw -ExpectedMessage 'Er ontbreken instellingen om te vernieuwen met Dns01: -ZoneName (Acme.DnsZone), -DnsServer (Acme.DnsServer).*'
        }
    }

    Context 'AD CS' {
        BeforeEach {
            Mock Request-CPAdcsCertificate -ModuleName CertPilot {
                $script:requested.Add($DnsName[0])
                [PSCustomObject]@{
                    PSTypeName = 'CertPilot.IssuedCertificate'; Provider = 'Adcs'; DnsNames = $DnsName; Thumbprint = 'D' * 40
                    NotAfter = [datetime]'2028-11-16'; PfxPath = 'C:\adcs\cert.pfx'
                }
            }
            $script:authority = 'DC1.certpilot.local\Lab-AD-CA'
        }

        It 'vraagt aan bij AD CS met -Provider Adcs, zonder ACME-instellingen' {
            $result = $script:items[3] | Invoke-CPCertificateRenewal -Provider Adcs -CertificationAuthority $authority -Credential $adminCredential
            $result.Result | Should -Be 'Aangevraagd'
            $result.NewThumbprint | Should -Be ('D' * 40)
            $result.NewNotAfter | Should -Be ([datetime]'2028-11-16')
            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 0
            Should -Invoke Request-CPAdcsCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $DnsName -eq 'kritiek-01.certpilot.local' -and $CertificationAuthority -eq 'DC1.certpilot.local\Lab-AD-CA' -and
                $Credential.UserName -eq 'CERTPILOT\admin' -and -not $PesterBoundParameters.ContainsKey('Template') -and -not $PesterBoundParameters.ContainsKey('Server')
            }
        }

        It 'controleert de zone niet: AD CS kent geen challenge' {
            $outside = New-StatusItem -Name 'extern' -DaysRemaining 2 -Status 'Kritiek' -DnsNames @('www.example.com')
            $result = $outside | Invoke-CPCertificateRenewal -Provider Adcs -CertificationAuthority $authority
            $result.Result | Should -Be 'Aangevraagd'
        }

        It 'neemt de provider, de CA, het sjabloon en de server uit de configuratie' {
            $configPath = 'TestDrive:\CertPilot-adcs.psd1'
            Set-Content -Path $configPath -Value @(
                "@{ Servers = @('WEB1'); CriticalDays = 7; WarningDays = 16; LogPath = 'logs'; ReportPath = 'rapporten'; Provider = 'Adcs'"
                "   Adcs = @{ CertificationAuthority = 'DC1.certpilot.local\Lab-AD-CA'; Template = 'CertPilotWeb'; Server = '192.168.56.10' } }"
            )
            $null = $script:items[1] | Invoke-CPCertificateRenewal -ConfigurationPath $configPath
            Should -Invoke Request-CPAdcsCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $CertificationAuthority -eq 'DC1.certpilot.local\Lab-AD-CA' -and $Template -eq 'CertPilotWeb' -and $Server -eq '192.168.56.10'
            }
        }

        It 'gebruikt sjabloon en server uit de configuratie niet bij een andere CA' {
            $configPath = 'TestDrive:\CertPilot-adcs2.psd1'
            Set-Content -Path $configPath -Value @(
                "@{ Servers = @('WEB1'); CriticalDays = 7; WarningDays = 16; LogPath = 'logs'; ReportPath = 'rapporten'"
                "   Adcs = @{ CertificationAuthority = 'DC1.certpilot.local\Lab-AD-CA'; Template = 'CertPilotWeb'; Server = '192.168.56.10' } }"
            )
            $null = $script:items[1] | Invoke-CPCertificateRenewal -ConfigurationPath $configPath -Provider Adcs -CertificationAuthority 'CA2\Andere-CA'
            Should -Invoke Request-CPAdcsCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $CertificationAuthority -eq 'CA2\Andere-CA' -and -not $PesterBoundParameters.ContainsKey('Template') -and -not $PesterBoundParameters.ContainsKey('Server')
            }
        }

        It 'geeft -Provider Acme voorrang op Provider Adcs in de configuratie' {
            $configPath = 'TestDrive:\CertPilot-adcs3.psd1'
            Set-Content -Path $configPath -Value @(
                "@{ Servers = @('WEB1'); CriticalDays = 7; WarningDays = 16; LogPath = 'logs'; ReportPath = 'rapporten'; Provider = 'Adcs'"
                "   Adcs = @{ CertificationAuthority = 'DC1\Lab-AD-CA' } }"
            )
            $null = $script:items[1] | Invoke-CPCertificateRenewal -ConfigurationPath $configPath -Provider Acme @settings
            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 1 -Exactly
            Should -Invoke Request-CPAdcsCertificate -ModuleName CertPilot -Times 0
        }

        It 'zegt welke instelling ontbreekt zonder CA' {
            { $script:items | Invoke-CPCertificateRenewal -Provider Adcs } |
                Should -Throw -ExpectedMessage 'Er ontbreken instellingen om te vernieuwen met Adcs: -CertificationAuthority (Adcs.CertificationAuthority).*'
        }

        It 'gaat verder met het volgende certificaat als een AD CS-aanvraag mislukt' {
            Mock Request-CPAdcsCertificate -ModuleName CertPilot -ParameterFilter { $DnsName[0] -like 'kritiek-01*' } {
                throw 'AD CS-aanvraag voor kritiek-01.certpilot.local mislukt: de aanvraag 7 wacht op goedkeuring door een beheerder van de CA.'
            }
            $results = @($script:items | Invoke-CPCertificateRenewal -Provider Adcs -CertificationAuthority $authority -WarningAction SilentlyContinue)
            $results.Result | Should -Be @('Aangevraagd', 'Mislukt', 'Aangevraagd')
            $results[1].Message | Should -BeLike '*wacht op goedkeuring*'
        }
    }

    It 'verandert niets met -WhatIf, maar toont wat er zou gebeuren' {
        $results = @($script:items | Invoke-CPCertificateRenewal @settings -WhatIf)
        $results.Result | Should -Be @('Gesimuleerd', 'Gesimuleerd', 'Gesimuleerd')
        Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 0
    }
}
