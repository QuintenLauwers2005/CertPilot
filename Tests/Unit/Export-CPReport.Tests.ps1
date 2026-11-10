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
