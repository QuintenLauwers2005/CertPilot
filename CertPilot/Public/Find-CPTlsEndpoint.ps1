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

        De adressen komen uit -ComputerName (namen of IP-adressen) en uit -Subnet
        (IPv4-bereiken). Een naam wordt als SNI meegestuurd, zodat een site met een
        SNI-binding het juiste certificaat toont. Een IP-adres stuurt geen SNI: de
        server kiest dan zelf, en een server met alleen SNI-bindings toont niets.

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
        Een configuratiebestand voor de drempels. Standaard Config\CertPilot.psd1 in de module.

    .EXAMPLE
        Find-CPTlsEndpoint -Subnet 192.168.56.0/24 -Port 443, 3389

        Zoekt in het labonetwerk naar HTTPS en RDP, en toont welke certificaten er gebruikt worden.

    .EXAMPLE
        Find-CPTlsEndpoint -ComputerName kritiek-01.certpilot.local, ok-01.certpilot.local

        Leest het certificaat van twee sites, met hun naam als SNI.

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
        $thresholds = Get-CPExpiryThreshold -BoundParameters $PSBoundParameters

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
        if ($names.Count -eq 0 -and $uniqueAddresses.Count -eq 0) {
            if ($MyInvocation.ExpectingInput) {
                Write-Warning 'Geen namen ontvangen via de pipeline; er is niets gescand.'
                return
            }
            throw 'Geef -ComputerName of -Subnet op.'
        }

        # Een naam die ook in een bereik zit, maar een keer: de naam wint, want die stuurt SNI mee.
        $hosts = @(@($names | Sort-Object -Unique) + @($uniqueAddresses | Where-Object { $_ -notin $names }))
        $ports = @($Port | Sort-Object -Unique)
        $targets = foreach ($hostName in $hosts) {
            foreach ($number in $ports) {
                [PSCustomObject]@{ ComputerName = $hostName; Port = $number }
            }
        }

        $sources = @(
            if ($names.Count) { '{0} naam/namen' -f @($names | Sort-Object -Unique).Count }
            if ($Subnet) { 'bereik {0}' -f ($Subnet -join ', ') }
        )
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
                PSTypeName    = 'CertPilot.TlsEndpoint'
                ComputerName  = $result.ComputerName
                Port          = $result.Port
                Subject       = $result.Subject
                DnsNames      = [string[]]@($result.DnsNames)
                Issuer        = $result.Issuer
                SelfSigned    = $result.SelfSigned
                Thumbprint    = $result.Thumbprint
                NotAfter      = $result.NotAfter
                DaysRemaining = $daysRemaining
                Status        = $status
                Protocol      = $result.Protocol
                Problem       = $result.Problem
            }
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
