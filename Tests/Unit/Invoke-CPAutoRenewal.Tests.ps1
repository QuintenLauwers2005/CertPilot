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

        $script:notification = $null
        $script:discovery = $null
        $script:steps = New-Object System.Collections.Generic.List[string]
        Mock Write-CPLog -ModuleName CertPilot { if ($Message -like 'Automatische vernieuwing klaar*') { $script:steps.Add('samenvatting') } }
        Mock Import-CPConfiguration -ModuleName CertPilot { [PSCustomObject]@{ Notification = $script:notification; Discovery = $script:discovery } }
        Mock Export-CPDashboard -ModuleName CertPilot { end { $script:steps.Add('dashboard'); [System.IO.FileInfo]'C:\rapporten\certpilot-dashboard.html' } }
        Mock Find-CPTlsEndpoint -ModuleName CertPilot { [PSCustomObject]@{ PSTypeName = 'CertPilot.TlsEndpoint'; ComputerName = 'nas.local'; Thumbprint = 'B' * 40 } }
        Mock Send-CPTeamsNotification -ModuleName CertPilot { $true }
        Mock Wait-CPNetwork -ModuleName CertPilot { $true }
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

        It 'stopt met "Geen netwerk" als er na het wachten geen netwerk is, en noemt geen server onbereikbaar' {
            Mock Wait-CPNetwork -ModuleName CertPilot { $false }
            { Invoke-CPAutoRenewal -AccountFile $accountFile } | Should -Throw -ExpectedMessage 'Geen netwerk:*niets veranderd.'
            Should -Invoke Get-CPCertificateInventory -ModuleName CertPilot -Times 0
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' -and $Message -like 'Automatische vernieuwing gestopt: Geen netwerk*' }
        }

        It 'stopt als de inventaris faalt, en logt de fout' {
            Mock Get-CPCertificateInventory -ModuleName CertPilot { throw 'Configuratiebestand niet gevonden' }
            { Invoke-CPAutoRenewal -AccountFile $accountFile } | Should -Throw -ExpectedMessage 'Configuratiebestand niet gevonden'
            Should -Invoke Invoke-CPCertificateRenewal -ModuleName CertPilot -Times 0
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' -and $Message -like '*gestopt*' }
        }
    }

    Context 'het dashboard' {
        It 'werkt het dashboard bij na de samenvatting, met de nieuwe inventaris' {
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile -ConfigurationPath 'C:\test.psd1'
            # Een mock draait per object uit de pipeline; de volgorde telt.
            $script:steps[0] | Should -Be 'samenvatting'
            $script:steps | Should -Contain 'dashboard'
            Should -Invoke Export-CPDashboard -ModuleName CertPilot -Times 1 -ParameterFilter {
                $ConfigurationPath -eq 'C:\test.psd1' -and -not $PesterBoundParameters.ContainsKey('Scan')
            }
            Should -Invoke Find-CPTlsEndpoint -ModuleName CertPilot -Times 0
            $result.Dashboard | Should -Be 'C:\rapporten\certpilot-dashboard.html'
        }

        It 'scant met het blok Discovery, met het account, en geeft de scan door' {
            $script:discovery = [PSCustomObject]@{ ZoneName = 'certpilot.local'; DnsServer = 'dc1' }
            $null = Invoke-CPAutoRenewal -AccountFile $accountFile
            Should -Invoke Find-CPTlsEndpoint -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\admin' }
            Should -Invoke Export-CPDashboard -ModuleName CertPilot -Times 1 -ParameterFilter { $Scan.Count -eq 1 -and $Scan[0].ComputerName -eq 'nas.local' }
        }

        It 'maakt het dashboard zonder scan als de scan mislukt, en logt dat' {
            $script:discovery = [PSCustomObject]@{ ZoneName = 'certpilot.local'; DnsServer = 'dc1' }
            Mock Find-CPTlsEndpoint -ModuleName CertPilot { throw 'De zone kon niet gelezen worden' }
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile
            Should -Invoke Export-CPDashboard -ModuleName CertPilot -Times 1 -ParameterFilter { -not $PesterBoundParameters.ContainsKey('Scan') }
            Should -Invoke Export-CPDashboard -ModuleName CertPilot -Times 0 -ParameterFilter { $PesterBoundParameters.ContainsKey('Scan') }
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' -and $Message -eq 'Netwerkscan voor het dashboard mislukt: De zone kon niet gelezen worden' }
            $result.Success | Should -BeTrue
        }

        It 'een mislukt dashboard verandert het resultaat van de vernieuwing niet' {
            Mock Export-CPDashboard -ModuleName CertPilot { end { throw 'Toegang geweigerd' } }
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile -WarningAction SilentlyContinue
            $result.Success | Should -BeTrue
            $result.Installed | Should -Be 2
            $result.Dashboard | Should -BeNullOrEmpty
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' -and $Message -eq 'Dashboard kon niet bijgewerkt worden: Toegang geweigerd' }
        }

        It 'maakt geen dashboard zonder certificaten' {
            $script:status = @()
            $null = Invoke-CPAutoRenewal -AccountFile $accountFile
            Should -Invoke Export-CPDashboard -ModuleName CertPilot -Times 0
        }
    }

    Context 'meldingen in Teams' {
        BeforeEach {
            $script:notification = [PSCustomObject]@{ TeamsWebhookFile = 'C:\geheim\webhook.txt'; When = 'OnChange' }
        }

        It 'stuurt geen melding zonder het blok Notification' {
            $script:notification = $null
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile
            Should -Invoke Send-CPTeamsNotification -ModuleName CertPilot -Times 0
            $result.Notified | Should -BeNullOrEmpty
        }

        It 'OnChange: meldt een vernieuwing, groen, met de cijfers en het rapport' {
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile
            Should -Invoke Send-CPTeamsNotification -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $WebhookFile -eq 'C:\geheim\webhook.txt' -and $Style -eq 'Good' -and
                $Title -eq 'CertPilot: 2 certificaat/certificaten vernieuwd' -and
                $Fact['Certificaten'] -eq 4 -and $Fact['Geinstalleerd'] -eq 2 -and $Fact['Servers'] -eq 'WEB1' -and
                $Footer -eq 'Dashboard: C:\rapporten\certpilot-dashboard.html'
            }
            $result.Notified | Should -BeTrue
        }

        It 'OnChange: meldt niets als er niets te doen was' {
            $script:status = @(New-StatusItem -Name 'ok-01' -Days 35 -Status 'OK')
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile
            Should -Invoke Send-CPTeamsNotification -ModuleName CertPilot -Times 0
            $result.Notified | Should -BeFalse
        }

        It 'Always: meldt ook als er niets te doen was' {
            $script:notification.When = 'Always'
            $script:status = @(New-StatusItem -Name 'ok-01' -Days 35 -Status 'OK')
            $null = Invoke-CPAutoRenewal -AccountFile $accountFile
            Should -Invoke Send-CPTeamsNotification -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Title -eq 'CertPilot: niets te vernieuwen' }
        }

        It 'OnFailure: meldt een geslaagde vernieuwing niet' {
            $script:notification.When = 'OnFailure'
            $null = Invoke-CPAutoRenewal -AccountFile $accountFile
            Should -Invoke Send-CPTeamsNotification -ModuleName CertPilot -Times 0
        }

        It 'meldt een mislukt certificaat in het rood, met de reden' {
            $script:notification.When = 'OnFailure'
            Mock Invoke-CPCertificateRenewal -ModuleName CertPilot {
                process {
                    $result = if ($InputObject.Subject -eq 'CN=vervallen-01') { 'Mislukt' } else { 'Aangevraagd' }
                    [PSCustomObject]@{ PSTypeName = 'CertPilot.RenewalResult'; Result = $result; Subject = $InputObject.Subject; ComputerName = 'WEB1'; Message = 'CA niet bereikbaar' }
                }
            }
            $null = Invoke-CPAutoRenewal -AccountFile $accountFile
            Should -Invoke Send-CPTeamsNotification -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $Style -eq 'Attention' -and $Title -eq 'CertPilot: 1 certificaat/certificaten mislukt' -and
                $Detail -contains 'CN=vervallen-01 op WEB1: CA niet bereikbaar'
            }
        }

        It 'meldt het als alles stopt, en gooit daarna de fout' {
            $script:notification.When = 'OnFailure'
            Mock Get-CPCertificateInventory -ModuleName CertPilot { throw 'WinRM cannot complete the operation' }
            { Invoke-CPAutoRenewal -AccountFile $accountFile } | Should -Throw -ExpectedMessage 'WinRM cannot complete the operation'
            Should -Invoke Send-CPTeamsNotification -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $Style -eq 'Attention' -and $Title -eq 'CertPilot: automatische vernieuwing gestopt' -and $Detail -contains 'WinRM cannot complete the operation'
            }
        }

        It 'een mislukte melding verandert het resultaat van de vernieuwing niet' {
            Mock Send-CPTeamsNotification -ModuleName CertPilot { $false }
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile
            $result.Success | Should -BeTrue
            $result.Notified | Should -BeFalse
        }

        It 'stuurt geen melding met -WhatIf' {
            $script:notification.When = 'Always'
            $null = Invoke-CPAutoRenewal -AccountFile $accountFile -WhatIf
            Should -Invoke Send-CPTeamsNotification -ModuleName CertPilot -Times 0
        }
    }

    Context 'een server die niet bereikt wordt' {
        BeforeEach {
            # Zoals Get-CPRemoteCertificateData het doet: de andere servers gaan door,
            # de mislukte server komt als waarschuwing.
            Mock Get-CPCertificateInventory -ModuleName CertPilot {
                $script:inventoryCalls++
                Write-Warning 'Server 192.168.56.20 mislukt: Access is denied.'
                $script:status
            }
            $script:status = @(New-StatusItem -Name 'ok-01' -Days 35 -Status 'OK')
        }

        It 'is niet geslaagd, en noemt de server in het resultaat en het log' {
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile -WarningAction SilentlyContinue
            $result.Success | Should -BeFalse
            $result.Failed | Should -Be 0
            $result.Unreachable | Should -Be @('192.168.56.20')
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Warning' -and $Message -eq 'Automatische vernieuwing klaar: 1 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt, 1 server(s) niet bereikbaar: 192.168.56.20'
            }
        }

        It 'is ook niet geslaagd als geen enkele server bereikt werd' {
            $script:status = @()
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile -WarningAction SilentlyContinue
            $result.Certificates | Should -Be 0
            $result.Success | Should -BeFalse
        }

        It 'vernieuwt wel wat de andere servers nodig hebben' {
            $script:status = @(New-StatusItem -Name 'kritiek-01' -Days 3 -Status 'Kritiek')
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile -WarningAction SilentlyContinue
            $result.Installed | Should -Be 1
            $result.Success | Should -BeFalse
        }

        It 'OnFailure: meldt het in het rood, niet als "niets te vernieuwen"' {
            $script:notification = [PSCustomObject]@{ TeamsWebhookFile = 'C:\geheim\webhook.txt'; When = 'OnFailure' }
            $result = Invoke-CPAutoRenewal -AccountFile $accountFile -WarningAction SilentlyContinue
            Should -Invoke Send-CPTeamsNotification -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $Style -eq 'Attention' -and $Title -eq 'CertPilot: 1 server(s) niet bereikbaar' -and
                $Fact['Niet bereikbaar'] -eq '192.168.56.20' -and
                $Detail -contains 'Server 192.168.56.20 niet bereikbaar: Access is denied.'
            }
            $result.Notified | Should -BeTrue
        }

        It 'OnChange: meldt het ook als er niets vernieuwd werd' {
            $script:notification = [PSCustomObject]@{ TeamsWebhookFile = 'C:\geheim\webhook.txt'; When = 'OnChange' }
            $null = Invoke-CPAutoRenewal -AccountFile $accountFile -WarningAction SilentlyContinue
            Should -Invoke Send-CPTeamsNotification -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Title -eq 'CertPilot: 1 server(s) niet bereikbaar' }
        }

        It 'een mislukt certificaat gaat voor in de titel, de server staat in de details' {
            $script:notification = [PSCustomObject]@{ TeamsWebhookFile = 'C:\geheim\webhook.txt'; When = 'OnFailure' }
            $script:status = @(New-StatusItem -Name 'vervallen-01' -Days -5 -Status 'Vervallen')
            Mock Invoke-CPCertificateRenewal -ModuleName CertPilot {
                process { [PSCustomObject]@{ PSTypeName = 'CertPilot.RenewalResult'; Result = 'Mislukt'; Subject = $InputObject.Subject; ComputerName = 'WEB1'; Message = 'CA niet bereikbaar' } }
            }
            $null = Invoke-CPAutoRenewal -AccountFile $accountFile -WarningAction SilentlyContinue
            Should -Invoke Send-CPTeamsNotification -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $Title -eq 'CertPilot: 1 certificaat/certificaten mislukt' -and $Detail.Count -eq 2 -and
                $Detail -contains 'Server 192.168.56.20 niet bereikbaar: Access is denied.'
            }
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

Describe 'Get-CPUnreachableServer' {
    It 'haalt server en reden uit de waarschuwing, een keer per server' {
        $found = @(InModuleScope CertPilot {
                Get-CPUnreachableServer -Warning @(
                    [System.Management.Automation.WarningRecord]::new('Server WEB2 mislukt: Access is denied.')
                    'Server web2 mislukt: tweede poging'
                    'IIS-bindings van WEB1 konden niet gelezen worden: x'
                    $null
                )
            })
        $found.Count | Should -Be 1
        $found[0].ComputerName | Should -Be 'WEB2'
        $found[0].Reason | Should -Be 'Access is denied.'
    }

    It 'geeft niets zonder waarschuwingen' {
        InModuleScope CertPilot { @(Get-CPUnreachableServer -Warning $null).Count } | Should -Be 0
    }

    It 'herkent de echte waarschuwing van Get-CPRemoteCertificateData' {
        # Valt deze test om, dan veranderde de tekst van de waarschuwing, en ziet
        # Invoke-CPAutoRenewal een onbereikbare server niet meer.
        InModuleScope CertPilot {
            Mock Invoke-Command { }
            Mock Write-CPLog { }
            $null = Get-CPRemoteCertificateData -ComputerName 'WEB2' -WarningVariable warnings -WarningAction SilentlyContinue
            $found = @(Get-CPUnreachableServer -Warning $warnings)
            $found.ComputerName | Should -Be 'WEB2'
            $found.Reason | Should -Be 'geen gegevens ontvangen'
        }
    }
}
