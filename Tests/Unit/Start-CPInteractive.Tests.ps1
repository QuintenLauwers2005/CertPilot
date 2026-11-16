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

Describe 'Start-CPInteractive' {
    BeforeEach {
        # De antwoorden die "de gebruiker" na elkaar intypt.
        $script:answers = New-Object System.Collections.Generic.Queue[string]
        function Set-Answers([string[]]$Values) { $script:answers.Clear(); foreach ($v in $Values) { $script:answers.Enqueue($v) } }

        $script:adminCredential = New-Object System.Management.Automation.PSCredential ('CERTPILOT\admin', (ConvertTo-SecureString 'x' -AsPlainText -Force))
        $script:status = @(
            New-StatusItem -Name 'ok-01' -Days 35 -Status 'OK'
            New-StatusItem -Name 'kritiek-01' -Days 3 -Status 'Kritiek'
        )

        Mock Read-Host -ModuleName CertPilot { if ($script:answers.Count -gt 0) { $script:answers.Dequeue() } else { $null } }
        Mock Write-Host -ModuleName CertPilot { }
        Mock Out-Host -ModuleName CertPilot { }
        Mock Write-CPLog -ModuleName CertPilot { }
        Mock Invoke-Item -ModuleName CertPilot { }
        Mock Get-Credential -ModuleName CertPilot { $script:adminCredential }
        Mock Import-CPConfiguration -ModuleName CertPilot { [PSCustomObject]@{ Servers = [string[]]@('WEB1'); ReportPath = 'C:\rapporten' } }
        Mock Get-CPCertificateInventory -ModuleName CertPilot { $script:status }
        Mock Test-CPCertificateExpiry -ModuleName CertPilot { process { $InputObject } }
        Mock Export-CPReport -ModuleName CertPilot { [System.IO.FileInfo]'C:\rapporten\r.csv'; [System.IO.FileInfo]'C:\rapporten\r.html' }
        Mock Invoke-CPCertificateRenewal -ModuleName CertPilot { process { [PSCustomObject]@{ PSTypeName = 'CertPilot.RenewalResult'; Result = 'Aangevraagd'; Subject = $InputObject.Subject } } }
        Mock Install-CPCertificate -ModuleName CertPilot { process { [PSCustomObject]@{ PSTypeName = 'CertPilot.InstallResult'; Result = 'Geinstalleerd'; Subject = $InputObject.Subject } } }
    }

    It 'is een publieke functie met help en voorbeelden' {
        @((Get-Help Start-CPInteractive).Examples.Example).Count | Should -BeGreaterOrEqual 3
    }

    It 'stopt met keuze 0 en geeft niets terug in de pipeline' {
        Set-Answers '0'
        $output = Start-CPInteractive -Credential $adminCredential
        $output | Should -BeNullOrEmpty
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Menu gesloten' }
    }

    It 'stopt ook als er geen invoer meer komt, in plaats van eindeloos te herhalen' {
        Set-Answers @()
        { Start-CPInteractive -Credential $adminCredential } | Should -Not -Throw
        Should -Invoke Read-Host -ModuleName CertPilot -Times 1 -Exactly
    }

    It 'vraagt het account een keer als het niet is meegegeven' {
        Set-Answers '1', '1', '0'
        Start-CPInteractive
        Should -Invoke Get-Credential -ModuleName CertPilot -Times 1 -Exactly
        Should -Invoke Get-CPCertificateInventory -ModuleName CertPilot -Times 2 -Exactly -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\admin' }
    }

    It 'stopt meteen met een duidelijke fout als de configuratie niet klopt' {
        Mock Import-CPConfiguration -ModuleName CertPilot { throw 'Configuratiebestand niet gevonden: x' }
        { Start-CPInteractive -Credential $adminCredential } | Should -Throw -ExpectedMessage 'Configuratiebestand niet gevonden*'
        Should -Invoke Read-Host -ModuleName CertPilot -Times 0
    }

    It 'geeft -ConfigurationPath door aan de functies' {
        Set-Answers '1', '0'
        Start-CPInteractive -Credential $adminCredential -ConfigurationPath 'C:\test.psd1'
        Should -Invoke Import-CPConfiguration -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Path -eq 'C:\test.psd1' }
        Should -Invoke Get-CPCertificateInventory -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $ConfigurationPath -eq 'C:\test.psd1' }
    }

    Context 'keuze 1 en 2' {
        It 'keuze 1 haalt inventaris en status op' {
            Set-Answers '1', '0'
            Start-CPInteractive -Credential $adminCredential
            Should -Invoke Get-CPCertificateInventory -ModuleName CertPilot -Times 1 -Exactly
            Should -Invoke Test-CPCertificateExpiry -ModuleName CertPilot -Times 1
        }

        It 'keuze 2 maakt het rapport en opent de HTML' {
            Set-Answers '2', '0'
            Start-CPInteractive -Credential $adminCredential
            Should -Invoke Export-CPReport -ModuleName CertPilot -Times 1
            Should -Invoke Invoke-Item -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'C:\rapporten\r.html' }
        }

        It 'bewaart de inventaris: keuze 1 en daarna 2 bevraagt de servers maar een keer' {
            Set-Answers '1', '2', '0'
            Start-CPInteractive -Credential $adminCredential
            Should -Invoke Get-CPCertificateInventory -ModuleName CertPilot -Times 1 -Exactly
        }
    }

    Context 'keuze 3: vernieuwen' {
        It 'vernieuwt alleen wat niet OK is, na bevestiging, met aanvragen en installeren' {
            Set-Answers '3', 'j', '0'
            Start-CPInteractive -Credential $adminCredential
            Should -Invoke Invoke-CPCertificateRenewal -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $InputObject.Subject -eq 'CN=kritiek-01' }
            Should -Invoke Invoke-CPCertificateRenewal -ModuleName CertPilot -Times 0 -ParameterFilter { $InputObject.Subject -eq 'CN=ok-01' }
            Should -Invoke Install-CPCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $RemoveOldCertificate -and $Credential.UserName -eq 'CERTPILOT\admin' }
        }

        It 'toont ook de mislukte aanvragen, en installeert alleen wat aangevraagd is' {
            $script:status = @(
                New-StatusItem -Name 'kritiek-01' -Days 3 -Status 'Kritiek'
                New-StatusItem -Name 'vervallen-01' -Days -5 -Status 'Vervallen'
            )
            Mock Invoke-CPCertificateRenewal -ModuleName CertPilot {
                process {
                    $result = if ($InputObject.Subject -eq 'CN=vervallen-01') { 'Mislukt' } else { 'Aangevraagd' }
                    [PSCustomObject]@{ PSTypeName = 'CertPilot.RenewalResult'; Result = $result; Subject = $InputObject.Subject; Message = 'CA niet bereikbaar' }
                }
            }
            # Vangt op wat in de tabellen terechtkomt.
            $script:shown = New-Object System.Collections.Generic.List[object]
            Mock Format-Table -ModuleName CertPilot { process { $script:shown.Add($InputObject) } }
            Set-Answers '3', 'j', '0'
            Start-CPInteractive -Credential $adminCredential

            Should -Invoke Install-CPCertificate -ModuleName CertPilot -Times 1 -Exactly
            Should -Invoke Install-CPCertificate -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $InputObject.Subject -eq 'CN=kritiek-01' }
            $failed = @($script:shown | Where-Object { $_.Result -eq 'Mislukt' })
            $failed | Should -HaveCount 1
            $failed[0].Subject | Should -Be 'CN=vervallen-01'
            $failed[0].Message | Should -Be 'CA niet bereikbaar'
            @($script:shown | Where-Object { $_.Result -eq 'Geinstalleerd' }) | Should -HaveCount 1
            Should -Invoke Write-Host -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Object -eq '1 Geinstalleerd, 1 Mislukt' -and $ForegroundColor -eq 'Yellow' }
        }

        It 'toont een groene samenvatting als alles gelukt is' {
            Set-Answers '3', 'j', '0'
            Start-CPInteractive -Credential $adminCredential
            Should -Invoke Write-Host -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Object -eq '1 Geinstalleerd' -and $ForegroundColor -eq 'Green' }
        }

        It 'verandert niets zonder bevestiging' {
            Set-Answers '3', 'n', '0'
            Start-CPInteractive -Credential $adminCredential
            Should -Invoke Invoke-CPCertificateRenewal -ModuleName CertPilot -Times 0
            Should -Invoke Install-CPCertificate -ModuleName CertPilot -Times 0
        }

        It 'zegt dat er niets te doen is als alles OK is, en vraagt dan geen bevestiging' {
            $script:status = @(New-StatusItem -Name 'ok-01' -Days 35 -Status 'OK')
            Set-Answers '3', '0'
            Start-CPInteractive -Credential $adminCredential
            Should -Invoke Read-Host -ModuleName CertPilot -Times 2 -Exactly
            Should -Invoke Invoke-CPCertificateRenewal -ModuleName CertPilot -Times 0
        }

        It 'zegt niet dat alles OK is als er geen certificaten gevonden werden' {
            Mock Get-CPCertificateInventory -ModuleName CertPilot { }
            Set-Answers '3', '2', '0'
            Start-CPInteractive -Credential $adminCredential
            Should -Invoke Write-Host -ModuleName CertPilot -Times 2 -Exactly -ParameterFilter { "$Object" -eq 'Er werden geen certificaten gevonden. Kijk de waarschuwingen hierboven na.' }
            Should -Invoke Write-Host -ModuleName CertPilot -Times 0 -ParameterFilter { "$Object" -like 'Er is niets te vernieuwen*' }
            Should -Invoke Export-CPReport -ModuleName CertPilot -Times 0
            Should -Invoke Invoke-CPCertificateRenewal -ModuleName CertPilot -Times 0
        }

        It 'haalt na een vernieuwing een nieuwe inventaris op' {
            Set-Answers '3', 'j', '1', '0'
            Start-CPInteractive -Credential $adminCredential
            Should -Invoke Get-CPCertificateInventory -ModuleName CertPilot -Times 2 -Exactly
        }
    }

    Context 'keuze 4 en fouten' {
        It 'keuze 4 toont het logbestand van vandaag' {
            $logDirectory = Join-Path $TestDrive 'logs'
            New-Item -ItemType Directory -Path $logDirectory | Out-Null
            Set-Content -Path (Join-Path $logDirectory ('certpilot-{0}.log' -f (Get-Date -Format 'yyyy-MM-dd'))) -Value 'regel'
            Mock Get-CPLogDirectory -ModuleName CertPilot { $logDirectory }
            Set-Answers '4', '0'
            Start-CPInteractive -Credential $adminCredential
            Should -Invoke Out-Host -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $InputObject -eq 'regel' }
        }

        It 'keuze 5 zonder blok Discovery legt uit wat er nodig is, en scant niets' {
            Mock Find-CPTlsEndpoint -ModuleName CertPilot { }
            Set-Answers '5', '0'
            Start-CPInteractive -Credential $adminCredential
            Should -Invoke Find-CPTlsEndpoint -ModuleName CertPilot -Times 0
            Should -Invoke Write-Host -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { "$Object" -like 'Zet een blok Discovery*' }
        }

        Context 'keuze 5 met een blok Discovery' {
            BeforeEach {
                Mock Import-CPConfiguration -ModuleName CertPilot {
                    [PSCustomObject]@{ Servers = [string[]]@('WEB1'); ReportPath = 'C:\rapporten'; Discovery = [PSCustomObject]@{ ZoneName = 'certpilot.local'; DnsServer = 'dc1'; Port = [int[]]@(443) } }
                }
                Mock Find-CPTlsEndpoint -ModuleName CertPilot {
                    [PSCustomObject]@{ PSTypeName = 'CertPilot.TlsEndpoint'; ComputerName = 'ok-01.certpilot.local'; Status = 'OK'; InConfiguration = $true }
                    [PSCustomObject]@{ PSTypeName = 'CertPilot.TlsEndpoint'; ComputerName = 'nas.certpilot.local'; Status = 'Kritiek'; InConfiguration = $false }
                }
            }

            It 'scant met het account en de configuratie, en meldt wat niet in Servers staat' {
                Set-Answers '5', 'n', '0'
                Start-CPInteractive -Credential $adminCredential -ConfigurationPath 'C:\test.psd1'
                Should -Invoke Find-CPTlsEndpoint -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                    $Credential.UserName -eq 'CERTPILOT\admin' -and $ConfigurationPath -eq 'C:\test.psd1'
                }
                Should -Invoke Write-Host -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { "$Object" -eq '1 certificaat/certificaten op een server die niet in Servers staat.' }
                Should -Invoke Export-CPReport -ModuleName CertPilot -Times 0
            }

            It 'maakt na een j een rapport van de scan en opent de HTML' {
                Set-Answers '5', 'j', '0'
                Start-CPInteractive -Credential $adminCredential
                Should -Invoke Export-CPReport -ModuleName CertPilot -Times 2 -Exactly -ParameterFilter { $InputObject.PSObject.TypeNames[0] -eq 'CertPilot.TlsEndpoint' }
                Should -Invoke Invoke-Item -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'C:\rapporten\r.html' }
            }

            It 'vraagt geen rapport als er niets gevonden werd' {
                Mock Find-CPTlsEndpoint -ModuleName CertPilot { }
                Set-Answers '5', '0'
                Start-CPInteractive -Credential $adminCredential
                Should -Invoke Write-Host -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { "$Object" -eq 'Geen certificaten gevonden.' }
                Should -Invoke Read-Host -ModuleName CertPilot -Times 2 -Exactly
            }
        }

        Context 'keuze 6: dashboard' {
            BeforeEach {
                Mock Export-CPDashboard -ModuleName CertPilot { end { [System.IO.FileInfo]'C:\rapporten\certpilot-dashboard.html' } }
                Mock Find-CPTlsEndpoint -ModuleName CertPilot { [PSCustomObject]@{ PSTypeName = 'CertPilot.TlsEndpoint'; ComputerName = 'nas.local' } }
            }

            It 'maakt het dashboard van de inventaris en opent het, zonder scan zonder blok Discovery' {
                Set-Answers '6', '0'
                Start-CPInteractive -Credential $adminCredential -ConfigurationPath 'C:\test.psd1'
                Should -Invoke Export-CPDashboard -ModuleName CertPilot -Times 1 -ParameterFilter {
                    $ConfigurationPath -eq 'C:\test.psd1' -and -not $PesterBoundParameters.ContainsKey('Scan')
                }
                Should -Invoke Find-CPTlsEndpoint -ModuleName CertPilot -Times 0
                Should -Invoke Invoke-Item -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'C:\rapporten\certpilot-dashboard.html' }
            }

            It 'scant eerst met een blok Discovery' {
                Mock Import-CPConfiguration -ModuleName CertPilot {
                    [PSCustomObject]@{ Servers = [string[]]@('WEB1'); ReportPath = 'C:\rapporten'; Discovery = [PSCustomObject]@{ ZoneName = 'certpilot.local'; DnsServer = 'dc1' } }
                }
                Set-Answers '6', '0'
                Start-CPInteractive -Credential $adminCredential
                Should -Invoke Find-CPTlsEndpoint -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\admin' }
                Should -Invoke Export-CPDashboard -ModuleName CertPilot -Times 1 -ParameterFilter { $Scan[0].ComputerName -eq 'nas.local' }
            }

            It 'gebruikt de bewaarde inventaris van keuze 1' {
                Set-Answers '1', '6', '0'
                Start-CPInteractive -Credential $adminCredential
                Should -Invoke Get-CPCertificateInventory -ModuleName CertPilot -Times 1 -Exactly
            }
        }

        It 'meldt een onbekende keuze en toont het menu opnieuw' {
            Set-Answers '9', '0'
            Start-CPInteractive -Credential $adminCredential
            Should -Invoke Write-Host -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Object -like 'Onbekende keuze: 9*' }
            Should -Invoke Read-Host -ModuleName CertPilot -Times 2 -Exactly
        }

        It 'toont en logt een fout, en gaat verder met het menu' {
            Mock Get-CPCertificateInventory -ModuleName CertPilot { throw 'WinRM cannot complete the operation' }
            Set-Answers '1', '0'
            { Start-CPInteractive -Credential $adminCredential } | Should -Not -Throw
            Should -Invoke Write-Host -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Object -eq 'Fout: WinRM cannot complete the operation' }
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' -and $Message -like 'Menu, keuze 1:*' }
            Should -Invoke Read-Host -ModuleName CertPilot -Times 2 -Exactly
        }
    }
}
