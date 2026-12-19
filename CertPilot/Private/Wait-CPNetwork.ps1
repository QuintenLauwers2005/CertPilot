function Wait-CPNetwork {
    <#
    .SYNOPSIS
        Wacht tot de pc een netwerk heeft, maximaal een aantal seconden.
    .DESCRIPTION
        Voor de geplande taak op een laptop. Een gemiste uitvoering wordt ingehaald zodra
        het kan, en dat is vaak net na het ontwaken uit de slaapstand, of net ervoor. Dan
        is er nog geen netwerk: elke server lijkt onbereikbaar en de melding in Teams
        vertrekt niet. Liever even wachten, en anders duidelijk "geen netwerk" melden.

        Een netwerk telt als er een netwerkkaart verbonden is (niet alleen loopback).
    .PARAMETER TimeoutSeconds
        Hoe lang er maximaal gewacht wordt. Standaard 120.
    .PARAMETER IntervalSeconds
        Hoe vaak er gekeken wordt. Standaard elke 5 seconden.
    .OUTPUTS
        $true als er een netwerk is, $false als er na de wachttijd nog geen is.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [ValidateRange(0, 3600)]
        [int]$TimeoutSeconds = 120,

        [ValidateRange(1, 60)]
        [int]$IntervalSeconds = 5
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $logged = $false
    while (-not (Test-CPNetworkAvailable)) {
        if ((Get-Date) -ge $deadline) {
            return $false
        }
        if (-not $logged) {
            Write-CPLog -Level Warning -Message ('Nog geen netwerk; CertPilot wacht maximaal {0} seconden.' -f $TimeoutSeconds)
            $logged = $true
        }
        Start-Sleep -Seconds $IntervalSeconds
    }
    if ($logged) {
        Write-CPLog -Level Info -Message 'Netwerk beschikbaar.'
    }
    $true
}

function Test-CPNetworkAvailable {
    <#
    .SYNOPSIS
        Geeft aan of er een netwerkkaart verbonden is. Een aparte functie, zodat de tests ze kunnen vervangen.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    [System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()
}
