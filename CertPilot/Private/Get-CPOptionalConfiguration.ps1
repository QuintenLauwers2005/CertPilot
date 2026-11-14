function Get-CPOptionalConfiguration {
    <#
    .SYNOPSIS
        Laadt de configuratie als die er is, voor functies die ook zonder kunnen werken.
    .DESCRIPTION
        Met ConfigurationPath bij de aanroeper: dat bestand, en een fout als het niet
        bestaat of ongeldig is. Anders Config\CertPilot.psd1 in de module als dat bestand
        bestaat, en anders $null.
    .PARAMETER BoundParameters
        $PSBoundParameters van de aanroeper.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$BoundParameters
    )

    if ($BoundParameters.ContainsKey('ConfigurationPath')) {
        return Import-CPConfiguration -Path $BoundParameters['ConfigurationPath']
    }
    $defaultPath = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Config\CertPilot.psd1'
    if (Test-Path -LiteralPath $defaultPath -PathType Leaf) {
        return Import-CPConfiguration -Path $defaultPath
    }
    $null
}
