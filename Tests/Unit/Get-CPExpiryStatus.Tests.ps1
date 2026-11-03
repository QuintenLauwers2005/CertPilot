BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Get-CPExpiryStatus.ps1"
}

Describe 'Get-CPExpiryStatus' {
    It 'geeft Vervallen als het certificaat al vervallen is' {
        Get-CPExpiryStatus -DaysRemaining -1 | Should -Be 'Vervallen'
    }
    It 'geeft Kritiek bij minder dan 7 dagen' {
        Get-CPExpiryStatus -DaysRemaining 5 | Should -Be 'Kritiek'
    }
    It 'geeft Waarschuwing bij minder dan 30 dagen' {
        Get-CPExpiryStatus -DaysRemaining 20 | Should -Be 'Waarschuwing'
    }
    It 'geeft OK bij 30 dagen of meer' {
        Get-CPExpiryStatus -DaysRemaining 90 | Should -Be 'OK'
    }

    Context 'grensgevallen' {
        It 'geeft Kritiek op 0 dagen: het certificaat vervalt vandaag maar is nog niet vervallen' {
            Get-CPExpiryStatus -DaysRemaining 0 | Should -Be 'Kritiek'
        }
        It 'geeft Waarschuwing op precies de kritieke drempel (7 dagen)' {
            Get-CPExpiryStatus -DaysRemaining 7 | Should -Be 'Waarschuwing'
        }
        It 'geeft OK op precies de waarschuwingsdrempel (30 dagen)' {
            Get-CPExpiryStatus -DaysRemaining 30 | Should -Be 'OK'
        }
    }

    Context 'ongeldige combinatie van drempels' {
        It 'gooit een fout als CriticalDays groter is dan WarningDays' {
            { Get-CPExpiryStatus -DaysRemaining 35 -CriticalDays 40 -WarningDays 30 } |
                Should -Throw -ExceptionType ([System.ArgumentException])
        }
        It 'gooit een fout als CriticalDays gelijk is aan WarningDays' {
            { Get-CPExpiryStatus -DaysRemaining 35 -CriticalDays 30 -WarningDays 30 } |
                Should -Throw -ExceptionType ([System.ArgumentException])
        }
    }
}