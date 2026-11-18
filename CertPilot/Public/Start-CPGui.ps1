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
          - Opnieuw laden (ook met F5), Rapport maken en Dashboard openen;
          - vinkjes om certificaten te vernieuwen.
        Tabblad Netwerkscan: de scan met het blok Discovery.
        Tabblad Instellingen:
          - servers toevoegen en verwijderen, ook deze pc (localhost);
          - Verbinding testen: per server wat er ontbreekt, in gewone taal;
          - de drempels en de mappen, opgeslagen in het configuratiebestand;
          - het account voor de servers;
          - de geplande taak aanmaken, bijwerken of verwijderen.
        Tabblad Log van vandaag: de laatste regels van het logbestand.

        Zonder configuratiebestand opent het venster op Instellingen: Opslaan maakt
        het bestand. Er is dus geen psd1-bestand met de hand nodig om te beginnen.

        De inventaris en het dashboard lopen op de achtergrond, zodat het venster blijft
        reageren terwijl de servers bevraagd worden. Een server die niet antwoordt,
        verschijnt als waarschuwing boven de tabel.

        Het venster gebruikt WPF en werkt dus alleen op Windows met een bureaublad.
        Het menu en de geplande taak blijven werken zonder bureaublad.

    .PARAMETER Credential
        Een account met adminrechten op de servers. Zonder deze parameter gebruikt
        het venster je eigen Windows-account; een ander account kies je bij Instellingen.

    .PARAMETER ConfigurationPath
        Een configuratiebestand. Standaard Config\CertPilot.psd1 in de module.

    .EXAMPLE
        Start-CPGui

        Opent het venster met je eigen Windows-account. De eerste keer opent het op Instellingen.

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

    # Zonder configuratiebestand: een eerste start, op het tabblad Instellingen.
    # Een bestand met een fout opent het venster niet: de fout is meteen duidelijk.
    $configurationFile = if ($PSBoundParameters.ContainsKey('ConfigurationPath')) { $ConfigurationPath } else { Get-CPGuiDefaultConfigurationPath }
    $firstRun = -not (Test-Path -LiteralPath $configurationFile -PathType Leaf)
    $configuration = if ($firstRun) {
        Get-CPGuiDefaultConfiguration -Path $configurationFile
    }
    else {
        Import-CPConfiguration -Path $configurationFile
    }

    $window = Import-CPGuiWindow
    Initialize-CPGui -Window $window -Configuration $configuration -Credential $Credential -ConfigurationPath $ConfigurationPath `
        -ConfigurationFile $configurationFile -FirstRun:$firstRun

    Write-CPLog -Message 'Venster gestart'
    try {
        $null = $window.ShowDialog()
    }
    finally {
        Write-CPLog -Message 'Venster gesloten'
        $script:CPGui = $null
    }
}
