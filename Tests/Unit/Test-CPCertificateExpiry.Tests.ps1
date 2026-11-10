BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force

    function New-InventoryItem {
        param([int]$DaysRemaining, [string]$Subject = 'CN=test')
        [PSCustomObject]@{
            PSTypeName    = 'CertPilot.CertificateInventoryItem'
            ComputerName  = 'WEB1'
            Thumbprint    = 'AAA'
            Subject       = $Subject
            DaysRemaining = $DaysRemaining
            Sites         = [string[]]@('site')
        }
    }

    function New-ConfigFile {
        param([int]$CriticalDays, [int]$WarningDays)
        $path = 'TestDrive:\CertPilot.psd1'
        Set-Content -Path $path -Value @(
            '@{'
            "    Servers = @('WEB1')"
            "    CriticalDays = $CriticalDays"
            "    WarningDays = $WarningDays"
            "    LogPath = 'C:\CertPilot\logs'"
            "    ReportPath = 'C:\CertPilot\reports'"
            '}'
        )
        $path
    }
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'Test-CPCertificateExpiry' {
    BeforeEach {
        # Een eigen Config\CertPilot.psd1 op deze pc mag de tests niet beinvloeden.
        # Pester 6 voert een aanroep die niet aan een filter voldoet niet meer zelf uit; deze mock geeft ze door.
        Mock Test-Path -ModuleName CertPilot { & (Get-Command -Name Test-Path -CommandType Cmdlet) @PesterBoundParameters }
        Mock Test-Path -ModuleName CertPilot -ParameterFilter { $LiteralPath -like '*Config\CertPilot.psd1' } { $false }
    }

    It 'geeft <Days> dagen de status <Expected> met de standaarddrempels' -TestCases @(
        @{ Days = -2; Expected = 'Vervallen' }
        @{ Days = 3; Expected = 'Kritiek' }
        @{ Days = 7; Expected = 'Waarschuwing' }
        @{ Days = 29; Expected = 'Waarschuwing' }
        @{ Days = 30; Expected = 'OK' }
    ) {
        (New-InventoryItem -DaysRemaining $Days | Test-CPCertificateExpiry).Status | Should -Be $Expected
    }

    It 'geeft de objecten door met al hun eigenschappen en hun type' {
        $result = New-InventoryItem -DaysRemaining 3 -Subject 'CN=kritiek-01' | Test-CPCertificateExpiry
        $result.Subject | Should -Be 'CN=kritiek-01'
        $result.Sites | Should -Be @('site')
        $result.PSObject.TypeNames[0] | Should -Be 'CertPilot.CertificateInventoryItem'
    }

    It 'werkt met Where-Object Status erna, zoals in het voorbeeld' {
        $items = -5, 3, 20, 100 | ForEach-Object { New-InventoryItem -DaysRemaining $_ }
        $urgent = @($items | Test-CPCertificateExpiry | Where-Object Status -in 'Kritiek', 'Vervallen')
        $urgent.DaysRemaining | Should -Be @(-5, 3)
    }

    It 'kan hetzelfde object opnieuw testen' {
        $item = New-InventoryItem -DaysRemaining 3
        $null = $item | Test-CPCertificateExpiry
        ($item | Test-CPCertificateExpiry -CriticalDays 2 -WarningDays 10).Status | Should -Be 'Waarschuwing'
    }

    Context 'invoer van het verkeerde type' {
        It 'weigert een object zonder het juiste PSTypeName' {
            { [PSCustomObject]@{ DaysRemaining = 5 } | Test-CPCertificateExpiry -ErrorAction Stop } |
                Should -Throw -ExpectedMessage 'Invoer van het type System.Management.Automation.PSCustomObject wordt overgeslagen*'
        }

        It 'aanvaardt een inventaris die met Export-Clixml bewaard werd' {
            $path = 'TestDrive:\inventaris.xml'
            New-InventoryItem -DaysRemaining 3 | Export-Clixml -Path $path
            (Import-Clixml -Path $path | Test-CPCertificateExpiry).Status | Should -Be 'Kritiek'
        }

        It 'verwerkt de goede objecten nog wel als er een fout tussen zit' {
            $mixed = (New-InventoryItem -DaysRemaining 3), 'tekst', (New-InventoryItem -DaysRemaining 100)
            $result = @($mixed | Test-CPCertificateExpiry -ErrorAction SilentlyContinue -ErrorVariable bindErrors)
            $result.Status | Should -Be @('Kritiek', 'OK')
            $bindErrors | Should -HaveCount 1
        }
    }

    Context 'drempels' {
        It 'gebruikt de drempels uit de parameters' {
            $items = 10, 20 | ForEach-Object { New-InventoryItem -DaysRemaining $_ }
            ($items | Test-CPCertificateExpiry -CriticalDays 14 -WarningDays 60).Status | Should -Be @('Kritiek', 'Waarschuwing')
        }

        It 'gebruikt de drempels uit het configuratiebestand' {
            $path = New-ConfigFile -CriticalDays 14 -WarningDays 60
            (New-InventoryItem -DaysRemaining 10 | Test-CPCertificateExpiry -ConfigurationPath $path).Status | Should -Be 'Kritiek'
        }

        It 'laat een parameter voorgaan op het configuratiebestand' {
            $path = New-ConfigFile -CriticalDays 14 -WarningDays 60
            (New-InventoryItem -DaysRemaining 10 | Test-CPCertificateExpiry -ConfigurationPath $path -CriticalDays 5).Status |
                Should -Be 'Waarschuwing'
        }

        It 'leest Config\CertPilot.psd1 in de module als dat bestaat' {
            Mock Test-Path -ModuleName CertPilot -ParameterFilter { $LiteralPath -like '*Config\CertPilot.psd1' } { $true }
            Mock Import-CPConfiguration -ModuleName CertPilot { [PSCustomObject]@{ Path = $Path; CriticalDays = 14; WarningDays = 60 } }

            (New-InventoryItem -DaysRemaining 10 | Test-CPCertificateExpiry).Status | Should -Be 'Kritiek'
            Should -Invoke Import-CPConfiguration -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Path -like '*Config\CertPilot.psd1' }
        }

        It 'geeft meteen een fout bij omgekeerde drempels, ook zonder invoer' {
            { @() | Test-CPCertificateExpiry -CriticalDays 30 -WarningDays 7 } |
                Should -Throw -ExpectedMessage '*CriticalDays (30) moet kleiner zijn dan WarningDays (7)*'
        }

        It 'geeft een fout als een enkele parameter botst met de standaard' {
            { New-InventoryItem -DaysRemaining 3 | Test-CPCertificateExpiry -CriticalDays 40 } |
                Should -Throw -ExpectedMessage '*CriticalDays (40) moet kleiner zijn dan WarningDays (30)*'
        }

        It 'geeft een duidelijke fout bij een onbestaand configuratiebestand' {
            { New-InventoryItem -DaysRemaining 3 | Test-CPCertificateExpiry -ConfigurationPath 'TestDrive:\bestaatniet.psd1' } |
                Should -Throw -ExpectedMessage 'Configuratiebestand niet gevonden*'
        }
    }
}
