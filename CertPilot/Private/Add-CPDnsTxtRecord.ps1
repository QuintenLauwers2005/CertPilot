function Add-CPDnsTxtRecord {
    <#
    .SYNOPSIS
        Maakt een TXT-record aan op een Windows DNS-server, voor DNS-01.
    .DESCRIPTION
        Voert Add-DnsServerResourceRecord uit op de DNS-server zelf, via
        Invoke-Command. Zo is op de beheer-pc geen RSAT nodig.

        Bestaat het record al met dezelfde waarde, dan gebeurt er niets. Twee keer
        uitvoeren geeft dus geen fout. Het record krijgt een TTL van 10 seconden,
        zodat een oude waarde niet lang in een cache blijft hangen.

        De waarde zelf komt niet in het logbestand.
    .PARAMETER RecordName
        De volledige naam, bijvoorbeeld _acme-challenge.web1.certpilot.local.
    .PARAMETER Value
        De waarde van het TXT-record.
    .PARAMETER ZoneName
        De zone op de DNS-server, bijvoorbeeld certpilot.local.
    .PARAMETER DnsServer
        De Windows DNS-server, bijvoorbeeld 192.168.56.10.
    .PARAMETER Credential
        Een account dat records mag aanmaken in de zone.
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

        $existing = @(Get-DnsServerResourceRecord -ZoneName $zone -Name $node -RRType Txt -ErrorAction SilentlyContinue |
                Where-Object { $_.RecordData.DescriptiveText -eq $text })
        if ($existing.Count -gt 0) {
            return 'Bestond al'
        }
        Add-DnsServerResourceRecord -ZoneName $zone -Txt -Name $node -DescriptiveText $text -TimeToLive (New-TimeSpan -Seconds 10)
        'Aangemaakt'
    }

    if (-not $PSCmdlet.ShouldProcess(('{0} op {1}' -f $RecordName, $DnsServer), 'TXT-record aanmaken')) {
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
        $result = Invoke-Command @invokeParameters
    }
    catch {
        $message = 'TXT-record {0} kon niet aangemaakt worden op {1}: {2}' -f $RecordName, $DnsServer, $_.Exception.Message
        Write-CPLog -Level Error -Message $message
        throw $message
    }

    Write-CPLog -Level Info -Message ('TXT-record {0} op {1}: {2}' -f $RecordName, $DnsServer, ($result | Select-Object -Last 1))
}
