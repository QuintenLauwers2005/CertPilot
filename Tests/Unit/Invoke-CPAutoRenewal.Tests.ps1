BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force

    function New-StatusItem([string]$Name, [int]$Days, [string]$Status) {
        [PSCustomObject]@{
            PSTypeName = 'CertPilot.CertificateInventoryItem'; ComputerName = 'WEB1'; Subject = "CN=$Name"
            Thumbprint = 'A' * 40; DaysRemaining = $Days; Sites = [string[]]@($Name); Status = $Status
        }
    }
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'Invoke-CPAutoRenewal' {
    BeforeEach {
        # Een echt accountbestand, zoals Export-Clixml het maakt.
        $script:accountFile = Join-Path $TestDrive 'account.xml'
        New-Object System.Management.Automation.PSCredential ('CERTPILOT\admin', (ConvertTo-SecureString 'x' -AsPlainText -Force)) |
            Export-Clixml -Path $accountFile

        $script:inventoryCalls = 0
        $script:status = @(
            New-StatusItem -Name 'ok-01' -Days 35 -Status 'OK'
            New-StatusItem -Name 'waarschuwing-01' -Days 10 -Status 'Waarschuwing'
            New-StatusItem -Name 'kritiek-01' -Days 3 -Status 'Kritiek'
            New-StatusItem -Name 'vervallen-01' -Days -5 -Status 'Vervallen'
        )

        Mock Write-CPLog -ModuleName CertPilot { }
        Mock Get-CPCertificateInventory -ModuleName CertPilot { $script:inventoryCalls++; $script:status }
        Mock Test-CPCertificateExpiry -ModuleName CertPilot { process { $InputObject } }
        Mock Invoke-CPCertificateRenewal -ModuleName CertPilot {
            process { [PSCustomObject]@{ PSTypeName = 'CertPilot.RenewalResult'; Result = 'Aangevraagd'; Subject = $InputObject.Subject } }
        }
        Mock Install-CPCertificate -ModuleName CertPilot {
            process { [PSCustomObject]@{ PSTypeName = 'CertPilot.InstallResult'; Result = 'Geinstalleerd'; Subject = $InputObject.Subject } }
        }
        Mock Export-CPReport -ModuleName CertPilot { [System.IO.FileInfo]'C:\rapporten\r.csv'; [System.IO.FileInfo]'C:\rapporten\r.html' }
    }

    It 'is een publieke functie met help en voorbeelden' {
        @((Get-Help Invoke-CPAutoRenewal).Examples.Example).Count | Should -BeGreaterOrEqual 3
    }

    Context 'een gewone uitvoering' {
        It 'vernieuwt alleen Kritiek en Vervallen, met het account uit het bestand' {
            $null = Invoke-CPAutoRenewal -AccountFile $accountFile
            Should -Invoke Invoke-CPCertificateRenewal -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $InputObject.Subject -eq 'CN=kritiek-01' }
            Should -Invoke Invoke-CPCertificateRenewal -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $InputObject.Subject -eq 'CN=vervallen-01' }
            Should -Invoke Invoke-CPCertificateRenewal -ModuleName CertPilot -Times 0 -ParameterFilter { $InputObject.Subject -in 'CN=ok-01', 'CN=waarschuwing-01' }
            Should -Invoke Get-CPCertificateInventory -ModuleName CertPilot -Times 1 -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\admin' }
        }

        It 'geeft -RemoveOldCertificate door aan de installatie' {
            $null = Invoke-CPAutoRenewal -AccountFile $accountFile -RemoveOldCertificate
            Should -Invoke Install-CPCertificate -ModuleName CertPilot -Times 1 -ParameterFilter { $RemoveOldCertificate }
        }

        It 'haalt na een vernieuwing een nieuwe inventaris op voor het rapport' {
            $null = Invoke-CPAutoRenewal -AccountFile $accountFile
            $script:inventoryCalls | Should -Be 2
            Should -Invoke Export-CPReport -ModuleName CertPilot -Times 1
        }

        It 'geeft een samenvatting terug' {
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile
            $result.PSObject.TypeNames[0] | Should -Be 'CertPilot.AutoRenewalResult'
            $result.Certificates | Should -Be 4
            $result.ToRenew | Should -Be 2
            $result.Installed | Should -Be 2
            $result.Failed | Should -Be 0
            $result.Success | Should -BeTrue
            $result.Report | Should -Be 'C:\rapporten\r.html'
        }

        It 'logt het begin en de samenvatting' {
            $null = Invoke-CPAutoRenewal -AccountFile $accountFile
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -like 'Automatische vernieuwing gestart*' }
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Info' -and $Message -eq 'Automatische vernieuwing klaar: 4 certificaten, 2 te vernieuwen, 2 geinstalleerd, 0 mislukt'
            }
        }

        It 'vernieuwt ook Waarschuwing als dat met -Status gevraagd wordt' {
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile -Status Waarschuwing, Kritiek, Vervallen
            $result.ToRenew | Should -Be 3
        }

        It 'vernieuwt niets als alles OK is, en maakt toch een rapport met de eerste inventaris' {
            $script:status = @(New-StatusItem -Name 'ok-01' -Days 35 -Status 'OK')
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile
            Should -Invoke Invoke-CPCertificateRenewal -ModuleName CertPilot -Times 0
            $script:inventoryCalls | Should -Be 1
            Should -Invoke Export-CPReport -ModuleName CertPilot -Times 1
            $result.ToRenew | Should -Be 0
            $result.Success | Should -BeTrue
        }

        It 'geeft -ConfigurationPath door' {
            $null = Invoke-CPAutoRenewal -AccountFile $accountFile -ConfigurationPath 'C:\test.psd1'
            Should -Invoke Get-CPCertificateInventory -ModuleName CertPilot -Times 1 -ParameterFilter { $ConfigurationPath -eq 'C:\test.psd1' }
            Should -Invoke Export-CPReport -ModuleName CertPilot -Times 1 -ParameterFilter { $ConfigurationPath -eq 'C:\test.psd1' }
        }
    }

    Context 'fouten' {
        It 'telt mislukte aanvragen en installaties, en logt een waarschuwing' {
            Mock Invoke-CPCertificateRenewal -ModuleName CertPilot {
                process {
                    $result = if ($InputObject.Subject -eq 'CN=vervallen-01') { 'Mislukt' } else { 'Aangevraagd' }
                    [PSCustomObject]@{ PSTypeName = 'CertPilot.RenewalResult'; Result = $result; Subject = $InputObject.Subject }
                }
            }
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile
            $result.Installed | Should -Be 1
            $result.Failed | Should -Be 1
            $result.Success | Should -BeFalse
            Should -Invoke Install-CPCertificate -ModuleName CertPilot -Times 1 -Exactly
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' -and $Message -like '*1 geinstalleerd, 1 mislukt' }
        }

        It 'stopt met een duidelijke fout als het accountbestand ontbreekt, en verandert niets' {
            { Invoke-CPAutoRenewal -AccountFile (Join-Path $TestDrive 'weg.xml') } | Should -Throw -ExpectedMessage 'Accountbestand niet gevonden*'
            Should -Invoke Get-CPCertificateInventory -ModuleName CertPilot -Times 0
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' }
        }

        It 'weigert een bestand zonder account' {
            $other = Join-Path $TestDrive 'geen-account.xml'
            'tekst' | Export-Clixml -Path $other
            { Invoke-CPAutoRenewal -AccountFile $other } | Should -Throw -ExpectedMessage '*bevat geen account*'
        }

        It 'stopt als de inventaris faalt, en logt de fout' {
            Mock Get-CPCertificateInventory -ModuleName CertPilot { throw 'Configuratiebestand niet gevonden' }
            { Invoke-CPAutoRenewal -AccountFile $accountFile } | Should -Throw -ExpectedMessage 'Configuratiebestand niet gevonden'
            Should -Invoke Invoke-CPCertificateRenewal -ModuleName CertPilot -Times 0
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' -and $Message -like '*gestopt*' }
        }
    }

    It 'vernieuwt niets met -WhatIf, maar maakt wel de inventaris en het rapport' {
        $result = Invoke-CPAutoRenewal -AccountFile $accountFile -WhatIf
        Should -Invoke Invoke-CPCertificateRenewal -ModuleName CertPilot -Times 0
        Should -Invoke Export-CPReport -ModuleName CertPilot -Times 1
        $result.Simulated | Should -BeTrue
        $result.ToRenew | Should -Be 2
    }
}
