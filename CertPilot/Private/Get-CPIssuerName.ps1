function Get-CPIssuerName {
    <#
    .SYNOPSIS
        Geeft de uitgever van een certificaat kort: de CN, of Self-signed.
    .DESCRIPTION
        Gebruikt door het dashboard en het venster, zodat beide dezelfde naam tonen.
        Self-signed als uitgever en onderwerp gelijk zijn, anders de CN uit de
        uitgever, anders de volledige uitgever, en Onbekend als die leeg is.
    .PARAMETER Issuer
        De uitgever van het certificaat, bijvoorbeeld 'CN=CertPilot-Lab-AD-CA, DC=certpilot, DC=local'.
    .PARAMETER Subject
        Het onderwerp van het certificaat.
    .EXAMPLE
        Get-CPIssuerName -Issuer 'CN=CertPilot-Lab-AD-CA, DC=certpilot, DC=local' -Subject 'CN=web.certpilot.local'

        Geeft CertPilot-Lab-AD-CA.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Issuer,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$Subject
    )

    if ($Issuer -and $Issuer -eq $Subject) { 'Self-signed' }
    elseif ($Issuer -match 'CN=([^,]+)') { $Matches[1].Trim() }
    elseif ($Issuer) { $Issuer }
    else { 'Onbekend' }
}
