BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\ConvertTo-CPBinding.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Targets\IIS.ps1"

    # Lege versie van een cmdlet uit de module IISAdministration, die op WEB1 bestaat
    # maar niet op deze pc of de CI-server.
    function Get-IISServerManager { }

    $script:oldThumbprint = 'A' * 40
    $script:newThumbprint = 'B' * 40
    $script:session = [PSCustomObject]@{ ComputerName = 'WEB1' }

    function ConvertTo-HashBytes([string]$Hex) {
        [byte[]]($Hex -split '(..)' | Where-Object { $_ } | ForEach-Object { [Convert]::ToByte($_, 16) })
    }

    function ConvertTo-Hex([byte[]]$Bytes) {
        [System.BitConverter]::ToString($Bytes) -replace '-', ''
    }

    function New-FakeBinding {
        param([string]$Protocol = 'https', [string]$Information, [string]$Thumbprint)
        [PSCustomObject]@{
            Protocol             = $Protocol
            BindingInformation   = $Information
            CertificateHash      = $(if ($Thumbprint) { ConvertTo-HashBytes $Thumbprint } else { $null })
            CertificateStoreName = 'My'
        }
    }
}

Describe 'Target IIS' {
    BeforeEach {
        $script:commits = 0
        # Voert het echte scriptblok lokaal uit, met een nagebootste ServerManager van IIS.
        Mock Invoke-Command -RemoveParameterType Session { & $ScriptBlock @ArgumentList }
        Mock Import-Module -ParameterFilter { $Name -eq 'IISAdministration' } { }
        Mock Import-Module { & (Get-Command -Name Import-Module -CommandType Cmdlet) @PesterBoundParameters }

        $script:sites = @(
            [PSCustomObject]@{ Name = 'ok-01'; Bindings = @(
                    (New-FakeBinding -Information '*:443:ok-01.certpilot.local' -Thumbprint $script:oldThumbprint)
                    (New-FakeBinding -Protocol 'http' -Information '*:80:')
                )
            }
            [PSCustomObject]@{ Name = 'ipv6'; Bindings = @((New-FakeBinding -Information '[::1]:8443:' -Thumbprint $script:oldThumbprint)) }
            [PSCustomObject]@{ Name = 'ander'; Bindings = @((New-FakeBinding -Information '*:443:ander.certpilot.local' -Thumbprint ('C' * 40))) }
        )
        Mock Get-IISServerManager {
            $manager = [PSCustomObject]@{ Sites = $script:sites }
            $manager | Add-Member -MemberType ScriptMethod -Name CommitChanges -Value { $script:commits++ }
            $manager
        }
    }

    Context 'Get-CPIisBinding' {
        It 'geeft alle bindings met een certificaat, als CertPilot.Binding' {
            $bindings = @(Get-CPIisBinding -Session $session)
            $bindings | Should -HaveCount 3
            $bindings[0].PSObject.TypeNames[0] | Should -Be 'CertPilot.Binding'
            $bindings[0].ComputerName | Should -Be 'WEB1'
            $bindings.SiteName | Should -Be @('ok-01', 'ipv6', 'ander')
        }

        It 'geeft met -Thumbprint alleen de bindings van dat certificaat, ook in kleine letters' {
            $bindings = @(Get-CPIisBinding -Session $session -Thumbprint $script:oldThumbprint.ToLowerInvariant())
            $bindings.SiteName | Should -Be @('ok-01', 'ipv6')
            $bindings.Thumbprint | Should -Be @($script:oldThumbprint, $script:oldThumbprint)
        }

        It 'leest adres, poort en hostnaam uit de binding, ook bij IPv6' {
            $bindings = @(Get-CPIisBinding -Session $session -Thumbprint $script:oldThumbprint)
            $bindings[0].Address | Should -Be '*'
            $bindings[0].Port | Should -Be 443
            $bindings[0].HostName | Should -Be 'ok-01.certpilot.local'
            $bindings[1].Address | Should -Be '[::1]'
            $bindings[1].Port | Should -Be 8443
            $bindings[1].HostName | Should -Be ''
        }

        It 'verandert niets' {
            $null = Get-CPIisBinding -Session $session
            $script:commits | Should -Be 0
        }
    }

    Context 'Set-CPIisBinding' {
        It 'zet alleen de HTTPS-bindings met het oude certificaat om, in een CommitChanges' {
            $changed = @(Set-CPIisBinding -Session $session -OldThumbprint $script:oldThumbprint -NewThumbprint $script:newThumbprint)
            $changed.SiteName | Should -Be @('ok-01', 'ipv6')
            $changed.Thumbprint | Should -Be @($script:newThumbprint, $script:newThumbprint)
            ConvertTo-Hex $script:sites[0].Bindings[0].CertificateHash | Should -Be $script:newThumbprint
            ConvertTo-Hex $script:sites[1].Bindings[0].CertificateHash | Should -Be $script:newThumbprint
            ConvertTo-Hex $script:sites[2].Bindings[0].CertificateHash | Should -Be ('C' * 40)
            $script:sites[0].Bindings[1].CertificateHash | Should -BeNullOrEmpty
            $script:commits | Should -Be 1
        }

        It 'kan terugzetten met de thumbprints omgedraaid' {
            $null = Set-CPIisBinding -Session $session -OldThumbprint $script:oldThumbprint -NewThumbprint $script:newThumbprint
            $null = Set-CPIisBinding -Session $session -OldThumbprint $script:newThumbprint -NewThumbprint $script:oldThumbprint
            ConvertTo-Hex $script:sites[0].Bindings[0].CertificateHash | Should -Be $script:oldThumbprint
            $script:commits | Should -Be 2
        }

        It 'bewaart niets als geen binding overeenkomt' {
            $changed = @(Set-CPIisBinding -Session $session -OldThumbprint ('D' * 40) -NewThumbprint $script:newThumbprint)
            $changed | Should -HaveCount 0
            $script:commits | Should -Be 0
        }

        It 'doet niets met -WhatIf' {
            Set-CPIisBinding -Session $session -OldThumbprint $script:oldThumbprint -NewThumbprint $script:newThumbprint -WhatIf
            Should -Invoke Invoke-Command -Times 0
        }

        It 'weigert een ongeldige thumbprint' {
            { Set-CPIisBinding -Session $session -OldThumbprint 'geen' -NewThumbprint $script:newThumbprint } | Should -Throw
        }
    }
}
