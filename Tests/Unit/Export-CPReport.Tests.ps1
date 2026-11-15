BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force

    function New-ReportItem {
        param([int]$DaysRemaining, [string]$Status, [string[]]$Sites = @(), [string]$Subject = 'CN=test', [string]$Computer = 'WEB1')
        [PSCustomObject]@{
            PSTypeName    = 'CertPilot.CertificateInventoryItem'
            ComputerName  = $Computer
            Thumbprint    = ('{0:D40}' -f [math]::Abs($DaysRemaining))
            Subject       = $Subject
            DnsNames      = [string[]]@('a.certpilot.local', 'b.certpilot.local')
            Issuer        = $Subject
            NotAfter      = [datetime]'2026-11-08 12:00' + [timespan]::FromDays($DaysRemaining)
            DaysRemaining = $DaysRemaining
            Sites         = [string[]]$Sites
            Status        = $Status
        }
    }

    function New-ScanItem {
        param([string]$Computer, [int]$Port = 443, $DaysRemaining, [string]$Status, $InConfiguration = $true, [string]$Problem)
        $hasCertificate = $null -ne $DaysRemaining
        [PSCustomObject]@{
            PSTypeName      = 'CertPilot.TlsEndpoint'
            ComputerName    = $Computer
            Address         = '192.168.56.20'
            Port            = $Port
            Subject         = if ($hasCertificate) { "CN=$Computer" } else { $null }
            DnsNames        = if ($hasCertificate) { [string[]]@($Computer) } else { [string[]]@() }
            Issuer          = if ($hasCertificate) { 'CN=Lab CA' } else { $null }
            SelfSigned      = if ($hasCertificate) { $false } else { $null }
            Thumbprint      = if ($hasCertificate) { 'C' * 40 } else { $null }
            NotAfter        = if ($hasCertificate) { [datetime]'2026-11-08 12:00' + [timespan]::FromDays($DaysRemaining) } else { $null }
            DaysRemaining   = $DaysRemaining
            Status          = $Status
            Protocol        = if ($hasCertificate) { 'Tls13' } else { $null }
            Problem         = $Problem
            InConfiguration = $InConfiguration
        }
    }

    function Get-ScanItems {
        New-ScanItem -Computer 'ok-01.certpilot.local' -DaysRemaining 40 -Status 'OK'
        New-ScanItem -Computer 'web1.certpilot.local' -Status 'Geen TLS' -Problem 'Geen TLS: reset'
        New-ScanItem -Computer 'kritiek-01.certpilot.local' -DaysRemaining 2 -Status 'Kritiek' -InConfiguration $false
    }

    function Get-TestItems {
        New-ReportItem -DaysRemaining 100 -Status 'OK' -Sites 'ok-01' -Subject 'CN=ok-01'
        New-ReportItem -DaysRemaining -5 -Status 'Vervallen' -Sites 'vervallen-01', 'extra' -Subject 'CN=vervallen-01'
        New-ReportItem -DaysRemaining 20 -Status 'Waarschuwing' -Subject 'CN=ongebruikt'
        New-ReportItem -DaysRemaining 3 -Status 'Kritiek' -Sites 'kritiek-01' -Subject 'CN=kritiek-01 & <co>'
    }
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'Export-CPReport' {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
        # Pester 6 voert een aanroep die niet aan een filter voldoet niet meer zelf uit; deze mock geeft ze door.
        Mock Test-Path -ModuleName CertPilot { & (Get-Command -Name Test-Path -CommandType Cmdlet) @PesterBoundParameters }
        Mock Test-Path -ModuleName CertPilot -ParameterFilter { $LiteralPath -like '*Config\CertPilot.psd1' } { $false }
        $script:target = Join-Path -Path (Get-PSDrive TestDrive).Root -ChildPath ([guid]::NewGuid())
    }

    Context 'een geldig rapport' {
        BeforeEach {
            $script:files = @(Get-TestItems | Export-CPReport -Path $target)
            $script:csvFile = $files | Where-Object Extension -eq '.csv'
            $script:htmlFile = $files | Where-Object Extension -eq '.html'
            $script:html = Get-Content -LiteralPath $htmlFile.FullName -Raw
        }

        It 'maakt de map aan en geeft een CSV- en een HTML-bestand terug' {
            $files | Should -HaveCount 2
            $files | ForEach-Object { $_ | Should -BeOfType [System.IO.FileInfo] }
            $csvFile.DirectoryName | Should -Be $target
            $csvFile.BaseName | Should -Be $htmlFile.BaseName
            $csvFile.BaseName | Should -Match '^certpilot-rapport-\d{4}-\d{2}-\d{2}-\d{6}$'
        }

        It 'sorteert de CSV met de meest dringende bovenaan' {
            (Import-Csv -LiteralPath $csvFile.FullName).Status | Should -Be @('Vervallen', 'Kritiek', 'Waarschuwing', 'OK')
        }

        It 'voegt de lijsten in de CSV samen tot tekst' {
            $rows = Import-Csv -LiteralPath $csvFile.FullName
            $rows[0].Sites | Should -Be 'vervallen-01, extra'
            $rows[0].DnsNames | Should -Be 'a.certpilot.local, b.certpilot.local'
            $rows[2].Sites | Should -Be ''
            Get-Content -LiteralPath $csvFile.FullName -Raw | Should -Not -BeLike '*System.*[[]]*'
        }

        It 'schrijft de vervaldatum in de CSV los van de taalinstelling' {
            (Import-Csv -LiteralPath $csvFile.FullName)[0].NotAfter | Should -Be '2026-11-03 12:00:00'
        }

        It 'toont per certificaat server, site, vervaldatum, dagen en status in de HTML' {
            $html | Should -BeLike '*<th>Server</th><th>Certificaat</th><th>Sites</th><th>Vervaldatum</th><th>Dagen resterend</th><th>Status</th>*'
            $html | Should -BeLike '*<td>WEB1</td><td>CN=vervallen-01</td><td>vervallen-01, extra</td><td>2026-11-03</td><td>-5</td>*'
        }

        It 'sorteert de HTML met de meest dringende bovenaan' {
            $order = [regex]::Matches($html, '<tr class="status-(\w+)">') | ForEach-Object { $_.Groups[1].Value }
            $order | Should -Be @('Vervallen', 'Kritiek', 'Waarschuwing', 'OK')
        }

        It 'geeft elke status een kleur via CSS' {
            $html | Should -BeLike '*<style>*.status-Vervallen {*'
            $html | Should -BeLike '*<tr class="status-Vervallen">*<td class="status">Vervallen</td></tr>*'
        }

        It 'toont (geen) bij een certificaat zonder site' {
            $html | Should -BeLike '*<td>CN=ongebruikt</td><td>(geen)</td>*'
        }

        It 'codeert speciale tekens in de HTML' {
            $html | Should -BeLike '*CN=kritiek-01 &amp; &lt;co&gt;*'
        }

        It 'toont een samenvatting per status' {
            $html | Should -BeLike '*4 certificaten*1 Vervallen*1 Kritiek*1 Waarschuwing*1 OK*'
        }

        It 'logt de geschreven bestanden' {
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -like 'CSV-rapport geschreven: *4 certificaten*' }
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -like 'HTML-rapport geschreven: *' }
        }
    }

    It 'noemt een gewoon rapport certificaatrapport' {
        $files = @(Get-TestItems | Export-CPReport -Path $target)
        $files.Name | ForEach-Object { $_ | Should -BeLike 'certpilot-rapport-*' }
        Get-Content -LiteralPath ($files | Where-Object Extension -eq '.html').FullName -Raw | Should -Match '<title>CertPilot - certificaatrapport</title>'
    }

    Context 'een rapport van een netwerkscan' {
        BeforeEach {
            $script:files = @(Get-ScanItems | Export-CPReport -Path $target)
            $script:csv = @(Import-Csv -LiteralPath ($files | Where-Object Extension -eq '.csv').FullName)
            $script:html = Get-Content -LiteralPath ($files | Where-Object Extension -eq '.html').FullName -Raw
        }

        It 'heet certpilot-scan, met een eigen titel' {
            $files | Should -HaveCount 2
            $files.Name | ForEach-Object { $_ | Should -BeLike 'certpilot-scan-*' }
            $html | Should -Match '<title>CertPilot - netwerkscan</title>'
            $html | Should -Match '3 eindpunt\(en\)'
        }

        It 'zet adres, poort en InConfiguration in de CSV, en eindpunten zonder certificaat onderaan' {
            $csv.ComputerName | Should -Be @('kritiek-01.certpilot.local', 'ok-01.certpilot.local', 'web1.certpilot.local')
            $csv[0].Address | Should -Be '192.168.56.20'
            $csv[0].Port | Should -Be '443'
            $csv[0].InConfiguration | Should -Be 'False'
            $csv[2].Status | Should -Be 'Geen TLS'
            $csv[2].NotAfter | Should -BeNullOrEmpty
            $csv[2].Problem | Should -Be 'Geen TLS: reset'
        }

        It 'toont in de HTML of de server in de configuratie staat, met de status als laatste kolom' {
            $html | Should -Match '<th>In configuratie</th><th>Status</th>'
            $html | Should -Match '<tr class="status-Kritiek"><td>kritiek-01\.certpilot\.local</td>.*<td>nee</td><td class="status">Kritiek</td></tr>'
            $html | Should -Match '<td>web1\.certpilot\.local</td><td>192\.168\.56\.20</td><td>443</td><td>\(geen\)</td>'
        }

        It 'telt de eindpunten zonder certificaat in de samenvatting' {
            $html | Should -Match '1 zonder certificaat'
            $html | Should -Match '1 Kritiek'
        }
    }

    It 'weigert een inventaris en een scan samen, en houdt het soort van het eerste object' {
        $files = @(@((Get-ScanItems), (Get-TestItems)) | ForEach-Object { $_ } |
                Export-CPReport -Path $target -ErrorAction SilentlyContinue -ErrorVariable mixErrors)
        $files.Name | ForEach-Object { $_ | Should -BeLike 'certpilot-scan-*' }
        $mixErrors | Should -HaveCount 4
        "$($mixErrors[0])" | Should -BeLike 'Een rapport is ofwel een inventaris, ofwel een netwerkscan.*'
    }

    It 'gebruikt het opgegeven scheidingsteken in de CSV' {
        $csv = Get-TestItems | Export-CPReport -Path $target -Delimiter ';' | Where-Object Extension -eq '.csv'
        (Get-Content -LiteralPath $csv.FullName -TotalCount 1) | Should -BeLike '"ComputerName";"Subject";*'
    }

    It 'schrijft niets met -WhatIf' {
        $result = Get-TestItems | Export-CPReport -Path $target -WhatIf
        $result | Should -BeNullOrEmpty
        Test-Path -LiteralPath $target | Should -BeFalse
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 0
    }

    It 'gebruikt ReportPath uit de configuratie als -Path ontbreekt' {
        $configPath = 'TestDrive:\CertPilot.psd1'
        Set-Content -Path $configPath -Value @(
            "@{ Servers = @('WEB1'); CriticalDays = 7; WarningDays = 30; LogPath = 'logs'; ReportPath = 'rapporten-uit-config' }"
        )
        $files = @(Get-TestItems | Export-CPReport -ConfigurationPath $configPath)
        $files | Should -HaveCount 2
        $files[0].DirectoryName | Should -Be (Join-Path -Path (Get-PSDrive TestDrive).Root -ChildPath 'rapporten-uit-config')
    }

    It 'geeft een duidelijke fout zonder -Path en zonder configuratie' {
        { Get-TestItems | Export-CPReport } | Should -Throw -ExpectedMessage 'Geef -Path op, of zet ReportPath in de configuratie.*'
    }

    Context 'validatie' {
        It 'weigert een pad naar een bestand' {
            $file = 'TestDrive:\bestand.txt'
            Set-Content -Path $file -Value 'x'
            { Get-TestItems | Export-CPReport -Path $file } | Should -Throw -ExpectedMessage '*is een bestand. Geef een map op.*'
        }

        It 'weigert een station dat niet bestaat' {
            $drive = [char[]](70..90) | Where-Object { -not (Test-Path -LiteralPath "${_}:\") } | Select-Object -First 1
            { Get-TestItems | Export-CPReport -Path "${drive}:\rapporten" } | Should -Throw -ExpectedMessage '*geen geldig pad*'
        }

        It 'weigert een object zonder Status en verwijst naar Test-CPCertificateExpiry' {
            $item = New-ReportItem -DaysRemaining 3 -Status 'Kritiek'
            $item.PSObject.Properties.Remove('Status')
            { $item | Export-CPReport -Path $target } | Should -Throw -ExpectedMessage '*Test-CPCertificateExpiry*'
            Test-Path -LiteralPath $target | Should -BeFalse
        }

        It 'slaat invoer van het verkeerde type over met een fout' {
            $files = @((Get-TestItems), 'tekst' | ForEach-Object { $_ } |
                    Export-CPReport -Path $target -ErrorAction SilentlyContinue -ErrorVariable inputErrors)
            $files | Should -HaveCount 2
            $inputErrors | Should -HaveCount 1
        }

        It 'waarschuwt en schrijft niets zonder invoer' {
            @() | Export-CPReport -Path $target -WarningVariable warnings -WarningAction SilentlyContinue | Should -BeNullOrEmpty
            "$warnings" | Should -BeLike '*Geen certificaten*'
            Test-Path -LiteralPath $target | Should -BeFalse
        }
    }
}
