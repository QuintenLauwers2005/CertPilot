function Test-CPCertificateExpiry {
    <#
    .SYNOPSIS
        Geeft elk certificaat uit de inventaris een status: OK, Waarschuwing, Kritiek of Vervallen.

    .DESCRIPTION
        Neemt de objecten van Get-CPCertificateInventory aan uit de pipeline, voegt een
        eigenschap Status toe en geeft ze weer door. Zo kan je erna filteren, sorteren
        of een rapport maken met Export-CPReport.

        De drempels komen, in deze volgorde:
          1. uit -CriticalDays en -WarningDays;
          2. uit het configuratiebestand van -ConfigurationPath;
          3. uit Config\CertPilot.psd1 in de module, als dat bestand bestaat;
          4. anders 7 en 30 dagen.
        Een parameter overschrijft alleen de drempel die je opgeeft; de andere komt
        dan uit de volgende bron in de lijst.

    .PARAMETER InputObject
        Een object van het type CertPilot.CertificateInventoryItem, zoals Get-CPCertificateInventory
        het teruggeeft. Andere invoer geeft een fout en wordt overgeslagen; de
        rest van de pipeline gaat door.

    .PARAMETER CriticalDays
        Minder dagen geldig dan dit: Kritiek.

    .PARAMETER WarningDays
        Minder dagen geldig dan dit: Waarschuwing. Moet groter zijn dan CriticalDays.

    .PARAMETER ConfigurationPath
        Een configuratiebestand zoals Config\CertPilot.example.psd1.

    .EXAMPLE
        Get-CPCertificateInventory -ComputerName 192.168.56.20 -Credential $cred |
            Test-CPCertificateExpiry |
            Where-Object Status -in 'Kritiek', 'Vervallen'

        Toont alleen de certificaten die dringend vervangen moeten worden.

    .EXAMPLE
        $inventaris | Test-CPCertificateExpiry -CriticalDays 14 -WarningDays 60

        Gebruikt ruimere drempels dan de standaard.

    .EXAMPLE
        $inventaris | Test-CPCertificateExpiry | Group-Object Status -NoElement

        Telt hoeveel certificaten er per status zijn.

    .OUTPUTS
        CertPilot.CertificateInventoryItem, met een extra eigenschap Status.

    .NOTES
        DaysRemaining is berekend op het moment van de inventaris. Wie oude objecten
        opnieuw test, krijgt de status van toen.
    #>
    [CmdletBinding()]
    [OutputType('CertPilot.CertificateInventoryItem')]
    param(
        # Het type wordt in process gecontroleerd, niet met [PSTypeName()]: dat
        # attribuut geeft alleen een vage fout die niet in -ErrorVariable komt.
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject,

        [ValidateRange(1, 3650)]
        [int]$CriticalDays,

        [ValidateRange(1, 3650)]
        [int]$WarningDays,

        [ValidateNotNullOrEmpty()]
        [string]$ConfigurationPath
    )

    begin {
        $thresholds = @{}

        $configuration = $null
        if ($PSBoundParameters.ContainsKey('ConfigurationPath')) {
            $configuration = Import-CPConfiguration -Path $ConfigurationPath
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
            if ($PSBoundParameters.ContainsKey($name)) {
                $thresholds[$name] = $PSBoundParameters[$name]
            }
        }

        # Een keer op voorhand controleren, zodat omgekeerde drempels meteen een
        # duidelijke fout geven, ook als er geen enkel object binnenkomt.
        $null = Get-CPExpiryStatus -DaysRemaining 0 @thresholds
    }

    process {
        if (-not (Test-CPInventoryItem -InputObject $InputObject)) {
            return
        }
        $status = Get-CPExpiryStatus -DaysRemaining $InputObject.DaysRemaining @thresholds
        $InputObject | Add-Member -NotePropertyName 'Status' -NotePropertyValue $status -Force -PassThru
    }
}
