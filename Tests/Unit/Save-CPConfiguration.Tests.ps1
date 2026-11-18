BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force

    $script:sample = @'
# Mijn configuratie. Servers = @('niet-dit') in commentaar telt niet mee.
@{
    # De servers.
    Servers      = @('web1')

    CriticalDays = 7   # dagen
    WarningDays  = 16

    LogPath      = '..\logs'
    ReportPath   = '..\reports'

    Acme         = @{
        DirectoryUrl = 'https://ca.example/acme/directory'
        Challenge    = 'Http01'
    }
}
'@ -replace "`r?`n", "`r`n"
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-CPConfigurationLiteral' {
    It 'schrijft <Name>' -ForEach @(
        @{ Name = 'een getal'; Value = 30; Expected = '30' }
        @{ Name = 'een tekst'; Value = '..\logs'; Expected = "'..\logs'" }
        @{ Name = 'een apostrof'; Value = "D:\Pete's"; Expected = "'D:\Pete''s'" }
        @{ Name = 'een lijst'; Value = [string[]]@('web1', '10.0.0.5'); Expected = "@('web1', '10.0.0.5')" }
        @{ Name = 'een lege lijst'; Value = [string[]]@(); Expected = '@()' }
    ) {
        InModuleScope CertPilot -Parameters @{ Value = $Value } { param($Value) ConvertTo-CPConfigurationLiteral -InputObject $Value } |
            Should -Be $Expected
    }
}

Describe 'Set-CPConfigurationText' {
    It 'vervangt alleen de waarden, en laat commentaar en andere blokken staan' {
        $text = InModuleScope CertPilot -Parameters @{ Text = $script:sample } {
            param($Text)
            Set-CPConfigurationText -Text $Text -Value @{ Servers = [string[]]@('web1', 'localhost'); WarningDays = 30 }
        }
        $text | Should -BeLike "*Servers      = @('web1', 'localhost')`r`n*"
        $text | Should -BeLike "*WarningDays  = 30`r`n*"
        $text | Should -BeLike '*CriticalDays = 7   # dagen*'
        $text | Should -BeLike "*Servers = @('niet-dit') in commentaar*"
        $text | Should -BeLike "*Challenge    = 'Http01'*"
        $text.Replace("@('web1', 'localhost')", "@('web1')").Replace('= 30', '= 16') | Should -BeExactly $script:sample
    }

    It 'zet een ontbrekende sleutel onderaan in het buitenste blok' {
        $text = InModuleScope CertPilot {
            Set-CPConfigurationText -Text "@{`r`n    Servers = @('a')`r`n}`r`n" -Value @{ ReportPath = 'D:\rapporten' }
        }
        $text | Should -BeExactly "@{`r`n    Servers = @('a')`r`n    ReportPath = 'D:\rapporten'`r`n}`r`n"
    }

    It 'raakt een sleutel met dezelfde naam in een binnenste blok niet aan' {
        $text = InModuleScope CertPilot {
            Set-CPConfigurationText -Text "@{`n    Extra = @{ LogPath = 'binnen' }`n    LogPath = 'buiten'`n}" -Value @{ LogPath = 'nieuw' }
        }
        $text | Should -BeExactly "@{`n    Extra = @{ LogPath = 'binnen' }`n    LogPath = 'nieuw'`n}"
    }

    It 'meldt een bestand dat niet te lezen is' {
        { InModuleScope CertPilot { Set-CPConfigurationText -Text '@{ Servers = @(' -Value @{ CriticalDays = 7 } } } |
            Should -Throw -ExpectedMessage 'Het configuratiebestand kan niet gelezen worden:*'
    }
}

Describe 'Save-CPConfiguration' {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
        $script:folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:file = Join-Path $script:folder 'Config\CertPilot.psd1'
        $null = New-Item -Path (Split-Path $script:file) -ItemType Directory -Force
        [System.IO.File]::WriteAllText($script:file, $script:sample, [System.Text.UTF8Encoding]::new($true))
    }

    It 'schrijft de nieuwe waarden, behoudt de rest, en geeft de nieuwe configuratie' {
        $configuration = InModuleScope CertPilot -Parameters @{ File = $script:file } {
            param($File)
            Save-CPConfiguration -Path $File -Value @{ Servers = [string[]]@('web1', 'localhost'); CriticalDays = 5; WarningDays = 30 } -Confirm:$false
        }
        $configuration.Servers | Should -Be @('web1', 'localhost')
        $configuration.CriticalDays | Should -Be 5
        $configuration.WarningDays | Should -Be 30
        $configuration.Acme.Challenge | Should -Be 'Http01'
        $configuration.LogPath | Should -Be ([System.IO.Path]::GetFullPath((Join-Path $script:folder 'logs')))
        Get-Content -LiteralPath $script:file -Raw | Should -BeLike '*# De servers.*'
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -like 'Configuratie opgeslagen in *: CriticalDays, Servers, WarningDays' }
    }

    It 'behoudt de BOM van het bestand' {
        InModuleScope CertPilot -Parameters @{ File = $script:file } {
            param($File)
            $null = Save-CPConfiguration -Path $File -Value @{ CriticalDays = 5 } -Confirm:$false
        }
        $bytes = [System.IO.File]::ReadAllBytes($script:file)
        $bytes[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
    }

    It 'laat het bestand ongemoeid bij een fout, en noemt het echte bestand' {
        $before = Get-Content -LiteralPath $script:file -Raw
        { InModuleScope CertPilot -Parameters @{ File = $script:file } {
                param($File)
                Save-CPConfiguration -Path $File -Value @{ CriticalDays = 20; WarningDays = 10 } -Confirm:$false
            } } | Should -Throw -ExpectedMessage "*$($script:file)*CriticalDays (20) moet kleiner zijn dan WarningDays (10).*"
        Get-Content -LiteralPath $script:file -Raw | Should -BeExactly $before
        @(Get-ChildItem -LiteralPath (Split-Path $script:file) -Force).Name | Should -Be @('CertPilot.psd1')
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 0 -Exactly
    }

    It 'maakt een nieuw bestand met uitleg als het nog niet bestaat' {
        $new = Join-Path $script:folder 'Nieuw\CertPilot.psd1'
        $configuration = InModuleScope CertPilot -Parameters @{ File = $new } {
            param($File)
            Save-CPConfiguration -Path $File -Value @{ Servers = [string[]]@('localhost') } -Confirm:$false
        }
        $configuration.Servers | Should -Be @('localhost')
        $configuration.CriticalDays | Should -Be 7
        $configuration.WarningDays | Should -Be 16
        $configuration.ReportPath | Should -Be ([System.IO.Path]::GetFullPath((Join-Path $script:folder 'reports')))
        Get-Content -LiteralPath $new -Raw | Should -BeLike '*CertPilot.example.psd1*'
    }

    It 'schrijft niets met -WhatIf' {
        $before = Get-Content -LiteralPath $script:file -Raw
        InModuleScope CertPilot -Parameters @{ File = $script:file } {
            param($File)
            Save-CPConfiguration -Path $File -Value @{ CriticalDays = 5 } -WhatIf
        } | Should -BeNullOrEmpty
        Get-Content -LiteralPath $script:file -Raw | Should -BeExactly $before
    }

    It 'weigert een sleutel die het niet beheert' {
        { InModuleScope CertPilot -Parameters @{ File = $script:file } {
                param($File)
                Save-CPConfiguration -Path $File -Value @{ Acme = 'x' } -Confirm:$false
            } } | Should -Throw -ExpectedMessage 'Save-CPConfiguration kan Acme niet schrijven*'
    }
}
