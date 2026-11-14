BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\ConvertFrom-CPSubnet.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Get-CPTlsCertificate.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Invoke-CPTlsScan.ps1"

    # Een certificaat met private sleutel voor een test-server. Via PFX, want SChannel
    # aanvaardt geen sleutel die alleen in het geheugen bestaat.
    function New-TestCertificate {
        param([string]$Subject = 'CN=test.local', [string[]]$DnsName = @('test.local'), [int]$Days = 20)
        $key = [System.Security.Cryptography.RSA]::Create(2048)
        $request = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
            $Subject, $key, [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
        if ($DnsName) {
            $san = [System.Security.Cryptography.X509Certificates.SubjectAlternativeNameBuilder]::new()
            $san.AddIpAddress([System.Net.IPAddress]::Loopback)
            foreach ($name in $DnsName) { $san.AddDnsName($name) }
            $request.CertificateExtensions.Add($san.Build())
        }
        $temporary = $request.CreateSelfSigned((Get-Date).AddDays(-1), (Get-Date).AddDays($Days))
        [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($temporary.Export('Pfx'))
    }

    # Een server op localhost voor Connections verbindingen. Mode Tls doet een handshake
    # en geeft de ontvangen SNI-naam terug; Silent aanvaardt en zwijgt; Close sluit meteen.
    # Een verbinding zonder handshake (zoals de TCP-controle van Invoke-CPTlsScan) telt mee.
    function Start-TestServer {
        param([ValidateSet('Tls', 'Silent', 'Close')][string]$Mode = 'Tls', $Certificate, [int]$Connections = 1)
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $listener.Start()
        $shell = [powershell]::Create().AddScript({
                param($listener, $certificate, $mode, $connections)
                for ($i = 0; $i -lt $connections; $i++) {
                    $client = $listener.AcceptTcpClient()
                    try {
                        if ($mode -eq 'Tls') {
                            $ssl = [System.Net.Security.SslStream]::new($client.GetStream(), $false)
                            try {
                                $ssl.AuthenticateAsServer($certificate)
                                $ssl.TargetHostName
                                Start-Sleep -Milliseconds 100
                            }
                            finally { $ssl.Dispose() }
                        }
                        elseif ($mode -eq 'Silent') {
                            Start-Sleep -Milliseconds 1500
                        }
                    }
                    catch { $null = $_ }
                    finally { $client.Dispose() }
                }
            }).AddArgument($listener).AddArgument($Certificate).AddArgument($Mode).AddArgument($Connections)
        [PSCustomObject]@{ Listener = $listener; Shell = $shell; Handle = $shell.BeginInvoke(); Port = $listener.LocalEndpoint.Port }
    }

    function Stop-TestServer {
        param($Server)
        $output = $null
        if ($Server.Handle.AsyncWaitHandle.WaitOne(5000)) { $output = $Server.Shell.EndInvoke($Server.Handle) }
        $Server.Listener.Stop()
        $Server.Shell.Dispose()
        $output
    }

    # Een poort die zeker dicht is: even openen, het nummer onthouden en weer sluiten.
    function Get-ClosedPort {
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $listener.Start()
        $port = $listener.LocalEndpoint.Port
        $listener.Stop()
        $port
    }
}

Describe 'ConvertFrom-CPSubnet' {
    It 'geeft de 254 hostadressen van een /24, zonder netwerk- en broadcastadres' {
        $result = @(ConvertFrom-CPSubnet -Subnet '192.168.56.0/24')
        $result.Count | Should -Be 254
        $result[0] | Should -Be '192.168.56.1'
        $result[-1] | Should -Be '192.168.56.254'
    }

    It 'neemt het bereik waarin het adres ligt' {
        ConvertFrom-CPSubnet -Subnet '192.168.56.20/29' | Should -Be @('192.168.56.17', '192.168.56.18', '192.168.56.19', '192.168.56.20', '192.168.56.21', '192.168.56.22')
    }

    It 'telt over een byte heen' {
        $result = @(ConvertFrom-CPSubnet -Subnet '10.0.0.0/23')
        $result.Count | Should -Be 510
        $result[254] | Should -Be '10.0.0.255'
        $result[255] | Should -Be '10.0.1.0'
    }

    It 'geeft bij /32 het adres zelf, en bij /31 beide adressen' {
        ConvertFrom-CPSubnet -Subnet '192.168.56.20/32' | Should -Be '192.168.56.20'
        ConvertFrom-CPSubnet -Subnet '192.168.56.20/31' | Should -Be @('192.168.56.20', '192.168.56.21')
    }

    It 'aanvaardt een /22, maar weigert een groter bereik' {
        @(ConvertFrom-CPSubnet -Subnet '192.168.56.0/22').Count | Should -Be 1022
        { ConvertFrom-CPSubnet -Subnet '192.168.0.0/16' } |
            Should -Throw -ExpectedMessage 'Het bereik 192.168.0.0/16 is te groot (65536 adressen). Het grootste toegelaten bereik is /22 (1024 adressen).'
    }

    It 'volgt een andere grens via -MinimumPrefixLength' {
        { ConvertFrom-CPSubnet -Subnet '192.168.56.0/24' -MinimumPrefixLength 26 } | Should -Throw -ExpectedMessage '*/26 (64 adressen)*'
    }

    It 'weigert <Subnet>' -ForEach @(
        @{ Subnet = '192.168.56.0' }
        @{ Subnet = '192.168.56.0/33' }
        @{ Subnet = '300.168.56.0/24' }
        @{ Subnet = 'web1/24' }
        @{ Subnet = 'fe80::/120' }
    ) {
        { ConvertFrom-CPSubnet -Subnet $Subnet } | Should -Throw -ExpectedMessage ('Ongeldig bereik "{0}"*' -f $Subnet)
    }
}

Describe 'Get-CPTlsCertificate' {
    BeforeAll {
        $script:certificate = New-TestCertificate -Subject 'CN=test.local' -DnsName 'test.local', 'www.test.local'
    }

    It 'leest het certificaat met zijn gegevens, en stuurt de naam als SNI' {
        $server = Start-TestServer -Certificate $certificate
        $result = Get-CPTlsCertificate -ComputerName '127.0.0.1' -Port $server.Port -ServerName 'www.test.local'
        $sni = Stop-TestServer $server

        $result.Connected | Should -BeTrue
        $result.Thumbprint | Should -Be $certificate.Thumbprint
        $result.Subject | Should -Be 'CN=test.local'
        $result.Issuer | Should -Be 'CN=test.local'
        $result.SelfSigned | Should -BeTrue
        $result.DnsNames | Should -Be @('test.local', 'www.test.local')
        $result.NotAfter | Should -Be $certificate.NotAfter
        $result.Protocol | Should -Match '^Tls'
        $result.Problem | Should -BeNullOrEmpty
        $sni | Should -Be 'www.test.local'
    }

    It 'stuurt geen SNI naar een IP-adres' {
        $server = Start-TestServer -Certificate $certificate
        $result = Get-CPTlsCertificate -ComputerName '127.0.0.1' -Port $server.Port
        $sni = Stop-TestServer $server
        $result.ServerName | Should -Be '127.0.0.1'
        $result.Thumbprint | Should -Be $certificate.Thumbprint
        $sni | Should -BeNullOrEmpty
    }

    It 'neemt de CN als er geen Subject Alternative Name is' {
        $old = New-TestCertificate -Subject 'CN=oud.test.local' -DnsName @()
        $server = Start-TestServer -Certificate $old
        $result = Get-CPTlsCertificate -ComputerName '127.0.0.1' -Port $server.Port
        $null = Stop-TestServer $server
        $result.DnsNames | Should -Be @('oud.test.local')
    }

    It 'meldt een gesloten poort als Geen verbinding' {
        # Windows probeert een geweigerde verbinding op localhost zo'n 2 s opnieuw: ruime timeout.
        $result = Get-CPTlsCertificate -ComputerName '127.0.0.1' -Port (Get-ClosedPort) -TimeoutMilliseconds 5000
        $result.Connected | Should -BeFalse
        $result.Thumbprint | Should -BeNullOrEmpty
        $result.Problem | Should -BeLike 'Geen verbinding: *'
    }

    It 'meldt een open poort die niet antwoordt als Geen TLS, na de timeout' {
        $server = Start-TestServer -Mode Silent
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $result = Get-CPTlsCertificate -ComputerName '127.0.0.1' -Port $server.Port -TimeoutMilliseconds 300
        $watch.Stop()
        $null = Stop-TestServer $server
        $result.Connected | Should -BeTrue
        $result.Thumbprint | Should -BeNullOrEmpty
        $result.Problem | Should -BeLike 'Geen TLS: *'
        $watch.ElapsedMilliseconds | Should -BeLessThan 1500
    }

    It 'meldt een server die de verbinding meteen sluit als Geen TLS' {
        $server = Start-TestServer -Mode Close
        $result = Get-CPTlsCertificate -ComputerName '127.0.0.1' -Port $server.Port
        $null = Stop-TestServer $server
        $result.Connected | Should -BeTrue
        $result.Problem | Should -BeLike 'Geen TLS: *'
    }

    It 'wacht niet langer dan de timeout op een adres dat niet antwoordt' {
        # 192.0.2.1 is een documentatieadres (RFC 5737): het hoort nooit te antwoorden.
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $result = Get-CPTlsCertificate -ComputerName '192.0.2.1' -Port 443 -TimeoutMilliseconds 300
        $watch.Stop()
        $result.Connected | Should -BeFalse
        $result.Problem | Should -Match '^Geen (antwoord binnen 300 ms|verbinding: )'
        $watch.ElapsedMilliseconds | Should -BeLessThan 2000
    }
}

Describe 'Invoke-CPTlsScan' {
    It 'bevraagt alle eindpunten parallel, met de functie opnieuw aangemaakt in elke runspace' {
        $certificate = New-TestCertificate
        # Twee verbindingen: eerst de TCP-controle, dan de handshake.
        $server = Start-TestServer -Certificate $certificate -Connections 2
        $closed = Get-ClosedPort
        $targets = @(
            [PSCustomObject]@{ ComputerName = '127.0.0.1'; Port = $server.Port; ServerName = 'test.local' }
            [PSCustomObject]@{ ComputerName = '127.0.0.1'; Port = $closed }
        )
        $results = @(Invoke-CPTlsScan -Target $targets -TimeoutMilliseconds 5000)
        $sni = Stop-TestServer $server

        $results.Count | Should -Be 2
        ($results | Where-Object Port -eq $server.Port).Thumbprint | Should -Be $certificate.Thumbprint
        ($results | Where-Object Port -eq $closed).Problem | Should -BeLike 'Geen verbinding: *'
        $sni | Should -Be 'test.local'
    }

    It 'geeft niets terug zonder eindpunten' {
        @(Invoke-CPTlsScan -Target @()).Count | Should -Be 0
    }

    It 'wacht samen een keer de timeout, niet een keer per eindpunt' {
        # 192.0.2.x is een documentatiebereik (RFC 5737): het hoort nooit te antwoorden.
        $targets = 1..20 | ForEach-Object { [PSCustomObject]@{ ComputerName = "192.0.2.$_"; Port = 443 } }
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $results = @(Invoke-CPTlsScan -Target $targets -TimeoutMilliseconds 300)
        $watch.Stop()
        $results.Count | Should -Be 20
        $results.Connected | Should -Not -Contain $true
        $watch.ElapsedMilliseconds | Should -BeLessThan 3000
    }

    It 'werkt in groepen van ThrottleLimit, en slaat niemand over' {
        $closed = Get-ClosedPort
        $targets = 1..5 | ForEach-Object { [PSCustomObject]@{ ComputerName = 'bestaat-niet.invalid'; Port = $closed + $_ } }
        $results = @(Invoke-CPTlsScan -Target $targets -ThrottleLimit 2)
        $results.Count | Should -Be 5
        ($results.Port | Sort-Object) | Should -Be @($targets.Port)
    }

    It 'meldt een naam die niet bestaat als Geen verbinding, met dezelfde eigenschappen als Get-CPTlsCertificate' {
        $result = Invoke-CPTlsScan -Target @([PSCustomObject]@{ ComputerName = 'bestaat-niet.invalid'; Port = 443; ServerName = 'sni.invalid' })
        $result.Connected | Should -BeFalse
        $result.Problem | Should -BeLike 'Geen verbinding: *'
        $result.ServerName | Should -Be 'sni.invalid'
        $reference = Get-CPTlsCertificate -ComputerName 'bestaat-niet.invalid'
        $result.PSObject.Properties.Name | Should -Be $reference.PSObject.Properties.Name
    }
}

Describe 'Find-CPTlsEndpoint' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force
    }

    AfterAll {
        Remove-Module CertPilot -ErrorAction SilentlyContinue
    }

    BeforeEach {
        # Een eigen Config\CertPilot.psd1 op deze pc mag de tests niet beinvloeden.
        Mock Test-Path -ModuleName CertPilot { & (Get-Command -Name Test-Path -CommandType Cmdlet) @PesterBoundParameters }
        Mock Test-Path -ModuleName CertPilot -ParameterFilter { $LiteralPath -like '*Config\CertPilot.psd1' } { $false }
        Mock Write-CPLog -ModuleName CertPilot {}

        # Een nagebootste scan: een certificaat op .20 en op elke naam, poort 3389 open
        # zonder TLS, de rest dicht.
        Mock Invoke-CPTlsScan -ModuleName CertPilot {
            foreach ($item in $Target) {
                $hasCertificate = ($item.ComputerName -eq '192.168.56.20' -or $item.ComputerName -like '*.local') -and $item.Port -eq 443
                [PSCustomObject]@{
                    ComputerName = $item.ComputerName
                    Port         = $item.Port
                    Connected    = $hasCertificate -or $item.Port -eq 3389
                    Subject      = if ($hasCertificate) { 'CN={0}' -f $item.ComputerName }
                    Issuer       = if ($hasCertificate) { 'CN=Lab CA' }
                    DnsNames     = if ($hasCertificate) { [string[]]@($item.ComputerName) } else { [string[]]@() }
                    Thumbprint   = if ($hasCertificate) { 'AB' * 20 }
                    NotAfter     = if ($hasCertificate) { (Get-Date).AddDays(10) }
                    SelfSigned   = if ($hasCertificate) { $false }
                    Protocol     = if ($hasCertificate) { 'Tls13' }
                    Problem      = if ($hasCertificate) { $null } elseif ($item.Port -eq 3389) { 'Geen TLS: reset' } else { 'Geen verbinding: refused' }
                }
            }
        }
    }

    It 'scant elk adres van het bereik op elke poort, en toont alleen de certificaten' {
        $result = @(Find-CPTlsEndpoint -Subnet '192.168.56.16/29' -Port 443, 3389 -CriticalDays 7 -WarningDays 16)
        Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Target.Count -eq 12 }
        $result.Count | Should -Be 1
        $result[0].ComputerName | Should -Be '192.168.56.20'
        $result[0].Port | Should -Be 443
        $result[0].PSObject.TypeNames[0] | Should -Be 'CertPilot.TlsEndpoint'
    }

    It 'berekent DaysRemaining en Status met de drempels' {
        $result = Find-CPTlsEndpoint -ComputerName 'web.certpilot.local' -CriticalDays 7 -WarningDays 16
        $result.DaysRemaining | Should -BeIn 9, 10
        $result.Status | Should -Be 'Waarschuwing'
        (Find-CPTlsEndpoint -ComputerName 'web.certpilot.local' -CriticalDays 11 -WarningDays 16).Status | Should -Be 'Kritiek'
    }

    It 'neemt de drempels uit de configuratie' {
        Mock Import-CPConfiguration -ModuleName CertPilot { [PSCustomObject]@{ Path = $Path; CriticalDays = 14; WarningDays = 30 } }
        (Find-CPTlsEndpoint -ComputerName 'web.certpilot.local' -ConfigurationPath 'TestDrive:\x.psd1').Status | Should -Be 'Kritiek'
    }

    It 'toont met -IncludeFailed ook Geen TLS en Geen verbinding, met de reden' {
        $result = @(Find-CPTlsEndpoint -ComputerName '192.168.56.10' -Port 443, 3389 -IncludeFailed)
        $result.Count | Should -Be 2
        ($result | Where-Object Port -eq 443).Status | Should -Be 'Geen verbinding'
        ($result | Where-Object Port -eq 443).Problem | Should -Be 'Geen verbinding: refused'
        ($result | Where-Object Port -eq 3389).Status | Should -Be 'Geen TLS'
        ($result | Where-Object Port -eq 3389).DaysRemaining | Should -BeNullOrEmpty
    }

    It 'sorteert adressen numeriek, dan de namen, en per adres op poort' {
        $result = @(Find-CPTlsEndpoint -ComputerName 'b.local', 'a.local', '192.168.56.9', '192.168.56.10' -Port 3389, 443 -IncludeFailed)
        ($result | ForEach-Object { '{0}:{1}' -f $_.ComputerName, $_.Port }) | Should -Be @(
            '192.168.56.9:443', '192.168.56.9:3389', '192.168.56.10:443', '192.168.56.10:3389'
            'a.local:443', 'a.local:3389', 'b.local:443', 'b.local:3389'
        )
    }

    It 'scant een naam en een adres maar een keer, ook als ze dubbel opgegeven zijn' {
        $null = Find-CPTlsEndpoint -ComputerName '192.168.56.20', 'web.local', 'WEB.local' -Subnet '192.168.56.20/31' -Port 443, 443
        Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
            ($Target.ComputerName -join ',') -eq '192.168.56.20,web.local,192.168.56.21'
        }
    }

    It 'aanvaardt objecten met DNSHostName uit de pipeline, en scant ze samen' {
        $computers = @(
            [PSCustomObject]@{ DNSHostName = 'web1.certpilot.local' }
            [PSCustomObject]@{ DNSHostName = 'web2.certpilot.local' }
        )
        $result = @($computers | Find-CPTlsEndpoint)
        $result.Count | Should -Be 2
        Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 1 -Exactly
    }

    It 'geeft TimeoutMilliseconds en ThrottleLimit door' {
        $null = Find-CPTlsEndpoint -ComputerName 'web.local' -TimeoutMilliseconds 500 -ThrottleLimit 8
        Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $TimeoutMilliseconds -eq 500 -and $ThrottleLimit -eq 8 }
    }

    It 'logt wat er gescand werd en wat er gevonden werd' {
        $null = Find-CPTlsEndpoint -Subnet '192.168.56.16/29' -Port 443, 3389
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
            $Message -eq 'Netwerkscan gestart: bereik 192.168.56.16/29, poort 443, 3389, 12 eindpunt(en).'
        }
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
            $Message -eq 'Netwerkscan klaar: 1 certificaat/certificaten gevonden, 6 open poort(en) zonder TLS, 5 zonder verbinding.'
        }
    }

    It 'weigert meer dan 1024 adressen samen, voor er iets gescand wordt' {
        { Find-CPTlsEndpoint -Subnet '10.0.0.0/22', '10.0.4.0/24' } |
            Should -Throw -ExpectedMessage 'De bereiken 10.0.0.0/22, 10.0.4.0/24 hebben samen 1276 adressen. Hoogstens 1024 adressen per scan.'
        Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 0
    }

    It 'weigert een ongeldig bereik voor er iets gescand wordt' {
        { Find-CPTlsEndpoint -Subnet '10.0.0.0/8' } | Should -Throw -ExpectedMessage 'Het bereik 10.0.0.0/8 is te groot*'
        Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 0
    }

    It 'vraagt -ComputerName of -Subnet' {
        { Find-CPTlsEndpoint } | Should -Throw -ExpectedMessage 'Geef -ComputerName of -Subnet op.'
    }

    It 'waarschuwt bij een lege pipeline, en scant niets' {
        $result = @() | Find-CPTlsEndpoint -WarningVariable warnings -WarningAction SilentlyContinue
        $result | Should -BeNullOrEmpty
        $warnings | Should -Be 'Geen namen ontvangen via de pipeline; er is niets gescand.'
        Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 0
    }

    It 'weigert omgekeerde drempels meteen' {
        { Find-CPTlsEndpoint -ComputerName 'web.local' -CriticalDays 20 -WarningDays 10 } | Should -Throw -ExpectedMessage 'CriticalDays (20) moet kleiner zijn dan WarningDays (10).'
        Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 0
    }
}
