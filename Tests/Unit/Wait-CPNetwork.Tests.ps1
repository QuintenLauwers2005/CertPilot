BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'Wait-CPNetwork' {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
        Mock Start-Sleep -ModuleName CertPilot { }
        $script:checks = 0
    }

    It 'gaat meteen door als er netwerk is, zonder iets te loggen' {
        Mock Test-CPNetworkAvailable -ModuleName CertPilot { $true }
        InModuleScope CertPilot { Wait-CPNetwork } | Should -BeTrue
        Should -Invoke Start-Sleep -ModuleName CertPilot -Times 0 -Exactly
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 0 -Exactly
    }

    It 'wacht tot het netwerk er is, en logt dat een keer' {
        Mock Test-CPNetworkAvailable -ModuleName CertPilot { $script:checks++; $script:checks -ge 3 }
        InModuleScope CertPilot { Wait-CPNetwork -TimeoutSeconds 60 -IntervalSeconds 5 } | Should -BeTrue
        Should -Invoke Start-Sleep -ModuleName CertPilot -Times 2 -Exactly -ParameterFilter { $Seconds -eq 5 }
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' -and $Message -eq 'Nog geen netwerk; CertPilot wacht maximaal 60 seconden.' }
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Netwerk beschikbaar.' }
    }

    It 'geeft $false als er na de wachttijd nog geen netwerk is' {
        Mock Test-CPNetworkAvailable -ModuleName CertPilot { $false }
        InModuleScope CertPilot { Wait-CPNetwork -TimeoutSeconds 0 } | Should -BeFalse
        Should -Invoke Start-Sleep -ModuleName CertPilot -Times 0 -Exactly
    }

    It 'kijkt het echte netwerk na' {
        InModuleScope CertPilot { Test-CPNetworkAvailable } | Should -BeOfType [bool]
    }
}
