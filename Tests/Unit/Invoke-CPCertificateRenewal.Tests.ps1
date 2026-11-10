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
        Mock Install-CPIisCertificate -ModuleName CertPilot {
            [PSCustomObject]@{ PSTypeName = 'CertPilot.InstallResult'; Bindings = @('site (*:443:x)'); OldCertificateRemoved = [bool]$RemoveOldCertificate }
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
        It 'vernieuwt Waarschuwing, Kritiek en Vervallen, de meest dringende eerst' {
            $results = @($script:items | Invoke-CPCertificateRenewal @settings -Credential $adminCredential)
            $script:requested | Should -Be @('vervallen-01.certpilot.local', 'kritiek-01.certpilot.local', 'waarschuwing-01.certpilot.local')
            $results.Result | Should -Be @('Vernieuwd', 'Vernieuwd', 'Vernieuwd')
        }

        It 'geeft geen resultaat voor een certificaat dat OK is' {
            $results = @($script:items | Invoke-CPCertificateRenewal @settings)
            $results.Subject | Should -Not -Contain 'CN=ok-01.certpilot.local'
        }

        It 'vernieuwt alleen de gekozen statussen' {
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
        It 'vraagt aan met de namen en instellingen, en installeert op dezelfde server in plaats van het oude certificaat' {
            $item = New-StatusItem -Name 'kritiek-02' -DaysRemaining 3 -Status 'Kritiek' -DnsNames @('kritiek-02.certpilot.local', 'www.certpilot.local') -Computer '192.168.56.20'
            $null = $item | Invoke-CPCertificateRenewal @settings -Credential $adminCredential -RemoveOldCertificate

            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                ($DnsName -join ',') -eq 'kritiek-02.certpilot.local,www.certpilot.local' -and
                $DirectoryUrl -eq 'https://localhost:9000/acme/acme/directory' -and $ZoneName -eq 'certpilot.local' -and $DnsServer -eq '192.168.56.10'
            }
            Should -Invoke Install-CPIisCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $ComputerName -eq '192.168.56.20' -and $OldThumbprint -eq $item.Thumbprint -and
                $Certificate.DnsNames[0] -eq 'kritiek-02.certpilot.local' -and $RemoveOldCertificate -and
                $Credential.UserName -eq 'CERTPILOT\admin'
            }
        }

        It 'gebruikt het serveraccount ook voor DNS als er geen apart is' {
            $null = $script:items[1] | Invoke-CPCertificateRenewal @settings -Credential $adminCredential
            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $DnsCredential.UserName -eq 'CERTPILOT\admin' }
        }

        It 'gebruikt een apart DNS-account als dat is opgegeven' {
            $dnsCredential = New-Object System.Management.Automation.PSCredential ('CERTPILOT\dns', (ConvertTo-SecureString 'x' -AsPlainText -Force))
            $null = $script:items[1] | Invoke-CPCertificateRenewal @settings -Credential $adminCredential -DnsCredential $dnsCredential
            Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $DnsCredential.UserName -eq 'CERTPILOT\dns' }
            Should -Invoke Install-CPIisCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\admin' }
        }

        It 'geeft een CertPilot.RenewalResult met het oude en het nieuwe certificaat' {
            $result = $script:items[3] | Invoke-CPCertificateRenewal @settings -RemoveOldCertificate
            $result.PSObject.TypeNames[0] | Should -Be 'CertPilot.RenewalResult'
            $result.OldStatus | Should -Be 'Kritiek'
            $result.OldThumbprint | Should -Be $script:items[3].Thumbprint
            $result.NewThumbprint | Should -Not -BeNullOrEmpty
            $result.NewNotAfter | Should -Be ([datetime]'2026-12-27')
            $result.Message | Should -Be '1 binding(s) omgezet, oud certificaat verwijderd'
        }

        It 'logt het begin en een samenvatting' {
            $null = $script:items | Invoke-CPCertificateRenewal @settings
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Vernieuwing gestart voor 3 certificaat/certificaten' }
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Vernieuwing klaar: 3 Vernieuwd' }
        }
    }

    Context 'fouten' {
        It 'gaat verder met het volgende certificaat als er een mislukt' {
            Mock Request-CPAcmeCertificate -ModuleName CertPilot -ParameterFilter { $DnsName[0] -like 'kritiek-01*' } {
                throw 'ACME-aanvraag voor kritiek-01.certpilot.local mislukt: De CA keurde de DNS-01-challenge af.'
            }
            $results = @($script:items | Invoke-CPCertificateRenewal @settings -WarningVariable warnings -WarningAction SilentlyContinue)
            $results.Result | Should -Be @('Vernieuwd', 'Mislukt', 'Vernieuwd')
            $results[1].Message | Should -BeLike '*De CA keurde de DNS-01-challenge af*'
            "$warnings" | Should -BeLike '*kritiek-01.certpilot.local op WEB1*'
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Vernieuwing klaar: 2 Vernieuwd, 1 Mislukt' }
        }

        It 'zegt welke instellingen ontbreken zonder parameters en zonder configuratie' {
            { $script:items | Invoke-CPCertificateRenewal } |
                Should -Throw -ExpectedMessage 'Er ontbreken instellingen om te vernieuwen: -DirectoryUrl (Acme.DirectoryUrl), -ZoneName (Acme.DnsZone), -DnsServer (Acme.DnsServer).*'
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

    It 'verandert niets met -WhatIf, maar toont wat er zou gebeuren' {
        $results = @($script:items | Invoke-CPCertificateRenewal @settings -WhatIf)
        $results.Result | Should -Be @('Gesimuleerd', 'Gesimuleerd', 'Gesimuleerd')
        Should -Invoke Request-CPAcmeCertificate -ModuleName CertPilot -Times 0
        Should -Invoke Install-CPIisCertificate -ModuleName CertPilot -Times 0
    }
}
