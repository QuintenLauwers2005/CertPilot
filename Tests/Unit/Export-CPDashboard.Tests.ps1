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
        Mock Import-CPConfiguration -ModuleName CertPilot { [PSCustomObject]@{ ReportPath = $script:folder } }
        $file = $script:items | Export-CPDashboard
        $file.DirectoryName | Should -Be $script:folder
    }

    It 'zegt wat er ontbreekt zonder -Path en zonder configuratie' {
        Mock Import-CPConfiguration -ModuleName CertPilot { throw 'Configuratiebestand niet gevonden' }
        { $script:items | Export-CPDashboard } | Should -Throw -ExpectedMessage 'Geef -Path op, of zet ReportPath in de configuratie.*'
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

    It 'schrijft niets met -WhatIf' {
        $null = $script:items | Export-CPDashboard -Path $script:folder -WhatIf
        Test-Path -LiteralPath $script:folder | Should -BeFalse
    }
}
