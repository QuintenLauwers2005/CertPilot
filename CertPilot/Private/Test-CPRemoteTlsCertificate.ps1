function Test-CPRemoteTlsCertificate {
    <#
    .SYNOPSIS
        Controleert per binding welk certificaat een client echt te zien krijgt.
    .DESCRIPTION
        Maakt op de server zelf een TLS-verbinding met elke binding, met de hostnaam
        als SNI, zoals een browser doet. Zo telt wat de server aanbiedt, niet wat er
        in de configuratie staat.

        Geeft niets terug als alles klopt. Voor elke binding die een ander
        certificaat toont, of waarop geen verbinding lukt, volgt een object met
        BindingInformation, Seen (de thumbprint die gezien werd) en Problem.
    .PARAMETER Session
        Een PSSession naar de server.
    .PARAMETER Binding
        De bindings om te controleren, met Address, Port, HostName en BindingInformation.
    .PARAMETER Thumbprint
        Het certificaat dat elke binding moet tonen.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object]$Session,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Binding,

        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9A-Fa-f]{40}$')]
        [string]$Thumbprint
    )

    if ($Binding.Count -eq 0) {
        return
    }

    # Draait op de server, dus alleen syntax voor Windows PowerShell 5.1.
    $scriptBlock = {
        # CertPilot:verify
        param($bindings, $expectedThumbprint)
        foreach ($item in $bindings) {
            $address = if ($item.Address -eq '*' -or -not $item.Address) { '127.0.0.1' } else { $item.Address.Trim('[', ']') }
            $sniName = if ($item.HostName) { $item.HostName } else { 'localhost' }
            $seen = $null
            $problem = $null
            $client = $null
            $ssl = $null
            try {
                $client = New-Object System.Net.Sockets.TcpClient
                $client.Connect($address, [int]$item.Port)
                # Alleen de thumbprint lezen; of het certificaat vertrouwd is, telt hier niet.
                $accept = [System.Net.Security.RemoteCertificateValidationCallback] { $true }
                $ssl = New-Object System.Net.Security.SslStream ($client.GetStream(), $false, $accept)
                $ssl.AuthenticateAsClient($sniName)
                $seen = (New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 ($ssl.RemoteCertificate)).Thumbprint
            }
            catch {
                $problem = $_.Exception.Message
            }
            finally {
                if ($ssl) { $ssl.Dispose() }
                if ($client) { $client.Dispose() }
            }
            if ($seen -ne $expectedThumbprint) {
                [PSCustomObject]@{
                    BindingInformation = $item.BindingInformation
                    Seen               = $seen
                    Problem            = $problem
                }
            }
        }
    }

    # Alleen de gegevens die nodig zijn, als eenvoudige objecten door de sessie.
    $plain = @($Binding | Select-Object -Property BindingInformation, Address, Port, HostName)
    Invoke-Command -Session $Session -ScriptBlock $scriptBlock -ArgumentList $plain, $Thumbprint.ToUpperInvariant() -ErrorAction Stop |
        Select-Object -Property BindingInformation, Seen, Problem
}
