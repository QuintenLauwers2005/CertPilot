function Get-CPDnsNodeName {
    <#
    .SYNOPSIS
        Geeft de naam van een DNS-record binnen zijn zone.
    .DESCRIPTION
        Windows DNS wil de naam van een record zonder de zone erachter. Van
        _acme-challenge.web1.certpilot.local in de zone certpilot.local wordt dat
        _acme-challenge.web1. Voor de zone zelf geeft de functie '@'.

        Een naam die niet onder de zone valt, geeft een fout. Zo kan CertPilot nooit
        per ongeluk een record in een andere zone aanmaken.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$RecordName,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ZoneName
    )

    # Een punt op het einde (volledig gekwalificeerd) maakt voor DNS geen verschil.
    $record = $RecordName.TrimEnd('.')
    $zone = $ZoneName.TrimEnd('.')

    if ($record -ieq $zone) {
        return '@'
    }

    $suffix = '.' + $zone
    if (-not $record.EndsWith($suffix, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw [System.ArgumentException]::new(
            ('{0} valt niet onder de zone {1}.' -f $RecordName, $ZoneName)
        )
    }

    $record.Substring(0, $record.Length - $suffix.Length)
}
