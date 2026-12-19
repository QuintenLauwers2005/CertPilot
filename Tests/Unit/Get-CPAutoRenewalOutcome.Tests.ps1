BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force

    function Get-Outcome {
        param([datetime]$Since, [string]$Directory)
        InModuleScope CertPilot -Parameters @{ Since = $Since; Directory = $Directory } {
            param($Since, $Directory)
            Get-CPAutoRenewalOutcome -Since $Since -Directory $Directory
        }
    }
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'Get-CPAutoRenewalOutcome' {
    BeforeEach {
        # Elke test een eigen map: TestDrive blijft bestaan binnen een Describe.
        $script:folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $script:folder -ItemType Directory
        Set-Content -LiteralPath (Join-Path $script:folder 'certpilot-2026-12-17.log') -Value @(
            '2026-12-17 06:00:00 [Info] Automatische vernieuwing gestart (status: Kritiek, Vervallen)'
            '2026-12-17 06:00:09 [Info] Automatische vernieuwing klaar: 15 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt'
            '2026-12-17 07:00:01 [Info] Automatische vernieuwing gestart (status: Kritiek, Vervallen)'
            '2026-12-17 07:00:03 [Warning] Server WEB1 mislukt: WinRM cannot complete the operation.'
            '2026-12-17 07:00:05 [Warning] Automatische vernieuwing klaar: 0 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt, 1 server(s) niet bereikbaar: WEB1'
            '2026-12-17 07:30:00 [Info] Automatische vernieuwing klaar: 15 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt'
        )
    }

    It 'neemt de eerste samenvatting na de start, niet een oudere of een latere' {
        $outcome = Get-Outcome -Since ([datetime]'2026-12-17 07:00:01.4') -Directory $script:folder
        $outcome.PSObject.TypeNames[0] | Should -Be 'CertPilot.AutoRenewalOutcome'
        $outcome.Time | Should -Be ([datetime]'2026-12-17 07:00:05')
        $outcome.Success | Should -BeFalse
        $outcome.Stopped | Should -BeFalse
        $outcome.Detail | Should -Be '0 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt, 1 server(s) niet bereikbaar: WEB1'
    }

    It 'ziet een samenvatting met Info als gelukt' {
        $outcome = Get-Outcome -Since ([datetime]'2026-12-17 05:59:59') -Directory $script:folder
        $outcome.Success | Should -BeTrue
        $outcome.Detail | Should -BeLike '15 certificaten*'
    }

    It 'herkent een gestopte vernieuwing' {
        Set-Content -LiteralPath (Join-Path $script:folder 'certpilot-2026-12-18.log') -Value @(
            '2026-12-18 07:00:00 [Info] Automatische vernieuwing gestart (status: Kritiek, Vervallen)'
            '2026-12-18 07:00:00 [Error] Automatische vernieuwing gestopt: Accountbestand niet gevonden: C:\x.xml'
        )
        $outcome = Get-Outcome -Since ([datetime]'2026-12-18 07:00:00') -Directory $script:folder
        $outcome.Stopped | Should -BeTrue
        $outcome.Success | Should -BeFalse
        $outcome.Detail | Should -Be 'Accountbestand niet gevonden: C:\x.xml'
    }

    It 'leest ook het log van de volgende dag, voor een uitvoering over middernacht' {
        Set-Content -LiteralPath (Join-Path $script:folder 'certpilot-2026-12-18.log') -Value '2026-12-18 00:00:20 [Info] Automatische vernieuwing klaar: 15 certificaten, 1 te vernieuwen, 1 geinstalleerd, 0 mislukt'
        $outcome = Get-Outcome -Since ([datetime]'2026-12-17 23:59:50') -Directory $script:folder
        $outcome.Time | Should -Be ([datetime]'2026-12-18 00:00:20')
        $outcome.Success | Should -BeTrue
    }

    It 'geeft niets zonder samenvatting na de start, of zonder logbestand' {
        Get-Outcome -Since ([datetime]'2026-12-17 08:00:00') -Directory $script:folder | Should -BeNullOrEmpty
        Get-Outcome -Since ([datetime]'2026-12-01 07:00:00') -Directory $script:folder | Should -BeNullOrEmpty
    }

    It 'gebruikt standaard de map van Write-CPLog' {
        Mock Get-CPLogDirectory -ModuleName CertPilot { $script:folder }
        $outcome = InModuleScope CertPilot { Get-CPAutoRenewalOutcome -Since ([datetime]'2026-12-17 07:00:01') }
        $outcome.Detail | Should -BeLike '*niet bereikbaar: WEB1'
    }
}
