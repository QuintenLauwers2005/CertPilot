BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force

    function New-StatusItem {
        param(
            [string]$Name,
            [int]$DaysRemaining,
            [string]$Status,
            [string]$Issuer = 'CN=CertPilot-Lab-CA Intermediate CA, O=CertPilot-Lab-CA',
            [string[]]$Sites = @($Name),
            [string]$Computer = 'WEB1'
        )
        [PSCustomObject]@{
            PSTypeName    = 'CertPilot.CertificateInventoryItem'
            ComputerName  = $Computer
            Thumbprint    = ('{0:X40}' -f [math]::Abs($DaysRemaining + 1000))
            Subject       = "CN=$Name.certpilot.local"
            Issuer        = $Issuer
            DnsNames      = @("$Name.certpilot.local")
            NotAfter      = (Get-Date).Date.AddDays($DaysRemaining)
            DaysRemaining = $DaysRemaining
            Sites         = $Sites
            Status        = $Status
        }
    }
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'Export-CPDashboard' {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
        # Een eigen Config\CertPilot.psd1 op deze pc mag de tests niet beinvloeden.
        Mock Test-Path -ModuleName CertPilot { & (Get-Command -Name Test-Path -CommandType Cmdlet) @PesterBoundParameters }
        Mock Test-Path -ModuleName CertPilot -ParameterFilter { $LiteralPath -like '*Config\CertPilot.psd1' } { $false }
        $script:folder = Join-Path $TestDrive ([guid]::NewGuid())
        $script:items = @(
            New-StatusItem -Name 'ok-01' -DaysRemaining 200 -Status 'OK'
            New-StatusItem -Name 'ok-02' -DaysRemaining 40 -Status 'OK' -Issuer 'CN=CertPilot-Lab-AD-CA, DC=certpilot, DC=local'
            New-StatusItem -Name 'waarschuwing-01' -DaysRemaining 12 -Status 'Waarschuwing' -Issuer 'CN=waarschuwing-01.certpilot.local'
            New-StatusItem -Name 'kritiek-01' -DaysRemaining 3 -Status 'Kritiek'
            New-StatusItem -Name 'vervallen-01' -DaysRemaining -30 -Status 'Vervallen' -Issuer 'CN=vervallen-01.certpilot.local'
        )
        function Get-Dashboard { Get-Content -LiteralPath (Join-Path $script:folder 'certpilot-dashboard.html') -Raw }
    }

    It 'is een publieke functie met help en voorbeelden' {
        @((Get-Help Export-CPDashboard).Examples.Example).Count | Should -BeGreaterOrEqual 3
    }

    It 'schrijft certpilot-dashboard.html in de map, en maakt de map aan' {
        $file = $script:items | Export-CPDashboard -Path $script:folder
        $file | Should -BeOfType [System.IO.FileInfo]
        $file.Name | Should -Be 'certpilot-dashboard.html'
        $file.DirectoryName | Should -Be $script:folder
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -like 'Dashboard geschreven: *certpilot-dashboard.html (5 certificaten)' }
    }

    It 'overschrijft het dashboard bij een nieuwe uitvoering' {
        $null = $script:items | Export-CPDashboard -Path $script:folder
        $null = $script:items[0] | Export-CPDashboard -Path $script:folder
        @(Get-ChildItem -LiteralPath $script:folder).Count | Should -Be 1
        Get-Dashboard | Should -BeLike '*1 certificaten op 1 server(s)*'
    }

    It 'toont een tegel per status met het aantal' {
        $null = $script:items | Export-CPDashboard -Path $script:folder
        $html = Get-Dashboard
        foreach ($expected in @{ Vervallen = 1; Kritiek = 1; Waarschuwing = 1; OK = 2 }.GetEnumerator()) {
            $html | Should -Match ('<div class="tile status-{0}" data-status="{0}"><div class="count">{1}</div>' -f $expected.Key, $expected.Value)
        }
    }

    It 'zet in de tijdlijn alleen wat binnen TimelineDays vervalt, ook wat al vervallen is' {
        $null = $script:items | Export-CPDashboard -Path $script:folder
        $timeline = [regex]::Match((Get-Dashboard), '(?s)<section id="tijdlijn">.*?</section>').Value
        $timeline | Should -Match 'vervallen-01'
        $timeline | Should -Match 'vervallen sinds 30 d'
        $timeline | Should -Match 'ok-02'
        $timeline | Should -Not -Match 'ok-01'
        $timeline | Should -Match 'Vervalt binnen 60 dagen'
    }

    It 'past de tijdlijn aan met -TimelineDays' {
        $null = $script:items | Export-CPDashboard -Path $script:folder -TimelineDays 365
        [regex]::Match((Get-Dashboard), '(?s)<section id="tijdlijn">.*?</section>').Value | Should -Match 'ok-01'
    }

    It 'meldt een lege tijdlijn' {
        $null = $script:items[0] | Export-CPDashboard -Path $script:folder
        Get-Dashboard | Should -Match 'Geen enkel certificaat vervalt binnen 60 dagen'
    }

    It 'telt per uitgever, met Self-signed apart' {
        $null = $script:items | Export-CPDashboard -Path $script:folder
        $issuers = [regex]::Match((Get-Dashboard), '(?s)<section id="uitgevers">.*?</section>').Value
        $issuers | Should -Match '<div>CertPilot-Lab-CA Intermediate CA</div>.*<div class="days">2</div>'
        $issuers | Should -Match '<div>Self-signed</div>.*<div class="days">2</div>'
        $issuers | Should -Match '<div>CertPilot-Lab-AD-CA</div>.*<div class="days">1</div>'
    }

    It 'zet elk certificaat in de tabel, de meest dringende eerst' {
        $null = $script:items | Export-CPDashboard -Path $script:folder
        $rows = [regex]::Matches((Get-Dashboard), '<tr class="status-(\w+)"') | ForEach-Object { $_.Groups[1].Value }
        $rows | Should -Be @('Vervallen', 'Kritiek', 'Waarschuwing', 'OK', 'OK')
    }

    It 'codeert waarden uit het certificaat, zodat er geen code in het dashboard komt' {
        $evil = New-StatusItem -Name 'x' -DaysRemaining 3 -Status 'Kritiek' -Sites @('<img src=x onerror=alert(1)>')
        $evil.Subject = 'CN=<script>alert("x")</script>'
        $evil.Issuer = 'CN=<b>ca</b>'
        $null = $evil | Export-CPDashboard -Path $script:folder
        $html = Get-Dashboard
        $html | Should -Not -Match '<script>alert'
        $html | Should -Not -Match '<img src=x'
        $html | Should -Not -Match '<b>ca</b>'
        $html | Should -Match '&lt;script&gt;alert\(&quot;x&quot;\)&lt;/script&gt;'
    }

    It 'laadt niets van buiten: geen externe bronnen, en een CSP die dat verbiedt' {
        $null = $script:items | Export-CPDashboard -Path $script:folder
        $html = Get-Dashboard
        $html | Should -Not -Match '(src|href)\s*=\s*"(https?:)?//'
        $html | Should -Match "Content-Security-Policy"" content=""default-src 'none'"
    }

    It 'neemt de map uit ReportPath in de configuratie' {
        Mock Test-Path -ModuleName CertPilot -ParameterFilter { $LiteralPath -like '*Config\CertPilot.psd1' } { $true }
        Mock Import-CPConfiguration -ModuleName CertPilot { [PSCustomObject]@{ Path = 'x'; ReportPath = $script:folder; LogPath = $null; CriticalDays = 7; WarningDays = 16 } }
        $file = $script:items | Export-CPDashboard
        $file.DirectoryName | Should -Be $script:folder
    }

    It 'zegt wat er ontbreekt zonder -Path en zonder configuratie' {
        { $script:items | Export-CPDashboard } | Should -Throw -ExpectedMessage 'Geef -Path op, of zet ReportPath in de configuratie.'
    }

    It 'zegt wat er ontbreekt zonder -Path en met een ongeldige configuratie' {
        Mock Test-Path -ModuleName CertPilot -ParameterFilter { $LiteralPath -like '*Config\CertPilot.psd1' } { $true }
        Mock Import-CPConfiguration -ModuleName CertPilot { throw 'Fout in configuratiebestand' }
        { $script:items | Export-CPDashboard } | Should -Throw -ExpectedMessage 'Geef -Path op, of zet ReportPath in de configuratie. Fout in configuratiebestand'
    }

    It 'weigert een certificaat zonder Status' {
        $item = New-StatusItem -Name 'x' -DaysRemaining 3 -Status 'Kritiek'
        $item.PSObject.Properties.Remove('Status')
        { $item | Export-CPDashboard -Path $script:folder } | Should -Throw -ExpectedMessage '*Test-CPCertificateExpiry*'
    }

    It 'waarschuwt en schrijft niets zonder certificaten' {
        $null = @() | Export-CPDashboard -Path $script:folder -WarningVariable warnings -WarningAction SilentlyContinue
        $warnings | Should -Be 'Geen certificaten ontvangen; er is geen dashboard geschreven.'
        Test-Path -LiteralPath $script:folder | Should -BeFalse
    }

    Context 'drempels in de tijdlijn' {
        It 'zet een lijn op CriticalDays en WarningDays' {
            $null = $script:items | Export-CPDashboard -Path $script:folder -CriticalDays 7 -WarningDays 16
            $timeline = [regex]::Match((Get-Dashboard), '(?s)<section id="tijdlijn">.*?</section>').Value
            $timeline | Should -Match '<div class="marker" style="left: 11.7%"></div><div class="marker" style="left: 26.7%"></div>'
            $timeline | Should -Match 'Kritiek: minder dan 7 dagen'
            $timeline | Should -Match 'Waarschuwing: minder dan 16 dagen'
        }

        It 'gebruikt 7 en 30 zonder configuratie, en laat een lijn buiten de tijdlijn weg' {
            $null = $script:items | Export-CPDashboard -Path $script:folder -TimelineDays 20
            $timeline = [regex]::Match((Get-Dashboard), '(?s)<section id="tijdlijn">.*?</section>').Value
            $timeline | Should -Match 'left: 35%'
            $timeline | Should -Not -Match 'Waarschuwing: minder dan'
        }

        It 'neemt de drempels uit de configuratie' {
            Mock Test-Path -ModuleName CertPilot -ParameterFilter { $LiteralPath -like '*Config\CertPilot.psd1' } { $true }
            Mock Import-CPConfiguration -ModuleName CertPilot { [PSCustomObject]@{ Path = 'x'; ReportPath = $script:folder; LogPath = $null; CriticalDays = 10; WarningDays = 20 } }
            $null = $script:items | Export-CPDashboard
            Get-Dashboard | Should -Match 'Kritiek: minder dan 10 dagen.*Waarschuwing: minder dan 20 dagen'
        }
    }

    Context 'trend' {
        BeforeEach {
            $null = New-Item -ItemType Directory -Path $script:folder -Force
            function New-Report([datetime]$When, [string[]]$Statuses, [string]$Delimiter = ',') {
                $name = 'certpilot-rapport-{0}.csv' -f $When.ToString('yyyy-MM-dd-HHmmss')
                $Statuses | ForEach-Object { [PSCustomObject]@{ Subject = 'CN=x'; Status = $_ } } |
                    Export-Csv -LiteralPath (Join-Path $script:folder $name) -Delimiter $Delimiter -NoTypeInformation
            }
        }

        It 'toont per dag het laatste rapport, ook met een puntkomma als scheidingsteken' {
            $today = (Get-Date).Date
            New-Report -When $today.AddDays(-2).AddHours(8) -Statuses 'Kritiek', 'OK'
            New-Report -When $today.AddDays(-2).AddHours(20) -Statuses 'OK', 'OK', 'OK'
            New-Report -When $today.AddDays(-1).AddHours(9) -Statuses 'Vervallen', 'Waarschuwing' -Delimiter ';'
            New-Report -When $today.AddDays(-40) -Statuses 'OK'
            Set-Content -LiteralPath (Join-Path $script:folder 'certpilot-scan-2026-01-01-000000.csv') -Value 'Status'

            $null = $script:items | Export-CPDashboard -Path $script:folder
            $trend = [regex]::Match((Get-Dashboard), '(?s)<section id="trend">.*?</section>').Value
            $days = [regex]::Matches($trend, 'title="([^"]+)"') | ForEach-Object { $_.Groups[1].Value }
            $days | Should -Be @(
                ('{0}: 0 Vervallen, 0 Kritiek, 0 Waarschuwing, 3 OK' -f $today.AddDays(-2).ToString('yyyy-MM-dd'))
                ('{0}: 1 Vervallen, 0 Kritiek, 1 Waarschuwing, 0 OK' -f $today.AddDays(-1).ToString('yyyy-MM-dd'))
            )
            $trend | Should -Match $today.AddDays(-1).ToString('dd/MM')
        }

        It 'meldt dat er nog geen rapporten zijn' {
            $null = $script:items | Export-CPDashboard -Path $script:folder -HistoryDays 7
            Get-Dashboard | Should -Match 'Nog geen rapporten van Export-CPReport in de laatste 7 dagen'
        }
    }

    Context 'laatste automatische vernieuwingen' {
        BeforeEach {
            $script:logs = Join-Path $TestDrive ([guid]::NewGuid())
            $null = New-Item -ItemType Directory -Path $script:logs
            $first = 1..6 | ForEach-Object { '2026-11-0{0} 07:00:05 [Info] Automatische vernieuwing klaar: 15 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt' -f $_ }
            $second = @(
                '2026-11-16 07:00:01 [Info] Inventaris gestart voor 1 server(s): 192.168.56.20'
                '2026-11-16 15:47:39 [Warning] Automatische vernieuwing klaar: 16 certificaten, 1 te vernieuwen, 0 geinstalleerd, 1 mislukt'
                '2026-11-16 19:47:46 [Info] Automatische vernieuwing klaar: 16 certificaten, 1 te vernieuwen, 1 geinstalleerd, 0 mislukt'
                '2026-11-16 23:43:13 [Info] Automatische vernieuwing klaar: 16 certificaten, 6 te vernieuwen, 6 geinstalleerd, 0 mislukt'
                '2026-11-16 23:50:00 [Info] Automatische vernieuwing klaar: 16 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt'
                '2026-11-16 23:55:00 [Info] Automatische vernieuwing klaar: 16 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt'
            )
            Set-Content -LiteralPath (Join-Path $script:logs 'certpilot-2026-11-01.log') -Value $first
            Set-Content -LiteralPath (Join-Path $script:logs 'certpilot-2026-11-16.log') -Value $second
        }

        It 'toont de laatste 10, de nieuwste eerst, met een mislukte uitvoering in het rood' {
            $null = $script:items | Export-CPDashboard -Path $script:folder -LogPath $script:logs
            $runs = [regex]::Match((Get-Dashboard), '(?s)<section id="uitvoeringen">.*?</section>').Value
            $times = [regex]::Matches($runs, '<tr><td>([^<]+)</td>') | ForEach-Object { $_.Groups[1].Value }
            $times | Should -HaveCount 10
            $times[0] | Should -Be '2026-11-16 23:55:00'
            $times[-1] | Should -Be '2026-11-02 07:00:05'
            $runs | Should -Match '<tr><td>2026-11-16 15:47:39</td><td class="num">16</td><td class="num">1</td><td class="num">0</td><td class="num failed">1</td></tr>'
        }

        It 'neemt LogPath uit de configuratie' {
            Mock Test-Path -ModuleName CertPilot -ParameterFilter { $LiteralPath -like '*Config\CertPilot.psd1' } { $true }
            Mock Import-CPConfiguration -ModuleName CertPilot { [PSCustomObject]@{ Path = 'x'; ReportPath = $script:folder; LogPath = $script:logs; CriticalDays = 7; WarningDays = 16 } }
            $null = $script:items | Export-CPDashboard
            Get-Dashboard | Should -Match '2026-11-16 23:43:13'
        }

        It 'meldt een log zonder uitvoeringen' {
            $empty = (New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
            $null = $script:items | Export-CPDashboard -Path $script:folder -LogPath $empty
            Get-Dashboard | Should -Match 'Nog geen automatische vernieuwing in het log'
        }

        It 'laat de sectie weg zonder LogPath' {
            $null = $script:items | Export-CPDashboard -Path $script:folder
            Get-Dashboard | Should -Not -Match 'id="uitvoeringen"'
        }
    }

    Context 'netwerkscan' {
        BeforeEach {
            function New-Endpoint([string]$Name, [object]$InConfiguration, [bool]$SelfSigned, [string]$Thumbprint = ('E' * 40)) {
                [PSCustomObject]@{
                    PSTypeName = 'CertPilot.TlsEndpoint'; ComputerName = $Name; Address = '192.168.56.30'; Port = 443
                    Subject = "CN=$Name"; Issuer = if ($SelfSigned) { "CN=$Name" } else { 'CN=Andere CA' }; SelfSigned = $SelfSigned
                    Thumbprint = $Thumbprint; DaysRemaining = 50; Status = 'OK'; InConfiguration = $InConfiguration
                }
            }
            $script:scan = @(
                New-Endpoint -Name 'onbekend.local' -InConfiguration $false -SelfSigned $false
                New-Endpoint -Name 'zelf.certpilot.local' -InConfiguration $true -SelfSigned $true
                New-Endpoint -Name 'beheerd.certpilot.local' -InConfiguration $true -SelfSigned $false
                New-Endpoint -Name 'dicht.local' -InConfiguration $false -SelfSigned $false -Thumbprint $null
            )
        }

        It 'toont wat niet in Servers staat en wat self-signed is, met een opmerking' {
            $null = $script:items | Export-CPDashboard -Path $script:folder -Scan $script:scan
            $section = [regex]::Match((Get-Dashboard), '(?s)<section id="scan">.*?</section>').Value
            $section | Should -Match '3 eindpunt\(en\) met een certificaat gescand; 1 niet op een server uit de configuratie, 1 self-signed'
            $section | Should -Match '<td>onbekend.local</td>.*<td>niet in Servers</td>'
            $section | Should -Match '<td>zelf.certpilot.local</td>.*<td>self-signed</td>'
            $section | Should -Not -Match 'beheerd.certpilot.local'
            $section | Should -Not -Match 'dicht.local'
        }

        It 'codeert ook de waarden uit de scan' {
            $evil = New-Endpoint -Name 'x' -InConfiguration $false -SelfSigned $false
            $evil.Subject = 'CN=<script>alert(1)</script>'
            $null = $script:items | Export-CPDashboard -Path $script:folder -Scan $evil
            Get-Dashboard | Should -Not -Match '<script>alert'
        }

        It 'laat de sectie weg zonder -Scan' {
            $null = $script:items | Export-CPDashboard -Path $script:folder
            Get-Dashboard | Should -Not -Match 'id="scan"'
        }
    }

    It 'schrijft niets met -WhatIf' {
        $null = $script:items | Export-CPDashboard -Path $script:folder -WhatIf
        Test-Path -LiteralPath $script:folder | Should -BeFalse
    }
}
