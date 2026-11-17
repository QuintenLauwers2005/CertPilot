function Start-CPGui {
    <#
    .SYNOPSIS
        Opent CertPilot in een venster: inventaris, status, dashboard en het log van vandaag.

    .DESCRIPTION
        Een grafisch alternatief voor Start-CPInteractive. Het venster roept dezelfde
        publieke functies aan als het menu, en heeft geen eigen logica voor certificaten.

        Tabblad Inventaris:
          - tegels met het aantal certificaten per status;
          - een tabel met status, naam, server, sites, dagen, vervaldatum en uitgever,
            te sorteren door op een kolom te klikken;
          - een zoekveld: naam, server, site, uitgever, status of thumbprint;
          - Opnieuw laden (ook met F5) en Dashboard openen.
        Tabblad Log van vandaag: de laatste regels van het logbestand.

        De inventaris en het dashboard lopen op de achtergrond, zodat het venster blijft
        reageren terwijl de servers bevraagd worden. Een server die niet antwoordt,
        verschijnt als waarschuwing boven de tabel.

        Het venster gebruikt WPF en werkt dus alleen op Windows met een bureaublad.
        Het menu en de geplande taak blijven werken zonder bureaublad.

    .PARAMETER Credential
        Een account met adminrechten op de servers. Zonder deze parameter wordt er
        een gevraagd voor het venster opent.

    .PARAMETER ConfigurationPath
        Een configuratiebestand. Standaard Config\CertPilot.psd1 in de module.

    .EXAMPLE
        Start-CPGui

        Vraagt het account en opent het venster.

    .EXAMPLE
        $cred = Import-Clixml "$env:LOCALAPPDATA\CertPilot-lab\dc1-credential.xml"
        Start-CPGui -Credential $cred

        Opent het venster met een bewaard account.

    .NOTES
        De functie wacht tot het venster gesloten is. Een taak die dan nog loopt,
        wordt gestopt.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Opent alleen een venster; de functies die het aanroept ondersteunen ShouldProcess.')]
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty,

        [ValidateNotNullOrEmpty()]
        [string]$ConfigurationPath
    )

    if (-not $IsWindows) {
        throw 'Start-CPGui werkt alleen op Windows: het venster gebruikt WPF. Gebruik Start-CPInteractive.'
    }
    if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne [System.Threading.ApartmentState]::STA) {
        throw 'Start-CPGui heeft een STA-thread nodig. Start PowerShell opnieuw met pwsh -STA.'
    }

    # De configuratie een keer controleren, zodat een fout meteen duidelijk is.
    $importParameters = @{}
    if ($PSBoundParameters.ContainsKey('ConfigurationPath')) {
        $importParameters.Path = $ConfigurationPath
    }
    $configuration = Import-CPConfiguration @importParameters

    if ($Credential -eq [System.Management.Automation.PSCredential]::Empty) {
        $asked = Get-Credential -Message 'Account voor de servers'
        if ($asked) {
            $Credential = $asked
        }
    }

    $window = Import-CPGuiWindow
    Initialize-CPGui -Window $window -Configuration $configuration -Credential $Credential -ConfigurationPath $ConfigurationPath

    Write-CPLog -Message 'Venster gestart'
    try {
        $null = $window.ShowDialog()
    }
    finally {
        Write-CPLog -Message 'Venster gesloten'
        $script:CPGui = $null
    }
}
