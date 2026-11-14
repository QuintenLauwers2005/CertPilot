function Get-CPExpiryThreshold {
    <#
    .SYNOPSIS
        Bepaalt de drempels CriticalDays en WarningDays voor een publieke functie.
    .DESCRIPTION
        De drempels komen, in deze volgorde:
          1. uit -CriticalDays en -WarningDays van de aanroeper;
          2. uit de configuratie (zie Get-CPOptionalConfiguration);
          3. anders de standaard van Get-CPExpiryStatus (7 en 30 dagen).
        Geeft een hashtable terug om te splatten op Get-CPExpiryStatus. Een omgekeerde
        combinatie geeft meteen een fout.
    .PARAMETER BoundParameters
        $PSBoundParameters van de aanroeper.
    .PARAMETER Configuration
        Een configuratie die de aanroeper al geladen heeft, of $null als er geen is.
        Zonder deze parameter wordt ze hier geladen.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$BoundParameters,

        [AllowNull()]
        [object]$Configuration
    )

    if (-not $PSBoundParameters.ContainsKey('Configuration')) {
        $Configuration = Get-CPOptionalConfiguration -BoundParameters $BoundParameters
    }

    $thresholds = @{}
    if ($Configuration) {
        Write-Verbose ('Drempels uit {0}' -f $Configuration.Path)
        $thresholds.CriticalDays = $Configuration.CriticalDays
        $thresholds.WarningDays = $Configuration.WarningDays
    }

    foreach ($name in 'CriticalDays', 'WarningDays') {
        if ($BoundParameters.ContainsKey($name)) {
            $thresholds[$name] = $BoundParameters[$name]
        }
    }

    # Een keer op voorhand controleren, zodat omgekeerde drempels meteen een
    # duidelijke fout geven, ook als er daarna niets te beoordelen valt.
    $null = Get-CPExpiryStatus -DaysRemaining 0 @thresholds
    $thresholds
}
