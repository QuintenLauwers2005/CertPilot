function Get-CPUnreachableServer {
    <#
    .SYNOPSIS
        Haalt uit de waarschuwingen van de inventaris de servers die niet bereikt werden.

    .DESCRIPTION
        Get-CPRemoteCertificateData stopt niet als een server faalt: de andere servers
        gaan door, en de mislukte server wordt gemeld met de waarschuwing
        "Server <naam> mislukt: <reden>". Deze functie zoekt die waarschuwingen op,
        zodat Invoke-CPAutoRenewal ze kan tellen en melden. Andere waarschuwingen,
        zoals IIS-bindings die niet gelezen konden worden, worden genegeerd.

        Een test in Invoke-CPAutoRenewal.Tests.ps1 laat Get-CPRemoteCertificateData echt
        falen, zodat een andere tekst van de waarschuwing meteen opvalt.

    .PARAMETER Warning
        De waarschuwingen, zoals -WarningVariable ze verzamelt (WarningRecord of tekst).

    .OUTPUTS
        PSCustomObject met ComputerName en Reason, een per server.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$Warning
    )

    $seen = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($item in @($Warning | Where-Object { $null -ne $_ })) {
        $text = if ($item -is [System.Management.Automation.WarningRecord]) { $item.Message } else { [string]$item }
        if ($text -match '^Server (?<Server>\S+) mislukt: (?<Reason>.*)$' -and $seen.Add($Matches.Server)) {
            [PSCustomObject]@{
                ComputerName = $Matches.Server
                Reason       = $Matches.Reason
            }
        }
    }
}
