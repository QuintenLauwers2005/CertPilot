BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Wait-CPDnsTxtRecord.ps1"

    function New-TxtAnswer {
        param([string[]]$Strings)
        [PSCustomObject]@{ Name = '_acme-challenge.web1.certpilot.local'; Type = 'TXT'; Strings = $Strings }
    }

    $script:waitParameters = @{
        RecordName = '_acme-challenge.web1.certpilot.local'
        Value      = 'abc123'
        DnsServer  = '192.168.56.10'
    }
}

Describe 'Wait-CPDnsTxtRecord' {
    BeforeEach {
        Mock Start-Sleep { }
    }

    It 'stopt meteen als het record er bij de eerste poging is' {
        Mock Resolve-DnsName { New-TxtAnswer -Strings 'abc123' }
        { Wait-CPDnsTxtRecord @waitParameters } | Should -Not -Throw
        Should -Invoke Resolve-DnsName -Times 1 -Exactly
        Should -Invoke Start-Sleep -Times 0
    }

    It 'vraagt het record rechtstreeks aan de DNS-server, zonder hosts-bestand' {
        Mock Resolve-DnsName { New-TxtAnswer -Strings 'abc123' }
        Wait-CPDnsTxtRecord @waitParameters
        Should -Invoke Resolve-DnsName -Times 1 -Exactly -ParameterFilter {
            $Name -eq '_acme-challenge.web1.certpilot.local' -and $Type -eq 'TXT' -and
            $Server -contains '192.168.56.10' -and $DnsOnly -and $NoHostsFile
        }
    }

    It 'probeert opnieuw tot het record verschijnt' {
        $script:calls = 0
        Mock Resolve-DnsName {
            $script:calls++
            if ($script:calls -lt 3) { throw 'DNS name does not exist' }
            New-TxtAnswer -Strings 'abc123'
        }
        Wait-CPDnsTxtRecord @waitParameters -RetryIntervalSeconds 2
        Should -Invoke Resolve-DnsName -Times 3 -Exactly
        Should -Invoke Start-Sleep -Times 2 -Exactly -ParameterFilter { $Seconds -eq 2 }
    }

    It 'wacht ook als er alleen een andere waarde staat' {
        Mock Resolve-DnsName { New-TxtAnswer -Strings 'oude-waarde' }
        { Wait-CPDnsTxtRecord @waitParameters -RetryCount 3 } | Should -Throw
        Should -Invoke Resolve-DnsName -Times 3 -Exactly
    }

    It 'vindt de waarde tussen meerdere TXT-records' {
        Mock Resolve-DnsName { New-TxtAnswer -Strings 'oude-waarde'; New-TxtAnswer -Strings 'abc123' }
        { Wait-CPDnsTxtRecord @waitParameters } | Should -Not -Throw
    }

    It 'voegt een waarde in stukken samen' {
        Mock Resolve-DnsName { New-TxtAnswer -Strings 'abc', '123' }
        { Wait-CPDnsTxtRecord @waitParameters } | Should -Not -Throw
    }

    It 'negeert antwoorden die geen TXT zijn, zoals een SOA bij een onbekende naam' {
        Mock Resolve-DnsName { [PSCustomObject]@{ Name = 'certpilot.local'; Type = 'SOA'; Strings = $null } }
        { Wait-CPDnsTxtRecord @waitParameters -RetryCount 2 } | Should -Throw
    }

    It 'geeft een TimeoutException met naam, server en aantal pogingen' {
        Mock Resolve-DnsName { throw 'DNS name does not exist' }
        $thrown = { Wait-CPDnsTxtRecord @waitParameters -RetryCount 4 } | Should -Throw -PassThru
        $thrown.Exception | Should -BeOfType [System.TimeoutException]
        $thrown.Exception.Message | Should -Be 'TXT-record _acme-challenge.web1.certpilot.local met de verwachte waarde verscheen niet op 192.168.56.10 na 4 poging(en).'
        Should -Invoke Resolve-DnsName -Times 4 -Exactly
        Should -Invoke Start-Sleep -Times 3 -Exactly
    }
}
