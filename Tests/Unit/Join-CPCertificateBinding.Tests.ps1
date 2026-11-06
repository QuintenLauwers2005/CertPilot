BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Join-CPCertificateBinding.ps1"

    $script:now = [datetime]'2026-11-06T12:00:00'

    function New-CertRecord {
        param([string]$Computer, [string]$Thumbprint, [datetime]$NotAfter = $script:now.AddDays(100), [string[]]$DnsNameList = @('site.certpilot.local'))
        [PSCustomObject]@{
            ComputerName = $Computer; RecordType = 'Certificate'; Thumbprint = $Thumbprint
            Subject = 'CN=test'; DnsNameList = $DnsNameList; NotBefore = $NotAfter.AddDays(-365)
            NotAfter = $NotAfter; Issuer = 'CN=test'; HasPrivateKey = $true
        }
    }

    function New-BindingRecord {
        param([string]$Computer, [string]$SiteName, [string]$Hash, [string]$HostName = 'site.certpilot.local', [int]$Port = 443, [string]$Protocol = 'https')
        [PSCustomObject]@{
            ComputerName = $Computer; RecordType = 'Binding'; SiteName = $SiteName; Protocol = $Protocol
            BindingInformation = '*:{0}:{1}' -f $Port, $HostName; HostName = $HostName; Port = $Port
            CertificateHash = $Hash; CertificateStoreName = 'My'
        }
    }
}

Describe 'Join-CPCertificateBinding' {
    It 'koppelt een binding aan het juiste certificaat' {
        $records = @(
            New-CertRecord -Computer 'WEB1' -Thumbprint 'AAA'
            New-CertRecord -Computer 'WEB1' -Thumbprint 'BBB'
            New-BindingRecord -Computer 'WEB1' -SiteName 'ok-01' -Hash 'AAA'
        )
        $items = @(Join-CPCertificateBinding -InputObject $records -ReferenceDate $now)
        $items | Should -HaveCount 2
        ($items | Where-Object Thumbprint -eq 'AAA').Sites | Should -Be @('ok-01')
        ($items | Where-Object Thumbprint -eq 'AAA').Bindings[0].HostName | Should -Be 'site.certpilot.local'
    }

    It 'geeft een certificaat zonder binding een lege lijst bij Sites' {
        $item = Join-CPCertificateBinding -InputObject @(New-CertRecord -Computer 'WEB1' -Thumbprint 'AAA') -ReferenceDate $now
        $item.Sites.GetType().Name | Should -Be 'String[]'
        $item.Sites | Should -HaveCount 0
        $item.Bindings | Should -HaveCount 0
    }

    It 'toont elke site maar een keer, ook met meerdere bindings' {
        $records = @(
            New-CertRecord -Computer 'WEB1' -Thumbprint 'AAA'
            New-BindingRecord -Computer 'WEB1' -SiteName 'site-b' -Hash 'AAA' -Port 443
            New-BindingRecord -Computer 'WEB1' -SiteName 'site-b' -Hash 'AAA' -Port 8443
            New-BindingRecord -Computer 'WEB1' -SiteName 'site-a' -Hash 'AAA'
        )
        $item = Join-CPCertificateBinding -InputObject $records -ReferenceDate $now
        $item.Sites | Should -Be @('site-a', 'site-b')
        $item.Bindings | Should -HaveCount 3
    }

    It 'koppelt alleen bindings van dezelfde server' {
        $records = @(
            New-CertRecord -Computer 'WEB1' -Thumbprint 'AAA'
            New-CertRecord -Computer 'WEB2' -Thumbprint 'AAA'
            New-BindingRecord -Computer 'WEB2' -SiteName 'alleen-web2' -Hash 'AAA'
        )
        $items = @(Join-CPCertificateBinding -InputObject $records -ReferenceDate $now)
        ($items | Where-Object ComputerName -eq 'WEB1').Sites | Should -HaveCount 0
        ($items | Where-Object ComputerName -eq 'WEB2').Sites | Should -Be @('alleen-web2')
    }

    It 'vergelijkt thumbprints zonder op hoofdletters te letten' {
        $records = @(
            New-CertRecord -Computer 'WEB1' -Thumbprint 'ABCDEF'
            New-BindingRecord -Computer 'WEB1' -SiteName 'ok-01' -Hash 'abcdef'
        )
        (Join-CPCertificateBinding -InputObject $records -ReferenceDate $now).Sites | Should -Be @('ok-01')
    }

    It 'negeert bindings zonder certificaat, zoals http' {
        $records = @(
            New-CertRecord -Computer 'WEB1' -Thumbprint 'AAA'
            New-BindingRecord -Computer 'WEB1' -SiteName 'Default Web Site' -Hash $null -Port 80 -Protocol 'http'
        )
        $item = Join-CPCertificateBinding -InputObject $records -ReferenceDate $now -WarningVariable warnings
        $item.Sites | Should -HaveCount 0
        $warnings | Should -HaveCount 0
    }

    It 'waarschuwt voor een binding met een certificaat dat niet in de lijst staat' {
        $records = @(New-BindingRecord -Computer 'WEB1' -SiteName 'wees' -Hash 'ONBEKEND')
        $items = @(Join-CPCertificateBinding -InputObject $records -ReferenceDate $now -WarningVariable warnings -WarningAction SilentlyContinue)
        $items | Should -HaveCount 0
        "$warnings" | Should -BeLike '*wees*WEB1*ONBEKEND*'
    }

    It 'rekent DaysRemaining af naar beneden, ook voor vervallen certificaten' -TestCases @(
        @{ Offset = [timespan]::FromHours(10 * 24 + 1); Expected = 10 }
        @{ Offset = [timespan]::FromHours(23); Expected = 0 }
        @{ Offset = [timespan]::FromHours(-36); Expected = -2 }
    ) {
        $record = New-CertRecord -Computer 'WEB1' -Thumbprint 'AAA' -NotAfter ($now + $Offset)
        (Join-CPCertificateBinding -InputObject @($record) -ReferenceDate $now).DaysRemaining | Should -Be $Expected
    }

    It 'geeft het object het type CertPilot.CertificateInventoryItem' {
        $item = Join-CPCertificateBinding -InputObject @(New-CertRecord -Computer 'WEB1' -Thumbprint 'AAA') -ReferenceDate $now
        $item.PSObject.TypeNames[0] | Should -Be 'CertPilot.CertificateInventoryItem'
    }

    It 'neemt de DNS-namen over en laat lege weg' {
        $record = New-CertRecord -Computer 'WEB1' -Thumbprint 'AAA' -DnsNameList @('a.certpilot.local', '', 'b.certpilot.local')
        (Join-CPCertificateBinding -InputObject @($record) -ReferenceDate $now).DnsNames | Should -Be @('a.certpilot.local', 'b.certpilot.local')
    }

    It 'aanvaardt pipeline-invoer' {
        $items = @(New-CertRecord -Computer 'WEB1' -Thumbprint 'AAA'), @(New-CertRecord -Computer 'WEB1' -Thumbprint 'BBB') |
            Join-CPCertificateBinding -ReferenceDate $now
        $items | Should -HaveCount 2
    }

    It 'geeft niets terug bij lege invoer, zonder fout' {
        @(Join-CPCertificateBinding -InputObject @() -ReferenceDate $now) | Should -HaveCount 0
    }
}
