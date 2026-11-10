function Remove-CPDnsTxtRecord {
    <#
    .SYNOPSIS
        Verwijdert een TXT-record van een Windows DNS-server, na DNS-01.
    .DESCRIPTION
        Verwijdert alleen het record met precies deze waarde. Een andere aanvraag
        voor dezelfde naam die tegelijk loopt, blijft zo ongemoeid.

        Deze functie dient om op te ruimen, vaak in een finally-blok na een fout.
        Daarom gooit ze zelf geen fout: een record dat niet meer bestaat is in orde,
        en een mislukte verwijdering geeft een waarschuwing en een regel in het log.
        Zo verbergt het opruimen nooit de oorspronkelijke fout.
    .PARAMETER RecordName
        De volledige naam, bijvoorbeeld _acme-challenge.web1.certpilot.local.
    .PARAMETER Value
        De waarde van het TXT-record dat weg moet.
    .PARAMETER ZoneName
        De zone op de DNS-server, bijvoorbeeld certpilot.local.
    .PARAMETER DnsServer
        De Windows DNS-server, bijvoorbeeld 192.168.56.10.
    .PARAMETER Credential
        Een account dat records mag verwijderen in de zone.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$RecordName,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Value,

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

    $nodeName = Get-CPDnsNodeName -RecordName $RecordName -ZoneName $ZoneName

    # Draait op de DNS-server, dus alleen syntax voor Windows PowerShell 5.1.
    $scriptBlock = {
        param($zone, $node, $text)
        $ErrorActionPreference = 'Stop'

        $records = @(Get-DnsServerResourceRecord -ZoneName $zone -Name $node -RRType Txt -ErrorAction SilentlyContinue |
                Where-Object { $_.RecordData.DescriptiveText -eq $text })
        foreach ($record in $records) {
            $record | Remove-DnsServerResourceRecord -ZoneName $zone -Force
        }
        $records.Count
    }

    if (-not $PSCmdlet.ShouldProcess(('{0} op {1}' -f $RecordName, $DnsServer), 'TXT-record verwijderen')) {
        return
    }

    $invokeParameters = @{
        ComputerName = $DnsServer
        ScriptBlock  = $scriptBlock
        ArgumentList = $ZoneName, $nodeName, $Value
        ErrorAction  = 'Stop'
    }
    if ($Credential -ne [System.Management.Automation.PSCredential]::Empty) {
        $invokeParameters.Credential = $Credential
    }

    try {
        $removed = Invoke-Command @invokeParameters | Select-Object -Last 1
        Write-CPLog -Level Info -Message ('TXT-record {0} op {1}: {2} verwijderd' -f $RecordName, $DnsServer, $removed)
    }
    catch {
        # TrimEnd: de foutmelding van Windows eindigt vaak al op een punt.
        $message = 'TXT-record {0} kon niet verwijderd worden van {1}: {2}. Verwijder het met de hand.' -f $RecordName, $DnsServer, $_.Exception.Message.TrimEnd('.')
        Write-CPLog -Level Warning -Message $message
        Write-Warning $message
    }
}
