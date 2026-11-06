BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Write-CPLog.ps1"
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

    It 'gebruikt zonder -Path een logbestand per dag in de map logs' {
        Mock Test-Path { $true }
        Mock Add-Content { }
        Write-CPLog -Message 'Hallo'
        $expected = '*\logs\certpilot-{0}.log' -f (Get-Date -Format 'yyyy-MM-dd')
        Should -Invoke Add-Content -Times 1 -Exactly -ParameterFilter { $LiteralPath -like $expected }
    }
}
