BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'Get-CPCertificateInventory' {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
        Mock Get-CPRemoteCertificateData -ModuleName CertPilot {
            foreach ($computer in $ComputerName) {
                [PSCustomObject]@{
                    ComputerName = $computer; RecordType = 'Certificate'; Thumbprint = 'AAA'
                    Subject = 'CN=ok-01'; DnsNameList = @('ok-01.certpilot.local'); NotBefore = (Get-Date).AddDays(-300)
                    NotAfter = (Get-Date).AddDays(65); Issuer = 'CN=ok-01'; HasPrivateKey = $true
                }
                [PSCustomObject]@{
                    ComputerName = $computer; RecordType = 'Binding'; SiteName = 'ok-01'; Protocol = 'https'
                    BindingInformation = '*:443:ok-01.certpilot.local'; HostName = 'ok-01.certpilot.local'; Port = 443
                    CertificateHash = 'AAA'; CertificateStoreName = 'My'
                }
            }
        }
    }

    It 'wordt geexporteerd, samen met de andere publieke functies en niets meer' {
        @((Get-Module CertPilot).ExportedFunctions.Keys | Sort-Object) |
            Should -Be @('Export-CPReport', 'Get-CPCertificateInventory', 'Install-CPCertificate', 'Invoke-CPCertificateRenewal', 'Test-CPCertificateExpiry')
    }

    It 'heeft comment-based help met voorbeelden' {
        $help = Get-Help Get-CPCertificateInventory
        $help.Synopsis | Should -Not -BeLike 'Get-CPCertificateInventory*'
        @($help.Examples.Example).Count | Should -BeGreaterOrEqual 1
    }

    It 'bevraagt servers uit de pipeline samen, met een aanroep' {
        'WEB1', 'WEB2' | Get-CPCertificateInventory | Out-Null
        Should -Invoke Get-CPRemoteCertificateData -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { @($ComputerName).Count -eq 2 }
    }

    It 'vraagt dubbele servernamen maar een keer op' {
        Get-CPCertificateInventory -ComputerName 'WEB1', 'web1' | Out-Null
        Should -Invoke Get-CPRemoteCertificateData -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { @($ComputerName).Count -eq 1 }
    }

    It 'aanvaardt objecten met een eigenschap Name, zoals van Get-ADComputer' {
        [PSCustomObject]@{ Name = 'WEB1' } | Get-CPCertificateInventory | Out-Null
        Should -Invoke Get-CPRemoteCertificateData -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $ComputerName -contains 'WEB1' }
    }

    It 'geeft Credential alleen door als die is opgegeven' {
        $adminCredential = New-Object System.Management.Automation.PSCredential ('labo\admin', (ConvertTo-SecureString 'x' -AsPlainText -Force))
        Get-CPCertificateInventory -ComputerName 'WEB1' | Out-Null
        Get-CPCertificateInventory -ComputerName 'WEB1' -Credential $adminCredential | Out-Null
        Should -Invoke Get-CPRemoteCertificateData -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { -not $PesterBoundParameters.ContainsKey('Credential') }
        Should -Invoke Get-CPRemoteCertificateData -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $PesterBoundParameters['Credential'].UserName -eq 'labo\admin' }
    }

    It 'geeft gekoppelde inventarisobjecten terug' {
        $items = @(Get-CPCertificateInventory -ComputerName 'WEB1')
        $items | Should -HaveCount 1
        $items[0].PSObject.TypeNames[0] | Should -Be 'CertPilot.CertificateInventoryItem'
        $items[0].Sites | Should -Be @('ok-01')
        $items[0].DaysRemaining | Should -BeIn 64, 65
    }

    It 'logt het begin, het einde en het aantal certificaten' {
        Get-CPCertificateInventory -ComputerName 'WEB1', 'WEB2' | Out-Null
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -like 'Inventaris gestart voor 2 server(s): WEB1, WEB2' }
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -like 'Inventaris klaar: 2 *' }
    }
}
