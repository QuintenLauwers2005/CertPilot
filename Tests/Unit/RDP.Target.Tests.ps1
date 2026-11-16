BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\ConvertTo-CPBinding.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Targets\RDP.ps1"

    $script:oldThumbprint = 'A' * 40
    $script:session = [PSCustomObject]@{ ComputerName = 'WEB1' }

    # Een certificaat met een echte private sleutel, via PFX zodat de sleutel een naam heeft.
    $key = [System.Security.Cryptography.RSA]::Create(2048)
    $request = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
        'CN=WEB1.certpilot.local', $key, [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $temporary = $request.CreateSelfSigned((Get-Date).AddDays(-1), (Get-Date).AddDays(30))
    $script:certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($temporary.Export('Pfx'))
    $script:newThumbprint = $script:certificate.Thumbprint
}

AfterAll {
    $script:certificate.Dispose()
}

Describe 'Target RDP' {
    BeforeEach {
        # Voert het echte scriptblok lokaal uit, met nagebootste instellingen van RDP.
        Mock Invoke-Command -RemoveParameterType Session { & $ScriptBlock @ArgumentList }
        $script:rdpHash = $script:oldThumbprint
        Mock Get-CimInstance { [PSCustomObject]@{ SSLCertificateSHA1Hash = $script:rdpHash.ToLowerInvariant() } } -ParameterFilter { $ClassName -eq 'Win32_TSGeneralSetting' }
        Mock Get-ItemProperty { [PSCustomObject]@{ PortNumber = 3389 } } -ParameterFilter { $LiteralPath -like '*WinStations\RDP-Tcp' }
        Mock Set-CimInstance -RemoveParameterType InputObject { }
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like 'Cert:\LocalMachine\My\*' }
        # In welke map het sleutelbestand staat: Keys (CNG) of MachineKeys (CSP).
        $script:keyFolder = 'Keys'
        Mock Test-Path { $LiteralPath -like ('*\Microsoft\Crypto\{0}\*' -f $script:keyFolder) } -ParameterFilter { $LiteralPath -like '*\Microsoft\Crypto\*' }
        Mock Get-Item { $script:certificate } -ParameterFilter { $LiteralPath -like 'Cert:\LocalMachine\My\*' }
        Mock Get-Acl { [System.Security.AccessControl.FileSecurity]::new() }
        Mock Set-Acl { }
    }

    Context 'Get-CPRdpBinding' {
        It 'geeft het certificaat van RDP als CertPilot.Binding' {
            $binding = Get-CPRdpBinding -Session $session
            $binding.PSObject.TypeNames[0] | Should -Be 'CertPilot.Binding'
            $binding.ComputerName | Should -Be 'WEB1'
            $binding.SiteName | Should -Be 'RDP'
            $binding.Protocol | Should -Be 'rdp'
            $binding.BindingInformation | Should -Be '*:3389:'
            $binding.Port | Should -Be 3389
            $binding.Thumbprint | Should -Be $script:oldThumbprint
        }

        It 'filtert op -Thumbprint, ongeacht hoofdletters' {
            @(Get-CPRdpBinding -Session $session -Thumbprint ('a' * 40)) | Should -HaveCount 1
            @(Get-CPRdpBinding -Session $session -Thumbprint ('C' * 40)) | Should -HaveCount 0
        }

        It 'neemt de poort uit het register' {
            Mock Get-ItemProperty { [PSCustomObject]@{ PortNumber = 3390 } } -ParameterFilter { $LiteralPath -like '*WinStations\RDP-Tcp' }
            (Get-CPRdpBinding -Session $session).BindingInformation | Should -Be '*:3390:'
        }

        It 'geeft niets als RDP geen certificaat heeft' {
            $script:rdpHash = ''
            @(Get-CPRdpBinding -Session $session) | Should -HaveCount 0
        }
    }

    Context 'Set-CPRdpBinding' {
        It 'geeft NETWORK SERVICE leesrecht op de sleutel, en zet dan het certificaat' {
            $script:order = New-Object System.Collections.Generic.List[string]
            Mock Set-Acl { $script:order.Add('acl') }
            Mock Set-CimInstance -RemoveParameterType InputObject { $script:order.Add('cim') }

            $binding = Set-CPRdpBinding -Session $session -OldThumbprint $script:oldThumbprint -NewThumbprint $script:newThumbprint -Confirm:$false

            $script:order | Should -Be @('acl', 'cim')
            Should -Invoke Set-Acl -Times 1 -Exactly -ParameterFilter {
                $LiteralPath -like '*\Microsoft\Crypto\Keys\*' -and
                @($AclObject.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier]) |
                        Where-Object { $_.IdentityReference.Value -eq 'S-1-5-20' -and $_.FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::Read }).Count -eq 1
            }
            Should -Invoke Set-CimInstance -Times 1 -Exactly -ParameterFilter { $Property.SSLCertificateSHA1Hash -eq $script:newThumbprint }
            $binding.SiteName | Should -Be 'RDP'
            $binding.Thumbprint | Should -Be $script:newThumbprint
        }

        It 'vindt een CSP-sleutel in Crypto\RSA\MachineKeys, ook al geeft .NET een CNG-object' {
            # Zo importeert Install-CPCertificate een PFX; het labo vond dit.
            $script:keyFolder = 'RSA\MachineKeys'
            $null = Set-CPRdpBinding -Session $session -OldThumbprint $script:oldThumbprint -NewThumbprint $script:newThumbprint -Confirm:$false
            Should -Invoke Set-Acl -Times 1 -Exactly -ParameterFilter { $LiteralPath -like '*\Microsoft\Crypto\RSA\MachineKeys\*' }
            Should -Invoke Set-CimInstance -Times 1 -Exactly
        }

        It 'stopt als het sleutelbestand in geen van beide mappen staat' {
            $script:keyFolder = 'nergens'
            { Set-CPRdpBinding -Session $session -OldThumbprint $script:oldThumbprint -NewThumbprint $script:newThumbprint -Confirm:$false } |
                Should -Throw -ExpectedMessage '*werd niet gevonden in Crypto\Keys of Crypto\RSA\MachineKeys.'
            Should -Invoke Set-Acl -Times 0
            Should -Invoke Set-CimInstance -Times 0
        }

        It 'verandert niets als RDP een ander certificaat gebruikt dan het oude' {
            $script:rdpHash = 'C' * 40
            @(Set-CPRdpBinding -Session $session -OldThumbprint $script:oldThumbprint -NewThumbprint $script:newThumbprint -Confirm:$false) | Should -HaveCount 0
            Should -Invoke Set-CimInstance -Times 0
            Should -Invoke Set-Acl -Times 0
        }

        It 'stopt als het nieuwe certificaat niet in LocalMachine\My staat' {
            Mock Test-Path { $false } -ParameterFilter { $LiteralPath -like 'Cert:\LocalMachine\My\*' }
            { Set-CPRdpBinding -Session $session -OldThumbprint $script:oldThumbprint -NewThumbprint $script:newThumbprint -Confirm:$false } |
                Should -Throw -ExpectedMessage "Certificaat $($script:newThumbprint) staat niet in LocalMachine\My."
            Should -Invoke Set-CimInstance -Times 0
        }

        It 'stopt als het certificaat geen private sleutel heeft' {
            $public = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($script:certificate.RawData)
            Mock Get-Item { $public } -ParameterFilter { $LiteralPath -like 'Cert:\LocalMachine\My\*' }
            { Set-CPRdpBinding -Session $session -OldThumbprint $script:oldThumbprint -NewThumbprint $script:newThumbprint -Confirm:$false } |
                Should -Throw -ExpectedMessage '*heeft geen private sleutel.'
            Should -Invoke Set-CimInstance -Times 0
        }

        It 'doet niets met -WhatIf' {
            @(Set-CPRdpBinding -Session $session -OldThumbprint $script:oldThumbprint -NewThumbprint $script:newThumbprint -WhatIf) | Should -HaveCount 0
            Should -Invoke Invoke-Command -Times 0
        }
    }
}
