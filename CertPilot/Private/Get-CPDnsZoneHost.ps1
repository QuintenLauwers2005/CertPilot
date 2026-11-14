function Get-CPDnsZoneHost {
    <#
    .SYNOPSIS
        Geeft de A-records van een zone op een Windows DNS-server: naam en IP-adres.
    .DESCRIPTION
        Voert Get-DnsServerResourceRecord uit op de DNS-server zelf, via Invoke-Command,
        zoals de functies voor DNS-01. Zo is op de beheer-pc geen RSAT nodig.

        Geeft per record een object met Name (de volledige naam) en Address, elke
        combinatie een keer en gesorteerd. Een naam met twee A-records geeft dus twee
        objecten. Het record @ wordt de naam van de zone zelf. Een wildcardrecord (*)
        wordt overgeslagen: dat is geen naam die je kan aanspreken.

        Het adres komt uit de zone zelf. Zo hangt een scan niet af van hoe de beheer-pc
        namen opzoekt: die kent de namen van het labo misschien niet.
    .PARAMETER ZoneName
        De zone, bijvoorbeeld certpilot.local.
    .PARAMETER DnsServer
        De Windows DNS-server, bijvoorbeeld 192.168.56.10.
    .PARAMETER Credential
        Een account dat de zone mag lezen.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ZoneName,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$DnsServer,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty
    )

    # Draait op de DNS-server, dus alleen syntax voor Windows PowerShell 5.1.
    $scriptBlock = {
        # CertPilot:zonehosts
        param($zone)
        $ErrorActionPreference = 'Stop'
        Get-DnsServerResourceRecord -ZoneName $zone -RRType A | ForEach-Object {
            New-Object -TypeName PSObject -Property @{
                HostName = [string]$_.HostName
                Address  = [string]$_.RecordData.IPv4Address.IPAddressToString
            }
        }
    }

    $invokeParameters = @{
        ComputerName = $DnsServer
        ScriptBlock  = $scriptBlock
        ArgumentList = @($ZoneName)
        ErrorAction  = 'Stop'
    }
    if ($Credential -ne [System.Management.Automation.PSCredential]::Empty) {
        $invokeParameters.Credential = $Credential
    }

    try {
        $records = @(Invoke-Command @invokeParameters)
    }
    catch {
        $message = 'De zone {0} kon niet gelezen worden op {1}: {2}' -f $ZoneName, $DnsServer, $_.Exception.Message
        Write-CPLog -Level Error -Message $message
        throw $message
    }

    $zone = $ZoneName.TrimEnd('.')
    $seen = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([System.StringComparer]::OrdinalIgnoreCase)
    $hosts = foreach ($record in $records) {
        $hostName = [string]$record.HostName
        if (-not $hostName -or $hostName -eq '*' -or $hostName.StartsWith('*.')) {
            continue
        }
        $name = if ($hostName -eq '@') { $zone } else { '{0}.{1}' -f $hostName, $zone }
        if ($seen.Add(('{0}|{1}' -f $name, $record.Address))) {
            [PSCustomObject]@{ Name = $name; Address = [string]$record.Address }
        }
    }
    $sorted = @($hosts | Sort-Object -Property Name, Address)
    $nameCount = @($sorted.Name | Sort-Object -Unique).Count
    Write-CPLog -Message ('Zone {0} gelezen op {1}: {2} naam/namen, {3} A-record(s).' -f $zone, $DnsServer, $nameCount, $sorted.Count)
    foreach ($item in $sorted) {
        [PSCustomObject]$item
    }
}
