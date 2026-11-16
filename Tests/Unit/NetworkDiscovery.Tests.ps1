BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\ConvertFrom-CPSubnet.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Get-CPTlsCertificate.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Invoke-CPTlsScan.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Get-CPDnsZoneHost.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Write-CPLog.ps1"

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
    # De modes Rdp* lezen eerst de RDP-aanvraag van 19 bytes en geven die terug als hex:
    # Rdp antwoordt met RDP_NEG_RSP (CredSSP gekozen) en doet dan de handshake,
    # RdpFailure antwoordt met RDP_NEG_FAILURE, RdpLegacy met een antwoord zonder
    # onderhandeling (de oude RDP-beveiliging).
    # Een verbinding zonder handshake (zoals de TCP-controle van Invoke-CPTlsScan) telt mee.
    function Start-TestServer {
        param([ValidateSet('Tls', 'Silent', 'Close', 'Rdp', 'RdpFailure', 'RdpLegacy')][string]$Mode = 'Tls', $Certificate, [int]$Connections = 1, [int]$Port = 0)
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
        $listener.Start()
        $shell = [powershell]::Create().AddScript({
                param($listener, $certificate, $mode, $connections)
                for ($i = 0; $i -lt $connections; $i++) {
                    $client = $listener.AcceptTcpClient()
                    try {
                        if ($mode -like 'Rdp*') {
                            $stream = $client.GetStream()
                            $stream.ReadTimeout = 3000
                            $request = [byte[]]::new(19)
                            $received = 0
                            while ($received -lt 19) {
                                $count = $stream.Read($request, $received, 19 - $received)
                                if ($count -eq 0) { break }
                                $received += $count
                            }
                            if ($received -lt 19) { continue }
                            [System.BitConverter]::ToString($request)
                            [byte[]]$response = switch ($mode) {
                                'Rdp' { 0x03, 0x00, 0x00, 0x13, 0x0E, 0xD0, 0x00, 0x00, 0x12, 0x34, 0x00, 0x02, 0x00, 0x08, 0x00, 0x02, 0x00, 0x00, 0x00 }
                                'RdpFailure' { 0x03, 0x00, 0x00, 0x13, 0x0E, 0xD0, 0x00, 0x00, 0x12, 0x34, 0x00, 0x03, 0x00, 0x08, 0x00, 0x02, 0x00, 0x00, 0x00 }
                                'RdpLegacy' { 0x03, 0x00, 0x00, 0x0B, 0x06, 0xD0, 0x00, 0x00, 0x12, 0x34, 0x00 }
                            }
                            $stream.Write($response, 0, $response.Length)
                            if ($mode -eq 'Rdp') {
                                $ssl = [System.Net.Security.SslStream]::new($stream, $false)
                                try {
                                    $ssl.AuthenticateAsServer($certificate)
                                    $ssl.TargetHostName
                                    Start-Sleep -Milliseconds 100
                                }
                                finally { $ssl.Dispose() }
                            }
                            else {
                                Start-Sleep -Milliseconds 200
                            }
                        }
                        elseif ($mode -eq 'Tls') {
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
        $result.Address | Should -Be '127.0.0.1'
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

    It 'verbindt met -Address, en houdt de naam voor het resultaat en voor SNI' {
        $server = Start-TestServer -Certificate $certificate
        $result = Get-CPTlsCertificate -ComputerName 'www.test.local' -Address '127.0.0.1' -Port $server.Port
        $sni = Stop-TestServer $server
        $result.ComputerName | Should -Be 'www.test.local'
        $result.Address | Should -Be '127.0.0.1'
        $result.Thumbprint | Should -Be $certificate.Thumbprint
        $sni | Should -Be 'www.test.local'
    }

    It 'geeft -Address terug, ook zonder verbinding' {
        $result = Get-CPTlsCertificate -ComputerName 'onbekend.test.local' -Address '127.0.0.1' -Port (Get-ClosedPort) -TimeoutMilliseconds 5000
        $result.Connected | Should -BeFalse
        $result.Address | Should -Be '127.0.0.1'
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
        $result.Address | Should -BeNullOrEmpty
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

    Context 'Remote Desktop (-Rdp)' {
        It 'stuurt eerst de RDP-aanvraag, en leest daarna het certificaat via TLS' {
            $server = Start-TestServer -Mode Rdp -Certificate $certificate
            $result = Get-CPTlsCertificate -ComputerName 'test.local' -Address '127.0.0.1' -Port $server.Port -Rdp
            $output = @(Stop-TestServer $server)

            # TPKT, X.224 Connection Request, RDP_NEG_REQ met TLS en CredSSP (3).
            $output[0] | Should -Be '03-00-00-13-0E-E0-00-00-00-00-00-01-00-08-00-03-00-00-00'
            $output[1] | Should -Be 'test.local'
            $result.Thumbprint | Should -Be $certificate.Thumbprint
            $result.Problem | Should -BeNullOrEmpty
        }

        It 'meldt een server die TLS en NLA weigert als Geen TLS, met de code' {
            $server = Start-TestServer -Mode RdpFailure
            $result = Get-CPTlsCertificate -ComputerName '127.0.0.1' -Port $server.Port -Rdp
            $null = Stop-TestServer $server
            $result.Connected | Should -BeTrue
            $result.Thumbprint | Should -BeNullOrEmpty
            $result.Problem | Should -Be 'Geen TLS: RDP: de server weigert TLS en NLA (code 2)'
        }

        It 'meldt de oude RDP-beveiliging, zonder TLS' {
            $server = Start-TestServer -Mode RdpLegacy
            $result = Get-CPTlsCertificate -ComputerName '127.0.0.1' -Port $server.Port -Rdp
            $null = Stop-TestServer $server
            $result.Problem | Should -Be 'Geen TLS: RDP: de server gebruikt de oude RDP-beveiliging, zonder TLS'
        }

        It 'meldt een server die de verbinding sluit' {
            $server = Start-TestServer -Mode Close
            $result = Get-CPTlsCertificate -ComputerName '127.0.0.1' -Port $server.Port -Rdp
            $null = Stop-TestServer $server
            $result.Problem | Should -BeLike 'Geen TLS: RDP: *'
        }

        It 'meldt een gewone TLS-server: die antwoordt niet op de RDP-aanvraag' {
            $server = Start-TestServer -Certificate $certificate
            $result = Get-CPTlsCertificate -ComputerName '127.0.0.1' -Port $server.Port -Rdp -TimeoutMilliseconds 500
            $null = Stop-TestServer $server
            $result.Thumbprint | Should -BeNullOrEmpty
            $result.Problem | Should -BeLike 'Geen TLS: RDP: *'
        }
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
            [PSCustomObject]@{ ComputerName = 'test.local'; Address = '127.0.0.1'; Port = $server.Port }
            [PSCustomObject]@{ ComputerName = 'dicht.test.local'; Address = '127.0.0.1'; Port = $closed }
        )
        $results = @(Invoke-CPTlsScan -Target $targets -TimeoutMilliseconds 5000)
        $sni = Stop-TestServer $server

        $results.Count | Should -Be 2
        $open = $results | Where-Object Port -eq $server.Port
        $open.Thumbprint | Should -Be $certificate.Thumbprint
        $open.ComputerName | Should -Be 'test.local'
        $open.Address | Should -Be '127.0.0.1'
        $dicht = $results | Where-Object Port -eq $closed
        $dicht.Problem | Should -BeLike 'Geen verbinding: *'
        $dicht.Address | Should -Be '127.0.0.1'
        $sni | Should -Be 'test.local'
    }

    It 'geeft niets terug zonder eindpunten' {
        @(Invoke-CPTlsScan -Target @()).Count | Should -Be 0
    }

    It 'doet op poort 3389 eerst de RDP-aanvraag' {
        $certificate = New-TestCertificate
        try {
            $server = Start-TestServer -Mode Rdp -Certificate $certificate -Connections 2 -Port 3389
        }
        catch {
            Set-ItResult -Skipped -Because 'poort 3389 is op deze pc al in gebruik'
            return
        }
        $result = Invoke-CPTlsScan -Target @([PSCustomObject]@{ ComputerName = 'test.local'; Address = '127.0.0.1'; Port = 3389 }) -TimeoutMilliseconds 3000
        $output = @(Stop-TestServer $server)
        $output[0] | Should -BeLike '03-00-00-13-0E-E0-*'
        $result.Thumbprint | Should -Be $certificate.Thumbprint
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

Describe 'Get-CPDnsZoneHost' {
    BeforeAll {
        # Bestaat alleen op een DNS-server; hier een lege versie om te kunnen mocken.
        function Get-DnsServerResourceRecord { param($ZoneName, $RRType) }
    }

    BeforeEach {
        Mock Write-CPLog { }
        Mock Invoke-Command { & $ScriptBlock @ArgumentList }
        Mock Get-DnsServerResourceRecord {
            $records = @(
                @('@', '192.168.56.10'), @('web1', '192.168.56.20'), @('*', '192.168.56.30'), @('*.app', '192.168.56.30')
                @('kritiek-01', '192.168.56.20'), @('web1', '192.168.56.20'), @('web1', '10.0.2.15'), @('DomainDnsZones', '192.168.56.10')
            )
            foreach ($record in $records) {
                [PSCustomObject]@{
                    HostName   = $record[0]
                    RecordData = [PSCustomObject]@{ IPv4Address = [System.Net.IPAddress]::Parse($record[1]) }
                }
            }
        }
    }

    It 'geeft elk record een keer, met naam en adres, gesorteerd en zonder wildcards' {
        $result = @(Get-CPDnsZoneHost -ZoneName 'certpilot.local' -DnsServer '192.168.56.10')
        ($result | ForEach-Object { '{0}={1}' -f $_.Name, $_.Address }) | Should -Be @(
            'certpilot.local=192.168.56.10'
            'DomainDnsZones.certpilot.local=192.168.56.10'
            'kritiek-01.certpilot.local=192.168.56.20'
            'web1.certpilot.local=10.0.2.15'
            'web1.certpilot.local=192.168.56.20'
        )
        Should -Invoke Get-DnsServerResourceRecord -Times 1 -Exactly -ParameterFilter { $ZoneName -eq 'certpilot.local' -and $RRType -eq 'A' }
    }

    It 'leest de zone op de DNS-server, met het account' {
        $credential = New-Object System.Management.Automation.PSCredential ('CERTPILOT\Administrator', (ConvertTo-SecureString 'x' -AsPlainText -Force))
        $null = Get-CPDnsZoneHost -ZoneName 'certpilot.local' -DnsServer '192.168.56.10' -Credential $credential
        Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter {
            $ComputerName -eq '192.168.56.10' -and $Credential.UserName -eq 'CERTPILOT\Administrator' -and $ScriptBlock.ToString() -match 'CertPilot:zonehosts'
        }
    }

    It 'neemt een punt achter de zone niet over in de namen' {
        (Get-CPDnsZoneHost -ZoneName 'certpilot.local.' -DnsServer 'dc1').Name | Should -Contain 'web1.certpilot.local'
    }

    It 'logt hoeveel namen er gevonden werden' {
        $null = Get-CPDnsZoneHost -ZoneName 'certpilot.local' -DnsServer 'dc1'
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Message -eq 'Zone certpilot.local gelezen op dc1: 4 naam/namen, 5 A-record(s).' }
    }

    It 'geeft een duidelijke fout als de zone niet gelezen kan worden, en logt ze' {
        Mock Invoke-Command { throw 'Access is denied' }
        { Get-CPDnsZoneHost -ZoneName 'certpilot.local' -DnsServer 'dc1' } |
            Should -Throw -ExpectedMessage 'De zone certpilot.local kon niet gelezen worden op dc1: Access is denied'
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' }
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
                $isAddress = $item.ComputerName -match '^\d+(\.\d+){3}$'
                $connected = $hasCertificate -or $item.Port -eq 3389
                [PSCustomObject]@{
                    ComputerName = $item.ComputerName
                    Address      = if ($item.Address) { $item.Address } elseif (-not $connected) { $null } elseif ($isAddress) { $item.ComputerName } else { '192.168.56.20' }
                    Port         = $item.Port
                    Connected    = $connected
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

    It 'vraagt -ComputerName, -Subnet of -ZoneName' {
        { Find-CPTlsEndpoint } | Should -Throw -ExpectedMessage 'Geef -ComputerName, -Subnet of -ZoneName op, of zet een blok Discovery in de configuratie.'
    }

    Context 'DNS-zone als bron' {
        BeforeEach {
            Mock Get-CPDnsZoneHost -ModuleName CertPilot {
                [PSCustomObject]@{ Name = 'kritiek-01.certpilot.local'; Address = '192.168.56.20' }
                [PSCustomObject]@{ Name = 'ok-01.certpilot.local'; Address = '192.168.56.20' }
            }
        }

        It 'scant elke naam uit de zone, met de naam als SNI en het adres uit de zone' {
            $result = @(Find-CPTlsEndpoint -ZoneName 'certpilot.local' -DnsServer '192.168.56.10')
            $result.ComputerName | Should -Be @('kritiek-01.certpilot.local', 'ok-01.certpilot.local')
            Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                ($Target | ForEach-Object { '{0}@{1}' -f $_.ComputerName, $_.Address }) -join ',' -eq 'kritiek-01.certpilot.local@192.168.56.20,ok-01.certpilot.local@192.168.56.20'
            }
            # Niet $result.Address: op een array is Address een ingebouwde methode.
            ($result | ForEach-Object Address) | Should -Be @('192.168.56.20', '192.168.56.20')
            Should -Invoke Get-CPDnsZoneHost -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $ZoneName -eq 'certpilot.local' -and $DnsServer -eq '192.168.56.10' -and -not $PesterBoundParameters.ContainsKey('Credential')
            }
        }

        It 'geeft het account door aan de DNS-server' {
            $credential = New-Object System.Management.Automation.PSCredential ('CERTPILOT\Administrator', (ConvertTo-SecureString 'x' -AsPlainText -Force))
            $null = Find-CPTlsEndpoint -ZoneName 'certpilot.local' -DnsServer '192.168.56.10' -Credential $credential
            Should -Invoke Get-CPDnsZoneHost -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\Administrator' }
        }

        It 'combineert de zone met namen en een bereik, en logt de bronnen' {
            $null = Find-CPTlsEndpoint -ComputerName 'extra.local', 'ok-01.certpilot.local' -ZoneName 'certpilot.local' -DnsServer 'dc1' -Subnet '192.168.56.20/32'
            Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                ($Target.ComputerName -join ',') -eq 'extra.local,kritiek-01.certpilot.local,ok-01.certpilot.local,192.168.56.20'
            }
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $Message -eq 'Netwerkscan gestart: 2 naam/namen en zone certpilot.local (2 namen) en bereik 192.168.56.20/32, poort 443, 4 eindpunt(en).'
            }
        }

        It 'waarschuwt bij een lege zone, en scant niets' {
            Mock Get-CPDnsZoneHost -ModuleName CertPilot { }
            $result = Find-CPTlsEndpoint -ZoneName 'leeg.local' -DnsServer 'dc1' -WarningVariable warnings -WarningAction SilentlyContinue
            $result | Should -BeNullOrEmpty
            $warnings | Should -Be 'De zone leeg.local op dc1 heeft geen A-records.'
            Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 0
        }

        It 'vraagt -ZoneName en -DnsServer samen, voor er iets gebeurt' {
            { Find-CPTlsEndpoint -ZoneName 'certpilot.local' } | Should -Throw -ExpectedMessage 'Geef -ZoneName en -DnsServer samen op.'
            { Find-CPTlsEndpoint -ComputerName 'web.local' -DnsServer 'dc1' } | Should -Throw -ExpectedMessage 'Geef -ZoneName en -DnsServer samen op.'
            Should -Invoke Get-CPDnsZoneHost -ModuleName CertPilot -Times 0
            Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 0
        }

        It 'scant een naam met twee A-records op beide adressen' {
            Mock Get-CPDnsZoneHost -ModuleName CertPilot {
                [PSCustomObject]@{ Name = 'web1.certpilot.local'; Address = '10.0.2.15' }
                [PSCustomObject]@{ Name = 'web1.certpilot.local'; Address = '192.168.56.20' }
            }
            $result = @(Find-CPTlsEndpoint -ZoneName 'certpilot.local' -DnsServer 'dc1' -Port 3389 -IncludeFailed)
            ($result | ForEach-Object Address) | Should -Be @('10.0.2.15', '192.168.56.20')
        }

        It 'geeft het adres uit de zone ook als er geen verbinding was' {
            $result = Find-CPTlsEndpoint -ZoneName 'certpilot.local' -DnsServer 'dc1' -Port 8443 -IncludeFailed |
                Where-Object ComputerName -eq 'ok-01.certpilot.local'
            $result.Status | Should -Be 'Geen verbinding'
            $result.Address | Should -Be '192.168.56.20'
        }

        It 'toont RDP een keer per adres, met de naam uit het certificaat' {
            Mock Get-CPDnsZoneHost -ModuleName CertPilot {
                [PSCustomObject]@{ Name = 'kritiek-01.certpilot.local'; Address = '192.168.56.20' }
                [PSCustomObject]@{ Name = 'ok-01.certpilot.local'; Address = '192.168.56.20' }
                [PSCustomObject]@{ Name = 'web1.certpilot.local'; Address = '192.168.56.20' }
                [PSCustomObject]@{ Name = 'web2.certpilot.local'; Address = '192.168.56.21' }
            }
            # RDP toont per adres een certificaat, welke naam er ook meekomt; 443 per naam.
            Mock Invoke-CPTlsScan -ModuleName CertPilot {
                foreach ($item in $Target) {
                    $owner = if ($item.Port -eq 3389) { if ($item.Address -eq '192.168.56.20') { 'WEB1.certpilot.local' } else { 'web2.certpilot.local' } } else { $item.ComputerName }
                    [PSCustomObject]@{
                        ComputerName = $item.ComputerName; Address = $item.Address; Port = $item.Port; Connected = $true
                        Subject = "CN=$owner"; Issuer = 'CN=Lab CA'; DnsNames = [string[]]@($owner)
                        Thumbprint = if ($item.Port -eq 3389) { $item.Address.Replace('.', '').PadRight(40, 'A') } else { 'CD' * 20 }
                        NotAfter = (Get-Date).AddDays(60); SelfSigned = $false; Protocol = 'Tls13'; Problem = $null
                    }
                }
            }
            $result = @(Find-CPTlsEndpoint -ZoneName 'certpilot.local' -DnsServer 'dc1' -Port 443, 3389)
            $rdp = @($result | Where-Object Port -eq 3389)
            ($rdp | ForEach-Object { '{0}@{1}' -f $_.ComputerName, $_.Address }) | Should -Be @('web1.certpilot.local@192.168.56.20', 'web2.certpilot.local@192.168.56.21')
            @($result | Where-Object Port -eq 443) | Should -HaveCount 4
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -like 'Netwerkscan klaar: 6 certificaat*' }
        }

        It 'laat een fout bij het lezen van de zone door' {
            Mock Get-CPDnsZoneHost -ModuleName CertPilot { throw 'De zone certpilot.local kon niet gelezen worden op dc1: Access is denied' }
            { Find-CPTlsEndpoint -ZoneName 'certpilot.local' -DnsServer 'dc1' } | Should -Throw -ExpectedMessage '*Access is denied'
            Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 0
        }
    }

    Context 'het blok Discovery uit de configuratie' {
        BeforeEach {
            Mock Import-CPConfiguration -ModuleName CertPilot {
                [PSCustomObject]@{
                    Path = $Path; Servers = @('192.168.56.20'); CriticalDays = 7; WarningDays = 16
                    Discovery = [PSCustomObject]@{ ZoneName = 'certpilot.local'; DnsServer = '192.168.56.10'; Subnet = [string[]]@('192.168.56.20/32'); Port = [int[]]@(443, 3389) }
                }
            }
            Mock Get-CPDnsZoneHost -ModuleName CertPilot { [PSCustomObject]@{ Name = 'ok-01.certpilot.local'; Address = '192.168.56.20' } }
        }

        It 'scant de zone, het bereik en de poorten uit de configuratie als er geen bron is' {
            $credential = New-Object System.Management.Automation.PSCredential ('CERTPILOT\Administrator', (ConvertTo-SecureString 'x' -AsPlainText -Force))
            $null = Find-CPTlsEndpoint -ConfigurationPath 'TestDrive:\x.psd1' -Credential $credential
            Should -Invoke Get-CPDnsZoneHost -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $ZoneName -eq 'certpilot.local' -and $DnsServer -eq '192.168.56.10' -and $Credential.UserName -eq 'CERTPILOT\Administrator'
            }
            Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                ($Target | ForEach-Object { '{0}:{1}' -f $_.ComputerName, $_.Port }) -join ',' -eq 'ok-01.certpilot.local:443,ok-01.certpilot.local:3389,192.168.56.20:443,192.168.56.20:3389'
            }
        }

        It 'laat -Port voorgaan op de poorten uit de configuratie' {
            $null = Find-CPTlsEndpoint -ConfigurationPath 'TestDrive:\x.psd1' -Port 8443
            Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { (@($Target.Port | Sort-Object -Unique) -join ',') -eq '8443' }
        }

        It 'negeert het blok als er een bron opgegeven is' {
            $null = Find-CPTlsEndpoint -ComputerName 'web.local' -ConfigurationPath 'TestDrive:\x.psd1'
            Should -Invoke Get-CPDnsZoneHost -ModuleName CertPilot -Times 0
            Should -Invoke Invoke-CPTlsScan -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { ($Target.ComputerName -join ',') -eq 'web.local' }
        }

        It 'negeert het blok bij invoer uit de pipeline' {
            $null = 'web.local' | Find-CPTlsEndpoint -ConfigurationPath 'TestDrive:\x.psd1'
            Should -Invoke Get-CPDnsZoneHost -ModuleName CertPilot -Times 0
        }
    }

    Context 'InConfiguration' {
        BeforeEach {
            Mock Import-CPConfiguration -ModuleName CertPilot {
                [PSCustomObject]@{ Path = $Path; Servers = @('192.168.56.20', 'oud.local'); CriticalDays = 7; WarningDays = 16 }
            }
        }

        It 'vergelijkt op IP-adres: een site op een server uit Servers telt mee' {
            $result = Find-CPTlsEndpoint -ComputerName 'kritiek-01.certpilot.local' -ConfigurationPath 'TestDrive:\x.psd1'
            $result.InConfiguration | Should -BeTrue
        }

        It 'vergelijkt op naam, ook zonder verbinding' {
            $result = Find-CPTlsEndpoint -ComputerName 'OUD.local' -Port 8443 -IncludeFailed -ConfigurationPath 'TestDrive:\x.psd1'
            $result.Address | Should -BeNullOrEmpty
            $result.InConfiguration | Should -BeTrue
        }

        It 'vergelijkt met het adres uit de zone, ook zonder verbinding' {
            Mock Get-CPDnsZoneHost -ModuleName CertPilot { [PSCustomObject]@{ Name = 'WEB1.certpilot.local'; Address = '192.168.56.20' } }
            $result = Find-CPTlsEndpoint -ZoneName 'certpilot.local' -DnsServer 'dc1' -Port 8443 -IncludeFailed -ConfigurationPath 'TestDrive:\x.psd1'
            $result.Status | Should -Be 'Geen verbinding'
            $result.InConfiguration | Should -BeTrue
        }

        It 'telt een samengevoegde RDP-rij mee als een van de namen in Servers staat' {
            Mock Get-CPDnsZoneHost -ModuleName CertPilot {
                [PSCustomObject]@{ Name = 'oud.local'; Address = '192.168.56.30' }
                [PSCustomObject]@{ Name = 'zz.local'; Address = '192.168.56.30' }
            }
            Mock Invoke-CPTlsScan -ModuleName CertPilot {
                foreach ($item in $Target) {
                    [PSCustomObject]@{
                        ComputerName = $item.ComputerName; Address = $item.Address; Port = $item.Port; Connected = $true
                        Subject = 'CN=zz.local'; Issuer = 'CN=zz.local'; DnsNames = [string[]]@('zz.local'); Thumbprint = 'EF' * 20
                        NotAfter = (Get-Date).AddDays(60); SelfSigned = $true; Protocol = 'Tls12'; Problem = $null
                    }
                }
            }
            $result = @(Find-CPTlsEndpoint -ZoneName 'certpilot.local' -DnsServer 'dc1' -Port 3389 -ConfigurationPath 'TestDrive:\x.psd1')
            $result | Should -HaveCount 1
            $result[0].ComputerName | Should -Be 'zz.local'
            $result[0].InConfiguration | Should -BeTrue
        }

        It 'geeft False voor een server die niet in Servers staat' {
            $result = @(Find-CPTlsEndpoint -ComputerName '192.168.56.30' -Port 3389 -IncludeFailed -ConfigurationPath 'TestDrive:\x.psd1')
            $result[0].InConfiguration | Should -BeFalse
        }

        It 'neemt de standaardconfiguratie als die bestaat' {
            Mock Test-Path -ModuleName CertPilot -ParameterFilter { $LiteralPath -like '*Config\CertPilot.psd1' } { $true }
            (Find-CPTlsEndpoint -ComputerName '192.168.56.20').InConfiguration | Should -BeTrue
            Should -Invoke Import-CPConfiguration -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Path -like '*Config\CertPilot.psd1' }
        }

        It 'laat InConfiguration leeg zonder configuratie' {
            $result = Find-CPTlsEndpoint -ComputerName '192.168.56.20'
            $result.InConfiguration | Should -BeNullOrEmpty
            Should -Invoke Import-CPConfiguration -ModuleName CertPilot -Times 0
        }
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
