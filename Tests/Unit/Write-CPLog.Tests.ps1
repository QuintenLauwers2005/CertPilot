BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Write-CPLog.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Get-CPLogDirectory.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Import-CPConfiguration.ps1"

    function New-ConfigFile([string]$LogPath) {
        $path = Join-Path $TestDrive ('config-{0}.psd1' -f [guid]::NewGuid())
        Set-Content -Path $path -Value "@{ Servers = @('WEB1'); CriticalDays = 7; WarningDays = 16; LogPath = '$LogPath'; ReportPath = 'rapporten' }"
        $path
    }
}

Describe 'Write-CPLog' {
    It 'schrijft een regel met tijdstip, niveau en boodschap' {
        $log = Join-Path $TestDrive 'niveau.log'
        Write-CPLog -Message 'Hallo' -Level Warning -Path $log
        Get-Content $log | Should -Match '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} \[Warning\] Hallo$'
    }

    It 'gebruikt Info als standaardniveau' {
        $log = Join-Path $TestDrive 'standaard.log'
        Write-CPLog -Message 'Hallo' -Path $log
        Get-Content $log | Should -Match '\[Info\] Hallo$'
    }

    It 'voegt regels toe in plaats van te overschrijven' {
        $log = Join-Path $TestDrive 'toevoegen.log'
        Write-CPLog -Message 'een' -Path $log
        Write-CPLog -Message 'twee' -Path $log
        Get-Content $log | Should -HaveCount 2
    }

    It 'maakt de map aan als die nog niet bestaat' {
        $log = Join-Path $TestDrive 'nieuw\diep\test.log'
        Write-CPLog -Message 'Hallo' -Path $log
        $log | Should -Exist
    }

    It 'weigert een onbekend niveau' {
        { Write-CPLog -Message 'Hallo' -Level 'Debug' -Path (Join-Path $TestDrive 'x.log') } | Should -Throw
    }

    It 'laat het script niet crashen als het logbestand niet beschrijfbaar is' {
        $blocker = Join-Path $TestDrive 'bestand.txt'
        Set-Content -Path $blocker -Value 'x'
        $log = Join-Path $blocker 'sub\test.log'
        $ErrorActionPreference = 'Stop'

        { Write-CPLog -Message 'Hallo' -Path $log -WarningAction SilentlyContinue } | Should -Not -Throw
        Write-CPLog -Message 'Hallo' -Path $log -WarningAction SilentlyContinue -WarningVariable warnings
        $warnings | Should -HaveCount 1
        "$warnings" | Should -BeLike 'Kon niet naar het logbestand*'
    }

    It 'gebruikt zonder -Path een logbestand per dag in de map van Get-CPLogDirectory' {
        Mock Get-CPLogDirectory { 'C:\CertPilot\logs' }
        Mock Test-Path { $true }
        Mock Add-Content { }
        Write-CPLog -Message 'Hallo'
        $expected = 'C:\CertPilot\logs\certpilot-{0}.log' -f (Get-Date -Format 'yyyy-MM-dd')
        Should -Invoke Add-Content -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq $expected }
    }

    It 'laat het script niet crashen als het opzoeken van de map faalt' {
        Mock Get-CPLogDirectory { throw 'onverwacht' }
        $ErrorActionPreference = 'Stop'
        { Write-CPLog -Message 'Hallo' -WarningAction SilentlyContinue } | Should -Not -Throw
        Write-CPLog -Message 'Hallo' -WarningAction SilentlyContinue -WarningVariable warnings
        "$warnings" | Should -Be 'Kon niet naar het logbestand (de logmap kon niet bepaald worden) schrijven: onverwacht'
    }
}

Describe 'Get-CPLogDirectory' {
    BeforeEach {
        # De map wordt per sessie bewaard; elke test begint opnieuw.
        $script:CPLogDirectory = $null
        $script:defaultDirectory = Join-Path $TestDrive 'standaard-logs'
    }

    It 'geeft de standaardmap zonder configuratiebestand' {
        Get-CPLogDirectory -ConfigurationPath (Join-Path $TestDrive 'bestaatniet.psd1') -DefaultDirectory $defaultDirectory |
            Should -Be $defaultDirectory
    }

    It 'geeft LogPath uit de configuratie' {
        $config = New-ConfigFile -LogPath 'C:\CertPilot\logboek'
        Get-CPLogDirectory -ConfigurationPath $config -DefaultDirectory $defaultDirectory | Should -Be 'C:\CertPilot\logboek'
    }

    It 'leest de configuratie maar een keer per sessie' {
        $config = New-ConfigFile -LogPath 'C:\CertPilot\logboek'
        Mock Import-CPConfiguration { [PSCustomObject]@{ LogPath = 'C:\CertPilot\logboek' } }
        $null = Get-CPLogDirectory -ConfigurationPath $config -DefaultDirectory $defaultDirectory
        $null = Get-CPLogDirectory -ConfigurationPath $config -DefaultDirectory $defaultDirectory
        Should -Invoke Import-CPConfiguration -Times 1 -Exactly
    }

    It 'valt terug op de standaardmap bij een kapotte configuratie, met een waarschuwing' {
        $config = Join-Path $TestDrive 'kapot.psd1'
        Set-Content -Path $config -Value '@{ Servers = '
        $result = Get-CPLogDirectory -ConfigurationPath $config -DefaultDirectory $defaultDirectory -WarningVariable warnings -WarningAction SilentlyContinue
        $result | Should -Be $defaultDirectory
        "$warnings" | Should -BeLike 'LogPath kon niet gelezen worden uit*'
    }

    It 'waarschuwt maar een keer bij een kapotte configuratie' {
        $config = Join-Path $TestDrive 'kapot2.psd1'
        Set-Content -Path $config -Value '@{ Servers = '
        $null = Get-CPLogDirectory -ConfigurationPath $config -DefaultDirectory $defaultDirectory -WarningVariable first -WarningAction SilentlyContinue
        $null = Get-CPLogDirectory -ConfigurationPath $config -DefaultDirectory $defaultDirectory -WarningVariable second -WarningAction SilentlyContinue
        $first | Should -HaveCount 1
        $second | Should -HaveCount 0
    }

    It 'schrijft een logregel in de map uit de configuratie' {
        $logDirectory = Join-Path $TestDrive 'eigen-logs'
        $config = New-ConfigFile -LogPath $logDirectory
        $null = Get-CPLogDirectory -ConfigurationPath $config -DefaultDirectory $defaultDirectory
        Write-CPLog -Message 'Hallo'
        Join-Path $logDirectory ('certpilot-{0}.log' -f (Get-Date -Format 'yyyy-MM-dd')) | Should -Exist
    }
}
