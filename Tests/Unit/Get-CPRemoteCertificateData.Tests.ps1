BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Write-CPLog.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Get-CPRemoteCertificateData.ps1"

    function New-RemoteRecord {
        param([string]$Computer, [string]$RecordType, [hashtable]$Properties = @{})
        $record = [PSCustomObject]@{ RecordType = $RecordType }
        foreach ($name in $Properties.Keys) {
            $record | Add-Member -NotePropertyName $name -NotePropertyValue $Properties[$name]
        }
        $record | Add-Member -NotePropertyName PSComputerName -NotePropertyValue $Computer
        $record | Add-Member -NotePropertyName RunspaceId -NotePropertyValue ([guid]::NewGuid())
        $record
    }
}

Describe 'Get-CPRemoteCertificateData' {
    BeforeEach {
        Mock Write-CPLog { }
    }

    It 'roept Invoke-Command een keer aan met alle servers tegelijk' {
        Mock Invoke-Command { foreach ($c in $ComputerName) { New-RemoteRecord -Computer $c -RecordType 'Status' -Properties @{ IISInstalled = $true } } }
        Get-CPRemoteCertificateData -ComputerName 'WEB1', 'WEB2', 'web1' | Out-Null
        Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter { @($ComputerName).Count -eq 2 }
    }

    It 'geeft Credential alleen door als die is opgegeven' {
        Mock Invoke-Command { New-RemoteRecord -Computer 'WEB1' -RecordType 'Status' -Properties @{ IISInstalled = $true } }
        $adminCredential = New-Object System.Management.Automation.PSCredential ('labo\admin', (ConvertTo-SecureString 'x' -AsPlainText -Force))

        Get-CPRemoteCertificateData -ComputerName 'WEB1' | Out-Null
        Get-CPRemoteCertificateData -ComputerName 'WEB1' -Credential $adminCredential | Out-Null

        Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter { -not $PesterBoundParameters.ContainsKey('Credential') }
        Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter { $PesterBoundParameters['Credential'].UserName -eq 'labo\admin' }
    }

    It 'zet PSComputerName om naar ComputerName en laat de remoting-eigenschappen weg' {
        Mock Invoke-Command {
            New-RemoteRecord -Computer 'WEB1' -RecordType 'Certificate' -Properties @{ Thumbprint = 'AAA' }
            New-RemoteRecord -Computer 'WEB1' -RecordType 'Status' -Properties @{ IISInstalled = $true }
        }
        $record = Get-CPRemoteCertificateData -ComputerName 'WEB1'
        $record.ComputerName | Should -Be 'WEB1'
        $record.PSObject.Properties.Name | Should -Not -Contain 'PSComputerName'
        $record.PSObject.Properties.Name | Should -Not -Contain 'RunspaceId'
    }

    It 'laat een onbereikbare server de andere niet tegenhouden en logt ze' {
        Mock Invoke-Command {
            New-RemoteRecord -Computer 'WEB1' -RecordType 'Certificate' -Properties @{ Thumbprint = 'AAA' }
            New-RemoteRecord -Computer 'WEB1' -RecordType 'Status' -Properties @{ IISInstalled = $true }
            Write-Error -Message 'Connecting to remote server WEB2 failed' -TargetObject 'WEB2' -Category OpenError
        }
        $records = @(Get-CPRemoteCertificateData -ComputerName 'WEB1', 'WEB2' -WarningAction SilentlyContinue -WarningVariable warnings)

        $records | Should -HaveCount 1
        $records[0].ComputerName | Should -Be 'WEB1'
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' -and $Message -like 'Server WEB2 mislukt: Connecting to remote server WEB2 failed' }
        "$warnings" | Should -BeLike '*WEB2*'
    }

    It 'gooit gedeeltelijke gegevens weg van een server zonder statusrecord' {
        Mock Invoke-Command { New-RemoteRecord -Computer 'WEB1' -RecordType 'Certificate' -Properties @{ Thumbprint = 'AAA' } }
        @(Get-CPRemoteCertificateData -ComputerName 'WEB1' -WarningAction SilentlyContinue) | Should -HaveCount 0
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' -and $Message -like '*WEB1*geen gegevens ontvangen*' }
    }

    It 'logt een IIS-fout als waarschuwing en houdt de certificaten' {
        Mock Invoke-Command {
            New-RemoteRecord -Computer 'WEB1' -RecordType 'Certificate' -Properties @{ Thumbprint = 'AAA' }
            New-RemoteRecord -Computer 'WEB1' -RecordType 'Status' -Properties @{ IISInstalled = $true; IISError = 'Toegang geweigerd' }
        }
        @(Get-CPRemoteCertificateData -ComputerName 'WEB1' -WarningAction SilentlyContinue) | Should -HaveCount 1
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' -and $Message -like '*WEB1*Toegang geweigerd*' }
    }

    It 'logt dat IIS ontbreekt zonder fout' {
        Mock Invoke-Command { New-RemoteRecord -Computer 'DC1' -RecordType 'Status' -Properties @{ IISInstalled = $false } }
        @(Get-CPRemoteCertificateData -ComputerName 'DC1' -WarningVariable warnings) | Should -HaveCount 0
        $warnings | Should -HaveCount 0
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Info' -and $Message -like '*niet geinstalleerd op DC1*' }
    }

    It 'logt een RDP-fout als waarschuwing en houdt de certificaten' {
        Mock Invoke-Command {
            New-RemoteRecord -Computer 'WEB1' -RecordType 'Certificate' -Properties @{ Thumbprint = 'AAA' }
            New-RemoteRecord -Computer 'WEB1' -RecordType 'Status' -Properties @{ IISInstalled = $true; RdpError = 'Invalid namespace' }
        }
        @(Get-CPRemoteCertificateData -ComputerName 'WEB1' -WarningAction SilentlyContinue -WarningVariable warnings) | Should -HaveCount 1
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' -and $Message -eq 'Het RDP-certificaat van WEB1 kon niet gelezen worden: Invalid namespace' }
        "$warnings" | Should -BeLike '*RDP-certificaat van WEB1*'
    }

    Context 'het RDP-certificaat, in het echte scriptblock' {
        BeforeEach {
            Mock Invoke-Command {
                foreach ($record in & $ScriptBlock) {
                    $record | Add-Member -NotePropertyName PSComputerName -NotePropertyValue 'WEB1' -PassThru
                }
            }
            Mock Get-Service { }
            Mock Get-ChildItem { } -ParameterFilter { $Path -eq 'Cert:\LocalMachine\My' }
            Mock Get-CimInstance { [PSCustomObject]@{ SSLCertificateSHA1Hash = 'abcdef0123456789abcdef0123456789abcdef01' } } -ParameterFilter { $ClassName -eq 'Win32_TSGeneralSetting' }
            Mock Get-ItemProperty { [PSCustomObject]@{ PortNumber = 3390 } } -ParameterFilter { $LiteralPath -like '*WinStations\RDP-Tcp' }
        }

        It 'geeft een binding RDP voor een certificaat uit LocalMachine\My' {
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like 'Cert:\LocalMachine\My\*' }
            $binding = Get-CPRemoteCertificateData -ComputerName 'WEB1' | Where-Object RecordType -eq 'Binding'
            $binding.SiteName | Should -Be 'RDP'
            $binding.Protocol | Should -Be 'rdp'
            $binding.Port | Should -Be 3390
            $binding.BindingInformation | Should -Be '*:3390:'
            $binding.CertificateHash | Should -Be 'ABCDEF0123456789ABCDEF0123456789ABCDEF01'
            Should -Invoke Test-Path -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'Cert:\LocalMachine\My\abcdef0123456789abcdef0123456789abcdef01' }
        }

        It 'slaat het standaardcertificaat van RDP over, dat niet in LocalMachine\My staat' {
            Mock Test-Path { $false } -ParameterFilter { $LiteralPath -like 'Cert:\LocalMachine\My\*' }
            @(Get-CPRemoteCertificateData -ComputerName 'WEB1' -WarningVariable warnings) | Should -HaveCount 0
            $warnings | Should -HaveCount 0
        }

        It 'neemt poort 3389 als het register geen poort geeft' {
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like 'Cert:\LocalMachine\My\*' }
            Mock Get-ItemProperty { } -ParameterFilter { $LiteralPath -like '*WinStations\RDP-Tcp' }
            (Get-CPRemoteCertificateData -ComputerName 'WEB1').Port | Should -Be 3389
        }
    }

    Context 'het echte scriptblock, lokaal uitgevoerd' {
        It 'geeft platte records die serialisatie met diepte 1 overleven' {
            # Bootst remoting na: het scriptblock draait lokaal en elk record gaat door
            # dezelfde serialisatie als bij Invoke-Command.
            Mock Invoke-Command {
                foreach ($record in & $ScriptBlock) {
                    $copy = [System.Management.Automation.PSSerializer]::Deserialize([System.Management.Automation.PSSerializer]::Serialize($record, 1))
                    $copy | Add-Member -NotePropertyName PSComputerName -NotePropertyValue 'LOKAAL' -PassThru
                }
            }
            $records = @(Get-CPRemoteCertificateData -ComputerName 'LOKAAL' -WarningAction SilentlyContinue)

            Should -Invoke Write-CPLog -Times 0 -ParameterFilter { $Message -like 'Server LOKAAL mislukt*' }
            foreach ($record in $records) {
                $record.RecordType | Should -BeIn @('Certificate', 'Binding')
                $record.ComputerName | Should -Be 'LOKAAL'
            }
            foreach ($certificate in @($records | Where-Object RecordType -eq 'Certificate')) {
                $certificate.Thumbprint | Should -Match '^[0-9A-F]{40}$'
                $certificate.NotAfter | Should -BeOfType [datetime]
                foreach ($name in $certificate.DnsNameList) { $name | Should -BeOfType [string] }
            }
            foreach ($binding in @($records | Where-Object { $_.RecordType -eq 'Binding' -and $_.CertificateHash })) {
                $binding.CertificateHash | Should -Match '^[0-9A-F]{40}$'
            }
        }
    }
}
