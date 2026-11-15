function Invoke-CPTlsScan {
    <#
    .SYNOPSIS
        Leest de certificaten van een lijst eindpunten, in twee fases.
    .DESCRIPTION
        Fase 1: alle TCP-verbindingen van een groep van ThrottleLimit eindpunten worden
        tegelijk gestart met ConnectAsync, en er wordt een keer de timeout gewacht. Zo
        kost een bereik met veel adressen die niet bestaan maar een paar keer de
        timeout. Een runspace per eindpunt bleek te traag: alleen het opstarten kostte
        ongeveer 20 ms per eindpunt.

        Fase 2: alleen de eindpunten die antwoordden, krijgen een TLS-handshake met
        Get-CPTlsCertificate, parallel via ForEach-Object -Parallel. Een runspace kent
        de functies van de module niet; daarom gaat de tekst van Get-CPTlsCertificate
        mee en wordt de functie daar opnieuw aangemaakt.

        Poort 3389 is Remote Desktop: daar gaat eerst de RDP-aanvraag van
        Get-CPTlsCertificate -Rdp, en dan pas de handshake.

        Elk eindpunt geeft een object met dezelfde eigenschappen als Get-CPTlsCertificate.
        De volgorde is die waarin ze klaar zijn, niet die van de invoer.
    .PARAMETER Target
        Objecten met ComputerName, Port en eventueel ServerName en Address (een vast
        IP-adres om mee te verbinden, zie Get-CPTlsCertificate).
    .PARAMETER TimeoutMilliseconds
        Hoelang er gewacht wordt op de verbindingen, en daarna op elke handshake.
    .PARAMETER ThrottleLimit
        Hoeveel verbindingen tegelijk in fase 1, en hoeveel handshakes tegelijk in fase 2.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Target,

        [ValidateRange(100, 60000)]
        [int]$TimeoutMilliseconds = 2000,

        [ValidateRange(1, 1024)]
        [int]$ThrottleLimit = 256
    )

    if ($Target.Count -eq 0) {
        return
    }

    # Fase 1: welke eindpunten aanvaarden een TCP-verbinding?
    $open = New-Object -TypeName 'System.Collections.Generic.List[object]'
    for ($start = 0; $start -lt $Target.Count; $start += $ThrottleLimit) {
        $group = @($Target[$start..([math]::Min($start + $ThrottleLimit, $Target.Count) - 1)])
        $attempts = foreach ($item in $group) {
            $client = [System.Net.Sockets.TcpClient]::new()
            $connectTo = if ($item.Address) { $item.Address } else { $item.ComputerName }
            [PSCustomObject]@{ Target = $item; Client = $client; Task = $client.ConnectAsync($connectTo, [int]$item.Port) }
        }
        try {
            # Alle pogingen lopen al; samen wachten ze hoogstens een keer de timeout.
            $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMilliseconds)
            foreach ($attempt in $attempts) {
                $remaining = [math]::Max(0, [int]($deadline - [DateTime]::UtcNow).TotalMilliseconds)
                $problem = $null
                try {
                    if (-not $attempt.Task.Wait($remaining)) {
                        $problem = 'Geen antwoord binnen {0} ms' -f $TimeoutMilliseconds
                    }
                }
                catch {
                    $problem = 'Geen verbinding: {0}' -f $_.Exception.GetBaseException().Message
                }

                if ($problem) {
                    [PSCustomObject]@{
                        ComputerName = $attempt.Target.ComputerName
                        Port         = [int]$attempt.Target.Port
                        ServerName   = if ($attempt.Target.ServerName) { $attempt.Target.ServerName } else { $attempt.Target.ComputerName }
                        Address      = if ($attempt.Target.Address) { $attempt.Target.Address } else { $null }
                        Connected    = $false
                        Subject      = $null
                        Issuer       = $null
                        DnsNames     = [string[]]@()
                        Thumbprint   = $null
                        NotBefore    = $null
                        NotAfter     = $null
                        SelfSigned   = $null
                        Protocol     = $null
                        Problem      = $problem
                    }
                }
                else {
                    $open.Add($attempt.Target)
                }
            }
        }
        finally {
            foreach ($attempt in $attempts) {
                $attempt.Client.Dispose()
            }
        }
    }

    if ($open.Count -eq 0) {
        return
    }

    # Fase 2: de handshake, alleen voor de open poorten.
    $definition = ${function:Get-CPTlsCertificate}.ToString()
    $open | ForEach-Object -ThrottleLimit $ThrottleLimit -Parallel {
        ${function:Get-CPTlsCertificate} = [scriptblock]::Create($using:definition)
        $parameters = @{
            ComputerName        = $_.ComputerName
            Port                = $_.Port
            TimeoutMilliseconds = $using:TimeoutMilliseconds
        }
        if ($_.ServerName) {
            $parameters.ServerName = $_.ServerName
        }
        if ($_.Address) {
            $parameters.Address = $_.Address
        }
        if ([int]$_.Port -eq 3389) {
            $parameters.Rdp = $true
        }
        Get-CPTlsCertificate @parameters
    }
}
