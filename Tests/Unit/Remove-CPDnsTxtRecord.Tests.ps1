BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Write-CPLog.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Get-CPDnsNodeName.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Remove-CPDnsTxtRecord.ps1"

    # Lege versies van de cmdlets uit de module DnsServer; de tests vervangen ze met Mock.
    function Get-DnsServerResourceRecord { param($ZoneName, $Name, $RRType) }
    function Remove-DnsServerResourceRecord {
        param([Parameter(ValueFromPipeline)]$InputObject, $ZoneName, [switch]$Force)
        process { }
    }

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

Describe 'Remove-CPDnsTxtRecord' {
    BeforeEach {
        Mock Write-CPLog { }
        Mock Invoke-Command { & $ScriptBlock @ArgumentList }
        Mock Get-DnsServerResourceRecord { New-TxtRecord -Text 'abc123'; New-TxtRecord -Text 'andere-aanvraag' }
        Mock Remove-DnsServerResourceRecord { }
    }

    It 'verwijdert alleen het record met deze waarde' {
        Remove-CPDnsTxtRecord @recordParameters
        Should -Invoke Remove-DnsServerResourceRecord -Times 1 -Exactly -ParameterFilter {
            $InputObject.RecordData.DescriptiveText -eq 'abc123' -and $ZoneName -eq 'certpilot.local' -and $Force
        }
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Message -like '*: 1 verwijderd' }
    }

    It 'vindt het in orde als het record niet meer bestaat' {
        Mock Get-DnsServerResourceRecord { }
        { Remove-CPDnsTxtRecord @recordParameters -WarningVariable warnings } | Should -Not -Throw
        Should -Invoke Remove-DnsServerResourceRecord -Times 0
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Message -like '*: 0 verwijderd' }
    }

    It 'gooit geen fout als de DNS-server niet antwoordt, maar waarschuwt en logt' {
        Mock Invoke-Command { throw 'WinRM cannot complete the operation' }
        { Remove-CPDnsTxtRecord @recordParameters -WarningAction SilentlyContinue -WarningVariable warnings } | Should -Not -Throw
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' -and $Message -like '*Verwijder het met de hand*' }
    }

    It 'zet de fout ook in een waarschuwing' {
        Mock Invoke-Command { throw 'WinRM cannot complete the operation' }
        Remove-CPDnsTxtRecord @recordParameters -WarningAction SilentlyContinue -WarningVariable warnings
        "$warnings" | Should -BeLike '*kon niet verwijderd worden van 192.168.56.10*'
    }

    It 'zet de waarde niet in het logbestand' {
        Remove-CPDnsTxtRecord @recordParameters
        Should -Invoke Write-CPLog -Times 0 -ParameterFilter { $Message -like '*abc123*' }
    }

    It 'doet niets met -WhatIf' {
        Remove-CPDnsTxtRecord @recordParameters -WhatIf
        Should -Invoke Invoke-Command -Times 0
    }
}
