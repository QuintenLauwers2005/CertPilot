function Find-CPTlsEndpoint {
    <#
    .SYNOPSIS
        Zoekt in het netwerk welke TLS-certificaten er aangeboden worden, zonder remoting.

    .DESCRIPTION
        Maakt naar elk adres en elke poort een TLS-verbinding, zoals een browser, en
        leest het certificaat dat de server toont. Er is geen account en geen
        PowerShell remoting voor nodig. Zo vind je ook certificaten op servers die niet
        in Servers van de configuratie staan, op andere poorten (zoals RDP op 3389), of
        op toestellen zonder Windows.

        De adressen komen uit -ComputerName (namen of IP-adressen), uit -Subnet
        (IPv4-bereiken) en uit -ZoneName (alle A-records van een DNS-zone). Een naam
        wordt als SNI meegestuurd, zodat een site met een SNI-binding het juiste
        certificaat toont. Een IP-adres stuurt geen SNI: de server kiest dan zelf, en
        een server met alleen SNI-bindings toont niets. Wil je de sites van zo'n server
        vinden, gebruik dan -ZoneName.

        RDP (poort 3389) kent geen SNI en toont op een adres altijd hetzelfde
        certificaat. Wijzen meerdere namen naar dat adres, dan volgt er een rij per
        adres, met bij voorkeur de naam die in het certificaat staat.

        Zonder -ComputerName, -Subnet, -ZoneName en pipeline-invoer komen de bronnen
        (en de poorten, als -Port ontbreekt) uit het blok Discovery in de configuratie.

        Elk resultaat zegt met InConfiguration of de server in Servers van de
        configuratie staat, op naam of op IP-adres. Zo zie je meteen welke
        certificaten CertPilot nu niet beheert. Zonder configuratie is InConfiguration leeg.

        Eerst worden alle TCP-verbindingen tegelijk gestart; alleen de eindpunten die
        antwoorden, krijgen daarna een TLS-handshake. Een bereik met veel lege adressen
        kost zo maar enkele keren de timeout. Per eindpunt met een certificaat volgt
        een object van het type CertPilot.TlsEndpoint, met DaysRemaining en Status zoals
        in Test-CPCertificateExpiry. Een gesloten poort of een adres dat niet antwoordt,
        levert niets op, tenzij met -IncludeFailed.

        Scan alleen een netwerk dat je zelf beheert, of waarvoor je toestemming hebt.

    .PARAMETER ComputerName
        Namen of IP-adressen. Aanvaardt ook pipeline-invoer, en objecten met een
        eigenschap Name of DNSHostName, zoals die van Get-ADComputer.

    .PARAMETER Subnet
        Een of meer IPv4-bereiken, zoals 192.168.56.0/24. Samen hoogstens 1024
        adressen (bijvoorbeeld een /22 of vier keer /24).

    .PARAMETER ZoneName
        Een DNS-zone, zoals certpilot.local. Elk A-record wordt gescand: CertPilot
        verbindt met het adres uit de zone en stuurt de naam als SNI. De beheer-pc hoeft
        de namen dus niet zelf te kennen. Vraagt ook -DnsServer.

    .PARAMETER DnsServer
        De Windows DNS-server voor -ZoneName. De zone wordt daar gelezen via PowerShell
        remoting; alleen dat deel heeft een account nodig.

    .PARAMETER Credential
        Een account dat de zone mag lezen op de DNS-server. Zonder deze parameter wordt
        het huidige account gebruikt.

    .PARAMETER Port
        De TCP-poorten. Standaard 443.

    .PARAMETER TimeoutMilliseconds
        Hoelang er per eindpunt gewacht wordt op de verbinding, en daarna op de
        handshake. Standaard 2000.

    .PARAMETER ThrottleLimit
        Hoeveel verbindingen tegelijk gestart worden, en hoeveel handshakes tegelijk
        lopen. Standaard 256.

    .PARAMETER IncludeFailed
        Toon ook de eindpunten zonder certificaat. Status is dan 'Geen verbinding'
        (poort dicht of geen antwoord) of 'Geen TLS' (de poort is open, maar er kwam
        geen certificaat), en Problem zegt waarom.

    .PARAMETER CriticalDays
        Minder dagen geldig dan dit: Kritiek. Anders uit de configuratie, of 7.

    .PARAMETER WarningDays
        Minder dagen geldig dan dit: Waarschuwing. Anders uit de configuratie, of 30.

    .PARAMETER ConfigurationPath
        Een configuratiebestand, voor de drempels en voor Servers (InConfiguration).
        Standaard Config\CertPilot.psd1 in de module, als dat bestand bestaat.

    .EXAMPLE
        Find-CPTlsEndpoint -Subnet 192.168.56.0/24 -Port 443, 3389

        Zoekt in het labonetwerk naar HTTPS en RDP, en toont welke certificaten er gebruikt worden.

    .EXAMPLE
        Find-CPTlsEndpoint -ComputerName kritiek-01.certpilot.local, ok-01.certpilot.local

        Leest het certificaat van twee sites, met hun naam als SNI.

    .EXAMPLE
        Find-CPTlsEndpoint -ZoneName certpilot.local -DnsServer 192.168.56.10 -Credential $cred

        Scant elke naam uit de zone certpilot.local, zodat ook de sites met een
        SNI-binding gevonden worden.

    .EXAMPLE
        Find-CPTlsEndpoint -ZoneName certpilot.local -DnsServer 192.168.56.10 -Credential $cred |
            Where-Object InConfiguration -eq $false

        Toont de certificaten op servers die niet in Servers van de configuratie staan.

    .EXAMPLE
        Find-CPTlsEndpoint -Credential $cred | Export-CPReport

        Scant wat in het blok Discovery van de configuratie staat, en maakt er een rapport van.

    .EXAMPLE
        Find-CPTlsEndpoint -Subnet 192.168.56.0/24 -Port 3389 | Where-Object SelfSigned

        Toont de servers waarvan RDP een self-signed certificaat gebruikt.

    .EXAMPLE
        Find-CPTlsEndpoint -Subnet 192.168.56.0/24 -IncludeFailed | Where-Object Status -eq 'Geen TLS'

        Toont de adressen waar poort 443 open is, maar zonder certificaat voor een IP-adres.

    .OUTPUTS
        CertPilot.TlsEndpoint

    .NOTES
        Of een certificaat vertrouwd is, wordt niet beoordeeld; SelfSigned kijkt alleen
        of Subject en Issuer gelijk zijn.

        Address is het IP-adres waarmee verbonden werd. Op een lijst van resultaten
        geeft $lijst.Address de ingebouwde methode van een array; gebruik daar
        $lijst | ForEach-Object Address of Select-Object Address.
    #>
    [CmdletBinding()]
    [OutputType('CertPilot.TlsEndpoint')]
    param(
        [Parameter(Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('Name', 'DNSHostName')]
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [ValidateNotNullOrEmpty()]
        [string[]]$Subnet,

        [ValidateNotNullOrEmpty()]
        [string]$ZoneName,

        [ValidateNotNullOrEmpty()]
        [string]$DnsServer,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty,

        [ValidateRange(1, 65535)]
        [int[]]$Port = 443,

        [ValidateRange(100, 60000)]
        [int]$TimeoutMilliseconds = 2000,

        [ValidateRange(1, 1024)]
        [int]$ThrottleLimit = 256,

        [switch]$IncludeFailed,

        [ValidateRange(1, 3650)]
        [int]$CriticalDays,

        [ValidateRange(1, 3650)]
        [int]$WarningDays,

        [ValidateNotNullOrEmpty()]
        [string]$ConfigurationPath
    )

    begin {
        $maximumAddresses = 1024
        $configuration = Get-CPOptionalConfiguration -BoundParameters $PSBoundParameters
        $thresholds = Get-CPExpiryThreshold -BoundParameters $PSBoundParameters -Configuration $configuration

        # Geen enkele bron opgegeven: die uit het blok Discovery van de configuratie.
        $noSource = -not $PSBoundParameters.ContainsKey('ComputerName') -and -not $Subnet -and -not $ZoneName -and
            -not $DnsServer -and -not $MyInvocation.ExpectingInput
        if ($noSource -and $configuration -and $configuration.Discovery) {
            $discovery = $configuration.Discovery
            Write-Verbose ('Bronnen uit het blok Discovery in {0}' -f $configuration.Path)
            if ($discovery.ZoneName) {
                $ZoneName = $discovery.ZoneName
                $DnsServer = $discovery.DnsServer
            }
            if ($discovery.Subnet) {
                $Subnet = $discovery.Subnet
            }
            if (-not $PSBoundParameters.ContainsKey('Port')) {
                $Port = $discovery.Port
            }
        }

        if ([bool]$ZoneName -ne [bool]$DnsServer) {
            throw 'Geef -ZoneName en -DnsServer samen op.'
        }

        # De bereiken eerst uitrekenen: een fout bereik stopt alles voor er iets gescand wordt.
        $addresses = New-Object -TypeName 'System.Collections.Generic.List[string]'
        foreach ($range in $Subnet) {
            foreach ($address in (ConvertFrom-CPSubnet -Subnet $range)) {
                $addresses.Add($address)
            }
        }
        $uniqueAddresses = @($addresses | Select-Object -Unique)
        if ($uniqueAddresses.Count -gt $maximumAddresses) {
            throw ('De bereiken {0} hebben samen {1} adressen. Hoogstens {2} adressen per scan.' -f
                ($Subnet -join ', '), $uniqueAddresses.Count, $maximumAddresses)
        }

        $names = New-Object -TypeName 'System.Collections.Generic.List[string]'
    }

    process {
        # Alleen verzamelen: zo gaan alle namen samen naar de parallelle scan.
        foreach ($name in $ComputerName) {
            $names.Add($name)
        }
    }

    end {
        if ($names.Count -eq 0 -and $uniqueAddresses.Count -eq 0 -and -not $ZoneName) {
            if ($MyInvocation.ExpectingInput) {
                Write-Warning 'Geen namen ontvangen via de pipeline; er is niets gescand.'
                return
            }
            throw 'Geef -ComputerName, -Subnet of -ZoneName op, of zet een blok Discovery in de configuratie.'
        }

        $sources = New-Object -TypeName 'System.Collections.Generic.List[string]'
        if ($names.Count) {
            $sources.Add(('{0} naam/namen' -f @($names | Sort-Object -Unique).Count))
        }
        if ($ZoneName) {
            $zoneParameters = @{ ZoneName = $ZoneName; DnsServer = $DnsServer }
            if ($Credential -ne [System.Management.Automation.PSCredential]::Empty) {
                $zoneParameters.Credential = $Credential
            }
            $zoneHosts = @(Get-CPDnsZoneHost @zoneParameters)
            if ($zoneHosts.Count -eq 0) {
                Write-Warning ('De zone {0} op {1} heeft geen A-records.' -f $ZoneName, $DnsServer)
            }
            $sources.Add(('zone {0} ({1} namen)' -f $ZoneName, @($zoneHosts | ForEach-Object Name | Sort-Object -Unique).Count))
        }
        else {
            $zoneHosts = @()
        }
        if ($Subnet) {
            $sources.Add(('bereik {0}' -f ($Subnet -join ', ')))
        }
        if ($names.Count -eq 0 -and $zoneHosts.Count -eq 0 -and $uniqueAddresses.Count -eq 0) {
            return
        }

        # De servers uit de configuratie, als namen en als IP-adressen, om te vergelijken.
        $known = $null
        if ($configuration) {
            $known = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($server in $configuration.Servers) {
                $null = $known.Add($server)
                try {
                    foreach ($ip in [System.Net.Dns]::GetHostAddresses($server)) {
                        $null = $known.Add($ip.ToString())
                    }
                }
                catch {
                    Write-Verbose ('{0} uit Servers kon niet opgezocht worden: {1}' -f $server, $_.Exception.Message)
                }
            }
        }

        # Wat er gescand wordt, elk een keer:
        #  - een naam uit de zone met het adres uit de zone; een naam die ook bij
        #    -ComputerName staat, gebruikt dat adres ook;
        #  - de andere namen, opgezocht door de pc;
        #  - de adressen uit de bereiken, behalve een adres dat al als naam opgegeven is.
        $zoneNames = @($zoneHosts | ForEach-Object Name)
        # Rond de sortering nog eens @(): zonder namen geeft ze niets, en dat mag geen $null worden.
        $entries = @(@(
            foreach ($record in $zoneHosts) {
                [PSCustomObject]@{ ComputerName = $record.Name; Address = $record.Address }
            }
            foreach ($name in ($names | Sort-Object -Unique)) {
                if ($name -notin $zoneNames) {
                    [PSCustomObject]@{ ComputerName = $name; Address = $null }
                }
            }
        ) | Sort-Object -Property ComputerName, Address)
        $entries = $entries + @(foreach ($address in $uniqueAddresses) {
                if ($address -notin $names) {
                    [PSCustomObject]@{ ComputerName = $address; Address = $null }
                }
            })
        $ports = @($Port | Sort-Object -Unique)
        $targets = foreach ($entry in $entries) {
            foreach ($number in $ports) {
                $target = [PSCustomObject]@{ ComputerName = $entry.ComputerName; Port = $number }
                if ($entry.Address) {
                    $target | Add-Member -NotePropertyName Address -NotePropertyValue $entry.Address
                }
                $target
            }
        }

        Write-CPLog -Message ('Netwerkscan gestart: {0}, poort {1}, {2} eindpunt(en).' -f ($sources -join ' en '), ($ports -join ', '), @($targets).Count)

        $results = @(Invoke-CPTlsScan -Target @($targets) -TimeoutMilliseconds $TimeoutMilliseconds -ThrottleLimit $ThrottleLimit)

        $now = (Get-Date).ToUniversalTime()
        $items = foreach ($result in $results) {
            $status = if ($result.Thumbprint) {
                $daysRemaining = [int][math]::Floor(($result.NotAfter.ToUniversalTime() - $now).TotalDays)
                Get-CPExpiryStatus -DaysRemaining $daysRemaining @thresholds
            }
            elseif ($result.Connected) {
                $daysRemaining = $null
                'Geen TLS'
            }
            else {
                $daysRemaining = $null
                'Geen verbinding'
            }

            [PSCustomObject]@{
                PSTypeName      = 'CertPilot.TlsEndpoint'
                ComputerName    = $result.ComputerName
                Address         = $result.Address
                Port            = $result.Port
                Subject         = $result.Subject
                DnsNames        = [string[]]@($result.DnsNames)
                Issuer          = $result.Issuer
                SelfSigned      = $result.SelfSigned
                Thumbprint      = $result.Thumbprint
                NotAfter        = $result.NotAfter
                DaysRemaining   = $daysRemaining
                Status          = $status
                Protocol        = $result.Protocol
                Problem         = $result.Problem
                InConfiguration = if ($known) { $known.Contains($result.ComputerName) -or ([bool]$result.Address -and $known.Contains($result.Address)) } else { $null }
            }
        }

        # RDP toont op een adres altijd hetzelfde certificaat, welke naam er ook meekomt:
        # een rij per adres. De naam die in het certificaat staat, krijgt voorrang.
        $rdpRows = @($items | Where-Object { $_.Port -eq 3389 -and $_.Address -and $_.Thumbprint })
        if ($rdpRows.Count -gt 1) {
            $otherRows = @($items | Where-Object { -not ($_.Port -eq 3389 -and $_.Address -and $_.Thumbprint) })
            $merged = foreach ($group in ($rdpRows | Group-Object -Property Address, Thumbprint)) {
                $ranked = @($group.Group | Sort-Object -Property @(
                        @{ Expression = { $_.DnsNames -contains $_.ComputerName }; Descending = $true }
                        @{ Expression = { [bool]$_.InConfiguration }; Descending = $true }
                        @{ Expression = 'ComputerName' }
                    ))
                $row = $ranked[0]
                if ($null -ne $row.InConfiguration) {
                    $row.InConfiguration = [bool]@($group.Group | Where-Object { $_.InConfiguration }).Count
                }
                if ($group.Count -gt 1) {
                    Write-Verbose ('RDP op {0}: {1} namen samengevoegd tot {2}' -f $row.Address, $group.Count, $row.ComputerName)
                }
                $row
            }
            $items = $otherRows + @($merged)
        }

        $found = @($items | Where-Object { $_.Thumbprint })
        $noTls = @($items | Where-Object { $_.Status -eq 'Geen TLS' })
        Write-CPLog -Message ('Netwerkscan klaar: {0} certificaat/certificaten gevonden, {1} open poort(en) zonder TLS, {2} zonder verbinding.' -f
            $found.Count, $noTls.Count, (@($items).Count - $found.Count - $noTls.Count))

        # Adressen in numerieke volgorde (192.168.56.9 voor .10), namen erna.
        $sortKey = {
            $ip = $null
            if ([System.Net.IPAddress]::TryParse($_.ComputerName, [ref]$ip)) {
                '0' + (($ip.GetAddressBytes() | ForEach-Object { '{0:D3}' -f $_ }) -join '.')
            }
            else {
                '1' + $_.ComputerName
            }
        }
        $shown = if ($IncludeFailed) { @($items) } else { $found }
        $shown | Sort-Object -Property $sortKey, Port
    }
}
