BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'Get-CPLocalReadiness' {
    It 'kijkt poort 5985 van deze pc na, en of IIS er staat' -ForEach @(
        @{ PortOpen = $true; ServiceExists = $true }
        @{ PortOpen = $false; ServiceExists = $false }
    ) {
        Mock Test-CPTcpPort -ModuleName CertPilot { $PortOpen }
        Mock Get-Service -ModuleName CertPilot { if ($ServiceExists) { [PSCustomObject]@{ Name = 'W3SVC' } } }
        $result = InModuleScope CertPilot { Get-CPLocalReadiness }
        $result.PSObject.TypeNames[0] | Should -Be 'CertPilot.LocalReadiness'
        $result.Remoting | Should -Be $PortOpen
        $result.IIS | Should -Be $ServiceExists
        $result.IsAdmin | Should -BeOfType [bool]
        Should -Invoke Test-CPTcpPort -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'localhost' -and $Port -eq 5985 }
        Should -Invoke Get-Service -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Name -eq 'W3SVC' }
    }
}

Describe 'Enable-CPLocalRemoting' {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
    }

    It 'start Windows PowerShell als administrator met Enable-PSRemoting, en meldt succes' {
        Mock Start-Process -ModuleName CertPilot { [PSCustomObject]@{ ExitCode = 0 } }
        $result = InModuleScope CertPilot { Enable-CPLocalRemoting -Confirm:$false }
        $result.Success | Should -BeTrue
        $result.Message | Should -Be 'Remoting staat aan op deze pc.'
        Should -Invoke Start-Process -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
            $encoded = $ArgumentList[[array]::IndexOf($ArgumentList, '-EncodedCommand') + 1]
            $command = [System.Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encoded))
            $FilePath -eq 'powershell.exe' -and $Verb -eq 'RunAs' -and $Wait -and $PassThru -and
            $command -like '*Enable-PSRemoting -SkipNetworkProfileCheck -Force*'
        }
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Level -eq 'Info' }
    }

    It 'meldt een fout van Enable-PSRemoting met de code' {
        Mock Start-Process -ModuleName CertPilot { [PSCustomObject]@{ ExitCode = 1 } }
        $result = InModuleScope CertPilot { Enable-CPLocalRemoting -Confirm:$false }
        $result.Success | Should -BeFalse
        $result.Message | Should -BeLike 'Enable-PSRemoting gaf een fout (code 1)*'
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' }
    }

    It 'verandert niets als de gebruiker de vraag van Windows weigert' {
        Mock Start-Process -ModuleName CertPilot {
            throw [System.InvalidOperationException]::new('This command cannot be run.', [System.ComponentModel.Win32Exception]::new(1223))
        }
        $result = InModuleScope CertPilot { Enable-CPLocalRemoting -Confirm:$false }
        $result.Success | Should -BeFalse
        $result.Message | Should -Be 'Geannuleerd: Windows kreeg geen toestemming. Er is niets veranderd.'
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 0 -Exactly
    }

    It 'geeft een andere fout van Start-Process door als uitleg' {
        Mock Start-Process -ModuleName CertPilot { throw 'powershell.exe niet gevonden' }
        $result = InModuleScope CertPilot { Enable-CPLocalRemoting -Confirm:$false }
        $result.Success | Should -BeFalse
        $result.Message | Should -Be 'Remoting aanzetten lukte niet: powershell.exe niet gevonden'
    }

    It 'doet niets met WhatIf' {
        Mock Start-Process -ModuleName CertPilot { }
        $result = InModuleScope CertPilot { Enable-CPLocalRemoting -WhatIf }
        $result.Success | Should -BeFalse
        Should -Invoke Start-Process -ModuleName CertPilot -Times 0 -Exactly
    }
}

Describe 'Test-CPUserCancelled' {
    It 'herkent <Name>' -ForEach @(
        @{ Name = 'ERROR_CANCELLED als oorzaak'; Exception = [System.InvalidOperationException]::new('x', [System.ComponentModel.Win32Exception]::new(1223)); Expected = $true }
        @{ Name = 'ERROR_CANCELLED zelf'; Exception = [System.ComponentModel.Win32Exception]::new(1223); Expected = $true }
        @{ Name = 'de Engelse tekst'; Exception = [System.InvalidOperationException]::new('The operation was canceled by the user.'); Expected = $true }
        @{ Name = 'een andere Win32-fout niet'; Exception = [System.ComponentModel.Win32Exception]::new(2); Expected = $false }
        @{ Name = 'een gewone fout niet'; Exception = [System.Exception]::new('kapot'); Expected = $false }
    ) {
        InModuleScope CertPilot -Parameters @{ Exception = $Exception } {
            param($Exception)
            Test-CPUserCancelled -Exception $Exception
        } | Should -Be $Expected
    }
}
