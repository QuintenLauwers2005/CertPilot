BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Write-CPLog.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Get-CPDnsNodeName.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Add-CPDnsTxtRecord.ps1"

    # Lege versies van de cmdlets uit de module DnsServer, die op DC1 bestaan maar
    # niet op deze pc. De tests vervangen ze met Mock.
    function Get-DnsServerResourceRecord { param($ZoneName, $Name, $RRType) }
    function Add-DnsServerResourceRecord { param($ZoneName, [switch]$Txt, $Name, $DescriptiveText, $TimeToLive) }

    function New-TxtRecord {
        param([string]$Text)
        [PSCustomObject]@{ RecordData = [PSCustomObject]@{ DescriptiveText = $Text } }
    }

    $script:recordParameters = @{
        RecordName = '_acme-challenge.web1.certpilot.local'
        Value      = 'abc123'
        ZoneName   = 'certpilot.local'
        DnsServer  = '192.168.56.10'
    }
}

Describe 'Add-CPDnsTxtRecord' {
    BeforeEach {
        Mock Write-CPLog { }
        # Voert het echte scriptblock lokaal uit, zoals DC1 het zou doen.
        Mock Invoke-Command { & $ScriptBlock @ArgumentList }
        Mock Get-DnsServerResourceRecord { }
        Mock Add-DnsServerResourceRecord { }
    }

    It 'voert de opdracht uit op de DNS-server, met zone, naam en waarde' {
        Add-CPDnsTxtRecord @recordParameters
        Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter {
            $ComputerName -eq '192.168.56.10' -and
            ($ArgumentList -join '|') -eq 'certpilot.local|_acme-challenge.web1|abc123'
        }
    }

    It 'maakt het record aan met een TTL van 10 seconden' {
        Add-CPDnsTxtRecord @recordParameters
        Should -Invoke Add-DnsServerResourceRecord -Times 1 -Exactly -ParameterFilter {
            $ZoneName -eq 'certpilot.local' -and $Name -eq '_acme-challenge.web1' -and
            $DescriptiveText -eq 'abc123' -and $TimeToLive -eq [timespan]::FromSeconds(10)
        }
    }

    It 'maakt niets aan als het record met dezelfde waarde al bestaat' {
        Mock Get-DnsServerResourceRecord { New-TxtRecord -Text 'abc123' }
        Add-CPDnsTxtRecord @recordParameters
        Should -Invoke Add-DnsServerResourceRecord -Times 0
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Message -like '*Bestond al' }
    }

    It 'maakt wel een record aan als er alleen een andere waarde staat' {
        Mock Get-DnsServerResourceRecord { New-TxtRecord -Text 'oude-waarde' }
        Add-CPDnsTxtRecord @recordParameters
        Should -Invoke Add-DnsServerResourceRecord -Times 1 -Exactly
    }

    It 'zet de waarde niet in het logbestand' {
        Add-CPDnsTxtRecord @recordParameters
        Should -Invoke Write-CPLog -Times 0 -ParameterFilter { $Message -like '*abc123*' }
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Message -like '*_acme-challenge.web1.certpilot.local*Aangemaakt' }
    }

    It 'geeft Credential alleen door als die is opgegeven' {
        $dnsCredential = New-Object System.Management.Automation.PSCredential ('CERTPILOT\dns', (ConvertTo-SecureString 'x' -AsPlainText -Force))
        Add-CPDnsTxtRecord @recordParameters
        Add-CPDnsTxtRecord @recordParameters -Credential $dnsCredential
        Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter { -not $PesterBoundParameters.ContainsKey('Credential') }
        Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter { $PesterBoundParameters['Credential'].UserName -eq 'CERTPILOT\dns' }
    }

    It 'doet niets met -WhatIf' {
        Add-CPDnsTxtRecord @recordParameters -WhatIf
        Should -Invoke Invoke-Command -Times 0
    }

    It 'weigert een naam buiten de zone, nog voor er iets naar de server gaat' {
        { Add-CPDnsTxtRecord @recordParameters -RecordName '_acme-challenge.example.com' } | Should -Throw '*valt niet onder de zone*'
        Should -Invoke Invoke-Command -Times 0
    }

    It 'geeft een duidelijke fout en logt ze als de DNS-server niet antwoordt' {
        Mock Invoke-Command { throw 'WinRM cannot complete the operation' }
        { Add-CPDnsTxtRecord @recordParameters } |
            Should -Throw -ExpectedMessage 'TXT-record _acme-challenge.web1.certpilot.local kon niet aangemaakt worden op 192.168.56.10: WinRM cannot complete the operation'
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' }
    }
}
