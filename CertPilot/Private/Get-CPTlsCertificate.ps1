function Get-CPTlsCertificate {
    <#
    .SYNOPSIS
        Leest het certificaat dat een server aanbiedt op een TCP-poort, zoals een client het ziet.
    .DESCRIPTION
        Maakt een TCP-verbinding en een TLS-handshake, met ServerName als SNI. Er is
        geen remoting en geen account voor nodig. Het certificaat hoeft niet vertrouwd
        te zijn: er wordt alleen gelezen, en er wordt niets verstuurd na de handshake.

        Geeft altijd een object terug. Connected zegt of de TCP-verbinding lukte, en
        Address naar welk IP-adres ze ging (bij een naam zonder -Address: het adres
        dat de pc in DNS vond);
        Thumbprint is leeg als er geen certificaat gelezen kon worden, en Problem zegt
        dan waarom.

        Deze functie draait ook in de parallelle runspaces van Invoke-CPTlsScan. Ze mag
        daarom geen andere functies van CertPilot gebruiken.
    .PARAMETER ComputerName
        Een naam of een IP-adres.
    .PARAMETER Address
        Verbind met dit IP-adres, in plaats van ComputerName op te zoeken op de pc.
        ComputerName blijft dan de naam in het resultaat en de standaard voor SNI.
        Zo telt het adres uit een DNS-zone, ook als de pc die naam niet kent.
    .PARAMETER Port
        De TCP-poort. Standaard 443.
    .PARAMETER ServerName
        De naam voor SNI. Standaard ComputerName. Bij een IP-adres stuurt .NET geen SNI,
        en kiest de server zelf welk certificaat het toont.
    .PARAMETER TimeoutMilliseconds
        Hoelang er gewacht wordt op de verbinding, en daarna op de handshake.
    .PARAMETER Rdp
        De poort is Remote Desktop. RDP begint niet meteen met TLS: de client stuurt
        eerst een X.224 Connection Request met een RDP Negotiation Request
        ([MS-RDPBCGR] 2.2.1.1), en pas na het antwoord van de server volgt de
        TLS-handshake. De aanvraag vraagt TLS en CredSSP (NLA); beide beginnen met
        een TLS-handshake, dus het certificaat is in beide gevallen te lezen.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName,

        [string]$Address,

        [ValidateRange(1, 65535)]
        [int]$Port = 443,

        [string]$ServerName,

        [ValidateRange(100, 60000)]
        [int]$TimeoutMilliseconds = 2000,

        [switch]$Rdp
    )

    if (-not $ServerName) {
        $ServerName = $ComputerName
    }

    $result = [ordered]@{
        ComputerName = $ComputerName
        Port         = $Port
        ServerName   = $ServerName
        Address      = if ($Address) { $Address } else { $null }
        Connected    = $false
        Subject      = $null
        Issuer       = $null
        DnsNames     = [string[]]@()
        Thumbprint   = $null
        NotBefore    = $null
        NotAfter     = $null
        SelfSigned   = $null
        Protocol     = $null
        Problem      = $null
    }

    $client = $null
    $ssl = $null
    try {
        $client = [System.Net.Sockets.TcpClient]::new()
        $connected = $false
        try {
            $connectTo = if ($Address) { $Address } else { $ComputerName }
            $connected = $client.ConnectAsync($connectTo, $Port).Wait($TimeoutMilliseconds)
            if (-not $connected) {
                $result.Problem = 'Geen antwoord binnen {0} ms' -f $TimeoutMilliseconds
            }
        }
        catch {
            $result.Problem = 'Geen verbinding: {0}' -f $_.Exception.GetBaseException().Message
        }

        $authenticated = $false
        if ($connected) {
            $result.Connected = $true
            $remote = $client.Client.RemoteEndPoint.Address
            if ($remote.IsIPv4MappedToIPv6) {
                $remote = $remote.MapToIPv4()
            }
            $result.Address = $remote.ToString()
            $stream = $client.GetStream()
            $stream.ReadTimeout = $TimeoutMilliseconds
            $stream.WriteTimeout = $TimeoutMilliseconds

            $negotiated = $true
            if ($Rdp) {
                $negotiated = $false
                try {
                    # TPKT (4 bytes), X.224 Connection Request (7 bytes) en RDP_NEG_REQ
                    # (8 bytes) met requestedProtocols = PROTOCOL_SSL (1) + PROTOCOL_HYBRID (2).
                    [byte[]]$request = 0x03, 0x00, 0x00, 0x13, 0x0E, 0xE0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x08, 0x00, 0x03, 0x00, 0x00, 0x00
                    $stream.Write($request, 0, $request.Length)

                    # Het antwoord: eerst de TPKT-kop met de lengte, dan de rest.
                    $response = [byte[]]::new(19)
                    $received = 0
                    $expected = 4
                    while ($received -lt $expected) {
                        $count = $stream.Read($response, $received, $expected - $received)
                        if ($count -eq 0) {
                            throw 'de server sloot de verbinding'
                        }
                        $received += $count
                        if ($received -eq 4 -and $expected -eq 4) {
                            if ($response[0] -ne 3) {
                                throw 'het antwoord is geen RDP'
                            }
                            $expected = $response[2] * 256 + $response[3]
                            if ($expected -lt 11 -or $expected -gt 19) {
                                throw 'het antwoord is geen RDP'
                            }
                        }
                    }
                    if (($response[5] -band 0xF0) -ne 0xD0) {
                        throw 'het antwoord is geen RDP'
                    }
                    # Zonder RDP_NEG_RSP kent de server alleen de oude RDP-beveiliging, zonder TLS.
                    if ($expected -lt 19 -or ($response[11] -eq 0x02 -and [System.BitConverter]::ToUInt32($response, 15) -eq 0)) {
                        throw 'de server gebruikt de oude RDP-beveiliging, zonder TLS'
                    }
                    if ($response[11] -eq 0x03) {
                        throw ('de server weigert TLS en NLA (code {0})' -f $response[15])
                    }
                    if ($response[11] -ne 0x02) {
                        throw 'het antwoord is geen RDP'
                    }
                    $negotiated = $true
                }
                catch {
                    $result.Problem = 'Geen TLS: RDP: {0}' -f $_.Exception.GetBaseException().Message
                }
            }

            if ($negotiated) {
                # Alleen lezen: of het certificaat vertrouwd is, beoordeelt CertPilot zelf niet.
                $accept = [System.Net.Security.RemoteCertificateValidationCallback] { $true }
                $ssl = [System.Net.Security.SslStream]::new($stream, $false, $accept)
                try {
                    $ssl.AuthenticateAsClient($ServerName)
                    $authenticated = $true
                }
                catch {
                    $result.Problem = 'Geen TLS: {0}' -f $_.Exception.GetBaseException().Message
                }
            }
        }

        if ($authenticated) {
            $certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($ssl.RemoteCertificate)
            $result.Protocol = [string]$ssl.SslProtocol
            $result.Subject = $certificate.Subject
            $result.Issuer = $certificate.Issuer
            $result.Thumbprint = $certificate.Thumbprint
            $result.NotBefore = $certificate.NotBefore
            $result.NotAfter = $certificate.NotAfter
            $result.SelfSigned = $certificate.Subject -eq $certificate.Issuer

            # De DNS-namen uit Subject Alternative Name. DnsNameList bestaat alleen als de
            # module Microsoft.PowerShell.Security geladen is, en dat is in een parallelle
            # runspace niet zeker. Daarom zelf lezen: elke dNSName is tag [2] (RFC 5280).
            $names = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $extension = $certificate.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.17' } | Select-Object -First 1
            if ($extension) {
                try {
                    $dnsTag = [System.Formats.Asn1.Asn1Tag]::new([System.Formats.Asn1.TagClass]::ContextSpecific, 2)
                    $reader = [System.Formats.Asn1.AsnReader]::new($extension.RawData, [System.Formats.Asn1.AsnEncodingRules]::DER)
                    $sequence = $reader.ReadSequence()
                    while ($sequence.HasData) {
                        if ($sequence.PeekTag().HasSameClassAndValue($dnsTag)) {
                            $names.Add($sequence.ReadCharacterString([System.Formats.Asn1.UniversalTagNumber]::IA5String, $dnsTag))
                        }
                        else {
                            $null = $sequence.ReadEncodedValue()
                        }
                    }
                }
                catch {
                    $result.Problem = 'Subject Alternative Name kon niet gelezen worden: {0}' -f $_.Exception.Message
                }
            }
            if ($names.Count -eq 0) {
                # Zonder SAN telt de CN, zoals bij oudere certificaten.
                $commonName = $certificate.GetNameInfo([System.Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false)
                if ($commonName) {
                    $names.Add($commonName)
                }
            }
            $result.DnsNames = [string[]]$names.ToArray()
        }
    }
    finally {
        if ($ssl) { $ssl.Dispose() }
        if ($client) { $client.Dispose() }
    }
    [PSCustomObject]$result
}
