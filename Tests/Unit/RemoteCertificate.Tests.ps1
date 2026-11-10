BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\ConvertTo-CPBinding.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Import-CPRemoteCertificate.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Test-CPRemoteTlsCertificate.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Remove-CPRemoteCertificate.ps1"

    $script:session = [PSCustomObject]@{ ComputerName = 'WEB1' }
    $script:thumbprint = 'b' * 40
}

Describe 'ConvertTo-CPBinding' {
    It 'maakt een CertPilot.Binding en laat de eigenschappen van remoting weg' {
        $raw = [PSCustomObject]@{ SiteName = 'ok-01'; Protocol = 'https'; BindingInformation = '*:443:x'; Address = '*'; Port = '443'; HostName = 'x'; Thumbprint = 'A'; PSComputerName = 'WEB1'; RunspaceId = [guid]::NewGuid() }
        $binding = $raw | ConvertTo-CPBinding -ComputerName 'WEB1'
        $binding.PSObject.TypeNames[0] | Should -Be 'CertPilot.Binding'
        $binding.Port | Should -BeOfType [int]
        $binding.PSObject.Properties.Name | Should -Not -Contain 'RunspaceId'
    }
}

Describe 'Import-CPRemoteCertificate' {
    BeforeEach {
        Mock Invoke-Command -RemoveParameterType Session { 1 }
        $script:pfx = Join-Path $TestDrive 'fullchain.pfx'
        Set-Content -Path $script:pfx -Value 'nep'
    }

    It 'stuurt de PFX-bytes, het wachtwoord en de thumbprint in hoofdletters' {
        $password = ConvertTo-SecureString 'geheim' -AsPlainText -Force
        Import-CPRemoteCertificate -Session $session -PfxPath $script:pfx -PfxPassword $password -Thumbprint $script:thumbprint | Should -Be 1
        Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter {
            $ScriptBlock.ToString() -match 'CertPilot:import' -and
            ($ArgumentList[0] -is [byte[]]) -and [System.Text.Encoding]::ASCII.GetString($ArgumentList[0]).StartsWith('nep') -and
            $ArgumentList[1] -is [securestring] -and $ArgumentList[2] -ceq ('B' * 40)
        }
    }

    It 'stopt voor er iets naar de server gaat als het PFX-bestand ontbreekt' {
        $password = ConvertTo-SecureString 'geheim' -AsPlainText -Force
        { Import-CPRemoteCertificate -Session $session -PfxPath (Join-Path $TestDrive 'weg.pfx') -PfxPassword $password -Thumbprint $script:thumbprint } |
            Should -Throw -ExpectedMessage 'PFX-bestand niet gevonden*'
        Should -Invoke Invoke-Command -Times 0
    }
}

Describe 'Test-CPRemoteTlsCertificate' {
    It 'doet niets zonder bindings' {
        Mock Invoke-Command -RemoveParameterType Session { }
        Test-CPRemoteTlsCertificate -Session $session -Binding @() -Thumbprint $script:thumbprint | Should -BeNullOrEmpty
        Should -Invoke Invoke-Command -Times 0
    }

    It 'meldt een binding waarop geen TLS-verbinding lukt, met het echte scriptblok' {
        # Een vrije poort zoeken: daar luistert zeker niets.
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $listener.Start(); $freePort = $listener.LocalEndpoint.Port; $listener.Stop()
        Mock Invoke-Command -RemoveParameterType Session { & $ScriptBlock @ArgumentList }

        $binding = [PSCustomObject]@{ BindingInformation = "*:$($freePort):"; Address = '*'; Port = $freePort; HostName = '' }
        $mismatch = @(Test-CPRemoteTlsCertificate -Session $session -Binding $binding -Thumbprint $script:thumbprint)
        $mismatch | Should -HaveCount 1
        $mismatch[0].BindingInformation | Should -Be "*:$($freePort):"
        $mismatch[0].Seen | Should -BeNullOrEmpty
        $mismatch[0].Problem | Should -Not -BeNullOrEmpty
    }

    It 'geeft niets terug als elke binding het verwachte certificaat toont' {
        Mock Invoke-Command -RemoveParameterType Session { }
        $binding = [PSCustomObject]@{ BindingInformation = '*:443:x'; Address = '*'; Port = 443; HostName = 'x' }
        Test-CPRemoteTlsCertificate -Session $session -Binding $binding -Thumbprint $script:thumbprint | Should -BeNullOrEmpty
        Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter { $ArgumentList[1] -ceq ('B' * 40) -and $ArgumentList[0][0].HostName -eq 'x' }
    }
}

Describe 'Remove-CPRemoteCertificate' {
    BeforeEach {
        Mock Invoke-Command -RemoveParameterType Session { & $ScriptBlock @ArgumentList }
        Mock Test-Path { & (Get-Command -Name Test-Path -CommandType Cmdlet) @PesterBoundParameters }
        Mock Remove-Item { & (Get-Command -Name Remove-Item -CommandType Cmdlet) @PesterBoundParameters }
        Mock Remove-Item -ParameterFilter { $LiteralPath -like 'Cert:*' } { }
    }

    It 'verwijdert het certificaat uit LocalMachine\My en geeft $true' {
        Mock Test-Path -ParameterFilter { $LiteralPath -like 'Cert:*' } { $true }
        Remove-CPRemoteCertificate -Session $session -Thumbprint $script:thumbprint | Should -BeTrue
        Should -Invoke Remove-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq ('Cert:\LocalMachine\My\' + ('B' * 40)) -and $DeleteKey }
    }

    It 'geeft $false als het certificaat er al niet meer stond' {
        Mock Test-Path -ParameterFilter { $LiteralPath -like 'Cert:*' } { $false }
        Remove-CPRemoteCertificate -Session $session -Thumbprint $script:thumbprint | Should -BeFalse
        Should -Invoke Remove-Item -Times 0 -ParameterFilter { $LiteralPath -like 'Cert:*' }
    }

    It 'doet niets met -WhatIf' {
        Remove-CPRemoteCertificate -Session $session -Thumbprint $script:thumbprint -WhatIf | Should -BeFalse
        Should -Invoke Invoke-Command -Times 0
    }
}
