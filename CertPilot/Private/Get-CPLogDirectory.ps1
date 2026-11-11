function Get-CPLogDirectory {
    <#
    .SYNOPSIS
        Geeft de map voor het logbestand: LogPath uit de configuratie, anders logs in de module.
    .DESCRIPTION
        Leest Config\CertPilot.psd1 maar een keer per sessie: het resultaat wordt
        bewaard in de module. Write-CPLog wordt heel vaak aangeroepen, en zou anders
        bij elke regel het configuratiebestand opnieuw lezen. Na een wijziging in de
        configuratie laad je de module opnieuw met Import-Module -Force.

        Een fout in de configuratie mag het loggen nooit doen crashen. De functie
        valt dan terug op de standaardmap en geeft een waarschuwing, een keer.
    .PARAMETER ConfigurationPath
        Het configuratiebestand. Standaard Config\CertPilot.psd1 in de module.
    .PARAMETER DefaultDirectory
        De map als er geen configuratie is. Standaard logs in de module.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$ConfigurationPath = (Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Config\CertPilot.psd1'),

        [ValidateNotNullOrEmpty()]
        [string]$DefaultDirectory = (Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'logs')
    )

    if ($script:CPLogDirectory) {
        return $script:CPLogDirectory
    }

    $directory = $DefaultDirectory
    if (Test-Path -LiteralPath $ConfigurationPath -PathType Leaf) {
        try {
            $configuration = Import-CPConfiguration -Path $ConfigurationPath -WarningAction SilentlyContinue -ErrorAction Stop
            if ($configuration.LogPath) {
                $directory = $configuration.LogPath
            }
        }
        catch {
            Write-Warning ('LogPath kon niet gelezen worden uit {0}; er wordt gelogd in {1}. {2}' -f $ConfigurationPath, $DefaultDirectory, $_.Exception.Message)
        }
    }

    $script:CPLogDirectory = $directory
    $directory
}
