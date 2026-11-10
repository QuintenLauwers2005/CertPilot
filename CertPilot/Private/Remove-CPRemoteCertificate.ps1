function Remove-CPRemoteCertificate {
    <#
    .SYNOPSIS
        Verwijdert een certificaat uit LocalMachine\My op een Windows-server.
    .DESCRIPTION
        Controleert niet of een binding het nog gebruikt: dat doet de aanroeper met
        de Get-functie van de target, want alleen die weet welke bindings er zijn.

        Geeft $true als het certificaat er stond en verwijderd is, en $false als
        het er al niet meer stond.
    .PARAMETER Session
        Een PSSession naar de server.
    .PARAMETER Thumbprint
        Het certificaat dat weg moet.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object]$Session,

        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9A-Fa-f]{40}$')]
        [string]$Thumbprint
    )

    # Draait op de server, dus alleen syntax voor Windows PowerShell 5.1.
    $scriptBlock = {
        # CertPilot:remove
        param($thumbprint)
        $ErrorActionPreference = 'Stop'
        $path = 'Cert:\LocalMachine\My\' + $thumbprint
        if (-not (Test-Path -LiteralPath $path)) {
            return $false
        }
        # -DeleteKey: ook de privesleutel weg, anders blijft die als los bestand achter.
        Remove-Item -LiteralPath $path -DeleteKey -Force
        $true
    }

    $target = $Thumbprint.ToUpperInvariant()
    if (-not $PSCmdlet.ShouldProcess(('{0} op {1}' -f $target, $Session.ComputerName), 'Certificaat verwijderen')) {
        return $false
    }
    [bool](Invoke-Command -Session $Session -ScriptBlock $scriptBlock -ArgumentList $target -ErrorAction Stop)
}
