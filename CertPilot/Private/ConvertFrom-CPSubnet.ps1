function ConvertFrom-CPSubnet {
    <#
    .SYNOPSIS
        Zet een IPv4-bereik in CIDR-notatie om naar de afzonderlijke adressen.
    .DESCRIPTION
        Geeft de hostadressen van het bereik terug, als tekst en in volgorde. Bij /30
        en kleiner vallen het netwerkadres en het broadcastadres weg; /31 en /32
        hebben die niet. Een adres dat niet het begin van het bereik is, zoals
        192.168.56.20/24, telt als het bereik waarin het ligt.

        Een bereik groter dan /MinimumPrefixLength wordt geweigerd, zodat een tikfout
        als /8 geen scan van miljoenen adressen start.
    .PARAMETER Subnet
        Het bereik, bijvoorbeeld 192.168.56.0/24.
    .PARAMETER MinimumPrefixLength
        Het grootste toegelaten bereik. Standaard 22 (1024 adressen).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Subnet,

        [ValidateRange(0, 32)]
        [int]$MinimumPrefixLength = 22
    )

    $address = $null
    if ($Subnet -notmatch '^(\d{1,3}(?:\.\d{1,3}){3})/(\d{1,2})$' -or
        -not [System.Net.IPAddress]::TryParse($Matches[1], [ref]$address) -or
        [int]$Matches[2] -gt 32) {
        throw [System.ArgumentException]::new(('Ongeldig bereik "{0}". Gebruik een IPv4-bereik zoals 192.168.56.0/24.' -f $Subnet))
    }
    $prefix = [int]$Matches[2]

    if ($prefix -lt $MinimumPrefixLength) {
        throw [System.ArgumentException]::new(('Het bereik {0} is te groot ({1} adressen). Het grootste toegelaten bereik is /{2} ({3} adressen).' -f
                $Subnet, [math]::Pow(2, 32 - $prefix), $MinimumPrefixLength, [math]::Pow(2, 32 - $MinimumPrefixLength)))
    }

    # Rekenen met een getal: de bytes staan in netwerkvolgorde, dus eerst omdraaien.
    $bytes = $address.GetAddressBytes()
    [array]::Reverse($bytes)
    $value = [uint64][System.BitConverter]::ToUInt32($bytes, 0)
    $size = [uint64][math]::Pow(2, 32 - $prefix)
    $network = $value - ($value % $size)

    if ($prefix -le 30) {
        $first = $network + 1
        $last = $network + $size - 2
    }
    else {
        $first = $network
        $last = $network + $size - 1
    }

    for ($current = $first; $current -le $last; $current++) {
        $out = [System.BitConverter]::GetBytes([uint32]$current)
        [array]::Reverse($out)
        ([System.Net.IPAddress]::new($out)).ToString()
    }
}
