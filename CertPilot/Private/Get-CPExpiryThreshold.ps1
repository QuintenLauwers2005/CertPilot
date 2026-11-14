function Get-CPExpiryThreshold {
    <#
    .SYNOPSIS
        Bepaalt de drempels CriticalDays en WarningDays voor een publieke functie.
    .DESCRIPTION
        De drempels komen, in deze volgorde:
          1. uit -CriticalDays en -WarningDays van de aanroeper;
          2. uit het configuratiebestand van -ConfigurationPath;
          3. uit Config\CertPilot.psd1 in de module, als dat bestand bestaat;
          4. anders de standaard van Get-CPExpiryStatus (7 en 30 dagen).
        Geeft een hashtable terug om te splatten op Get-CPExpiryStatus. Een omgekeerde
        combinatie geeft meteen een fout.
    .PARAMETER BoundParameters
        $PSBoundParameters van de aanroeper.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$BoundParameters
    )

    $thresholds = @{}

    $configuration = $null
    if ($BoundParameters.ContainsKey('ConfigurationPath')) {
        $configuration = Import-CPConfiguration -Path $BoundParameters['ConfigurationPath']
    }
    else {
        $defaultPath = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Config\CertPilot.psd1'
        if (Test-Path -LiteralPath $defaultPath -PathType Leaf) {
            $configuration = Import-CPConfiguration -Path $defaultPath
        }
    }
    if ($configuration) {
        Write-Verbose ('Drempels uit {0}' -f $configuration.Path)
        $thresholds.CriticalDays = $configuration.CriticalDays
        $thresholds.WarningDays = $configuration.WarningDays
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
