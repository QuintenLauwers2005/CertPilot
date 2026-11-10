BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Get-CPDnsNodeName.ps1"
}

Describe 'Get-CPDnsNodeName' {
    It 'geeft <Expected> voor <RecordName>' -TestCases @(
        @{ RecordName = '_acme-challenge.web1.certpilot.local'; Expected = '_acme-challenge.web1' }
        @{ RecordName = '_acme-challenge.certpilot.local'; Expected = '_acme-challenge' }
        @{ RecordName = '_acme-challenge.web1.certpilot.local.'; Expected = '_acme-challenge.web1' }
        @{ RecordName = '_ACME-CHALLENGE.WEB1.CERTPILOT.LOCAL'; Expected = '_ACME-CHALLENGE.WEB1' }
        @{ RecordName = 'certpilot.local'; Expected = '@' }
    ) {
        Get-CPDnsNodeName -RecordName $RecordName -ZoneName 'certpilot.local' | Should -Be $Expected
    }

    It 'weigert een naam buiten de zone' {
        { Get-CPDnsNodeName -RecordName '_acme-challenge.example.com' -ZoneName 'certpilot.local' } |
            Should -Throw -ExpectedMessage '*valt niet onder de zone certpilot.local*'
    }

    It 'weigert een naam die alleen op de zone lijkt' {
        # notcertpilot.local eindigt op certpilot.local, maar is een andere zone.
        { Get-CPDnsNodeName -RecordName '_acme-challenge.notcertpilot.local' -ZoneName 'certpilot.local' } |
            Should -Throw -ExpectedMessage '*valt niet onder de zone*'
    }
}
