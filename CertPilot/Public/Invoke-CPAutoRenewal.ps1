function Invoke-CPAutoRenewal {
    <#
    .SYNOPSIS
        Voert de volledige keten uit zonder vragen: inventaris, vernieuwen, installeren en rapport.

    .DESCRIPTION
        Bedoeld voor een geplande taak (zie Register-CPScheduledTask), maar ook met de
        hand te gebruiken. Stelt geen vragen: het account komt uit een bestand.

          1. het account laden uit -AccountFile;
          2. inventaris en status van de servers uit de configuratie;
          3. de certificaten met een status uit -Status aanvragen en installeren;
          4. een rapport maken (na een vernieuwing met een nieuwe inventaris);
          5. een samenvatting teruggeven en loggen.

        Mislukt een certificaat, dan gaan de andere door, en is Success $false. Een
        fout bij het account of de configuratie stopt alles, voor er iets verandert.

    .PARAMETER AccountFile
        Een bestand met het account, gemaakt met Get-Credential | Export-Clixml. Het
        account moet adminrechten hebben op de servers en TXT-records mogen maken.
        Windows versleutelt zo'n bestand voor de gebruiker die het maakte, op die pc:
        alleen die gebruiker kan het lezen.

    .PARAMETER Status
        Welke statussen vernieuwd worden. Standaard Kritiek en Vervallen.

    .PARAMETER ConfigurationPath
        Een configuratiebestand. Standaard Config\CertPilot.psd1 in de module.

    .PARAMETER RemoveOldCertificate
        Verwijdert de oude certificaten als geen binding ze nog gebruikt.

    .EXAMPLE
        Invoke-CPAutoRenewal -AccountFile "$env:LOCALAPPDATA\CertPilot-lab\dc1-credential.xml" -RemoveOldCertificate

        Vernieuwt alles wat kritiek of vervallen is, en maakt een rapport.

    .EXAMPLE
        Invoke-CPAutoRenewal -AccountFile .\account.xml -WhatIf

        Maakt de inventaris en het rapport, en toont wat vernieuwd zou worden, zonder iets te veranderen.

    .EXAMPLE
        Invoke-CPAutoRenewal -AccountFile .\account.xml -Status Waarschuwing, Kritiek, Vervallen

        Vernieuwt ook de certificaten die op Waarschuwing staan.

    .OUTPUTS
        CertPilot.AutoRenewalResult
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('CertPilot.AutoRenewalResult')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$AccountFile,

        [ValidateSet('Waarschuwing', 'Kritiek', 'Vervallen')]
        [string[]]$Status = @('Kritiek', 'Vervallen'),

        [ValidateNotNullOrEmpty()]
        [string]$ConfigurationPath,

        [switch]$RemoveOldCertificate
    )

    $started = Get-Date
    Write-CPLog -Message ('Automatische vernieuwing gestart (status: {0})' -f ($Status -join ', '))

    try {
        if (-not (Test-Path -LiteralPath $AccountFile -PathType Leaf)) {
            throw ('Accountbestand niet gevonden: {0}. Maak het aan met Get-Credential | Export-Clixml.' -f $AccountFile)
        }
        $credential = Import-Clixml -LiteralPath $AccountFile
        if ($credential -isnot [System.Management.Automation.PSCredential]) {
            throw ('{0} bevat geen account (PSCredential).' -f $AccountFile)
        }

        $configurationParameters = @{}
        if ($PSBoundParameters.ContainsKey('ConfigurationPath')) {
            $configurationParameters.ConfigurationPath = $ConfigurationPath
        }

        # 2. Inventaris en status.
        $inventory = @(Get-CPCertificateInventory -Credential $credential @configurationParameters | Test-CPCertificateExpiry @configurationParameters)
        $todo = @($inventory | Where-Object { $_.Status -in $Status })

        # 3. Vernieuwen en installeren.
        $requested = @()
        $installed = @()
        if ($todo.Count -gt 0 -and $PSCmdlet.ShouldProcess(('{0} certificaat/certificaten' -f $todo.Count), 'Vernieuwen en installeren')) {
            # -Confirm:$false: deze functie draait zonder iemand die kan antwoorden.
            $requested = @($todo | Invoke-CPCertificateRenewal -Credential $credential -Confirm:$false @configurationParameters)
            $installed = @($requested | Where-Object { $_.Result -eq 'Aangevraagd' } |
                    Install-CPCertificate -Credential $credential -RemoveOldCertificate:$RemoveOldCertificate -Confirm:$false)
        }

        # 4. Rapport, na een vernieuwing met de nieuwe toestand.
        $reportInput = $inventory
        if ($installed.Count -gt 0) {
            $reportInput = @(Get-CPCertificateInventory -Credential $credential @configurationParameters | Test-CPCertificateExpiry @configurationParameters)
        }
        $report = $null
        if ($reportInput.Count -gt 0) {
            $report = $reportInput | Export-CPReport @configurationParameters | Where-Object { $_.Extension -eq '.html' } | Select-Object -First 1
        }
    }
    catch {
        Write-CPLog -Level Error -Message ('Automatische vernieuwing gestopt: {0}' -f $_.Exception.Message)
        throw
    }

    $installedCount = @($installed | Where-Object { $_.Result -eq 'Geinstalleerd' }).Count
    $failedCount = @($requested | Where-Object { $_.Result -eq 'Mislukt' }).Count + @($installed | Where-Object { $_.Result -eq 'Mislukt' }).Count
    $wasSimulated = $todo.Count -gt 0 -and $requested.Count -eq 0

    $result = [PSCustomObject]@{
        PSTypeName   = 'CertPilot.AutoRenewalResult'
        Started      = $started
        Finished     = Get-Date
        Certificates = $inventory.Count
        ToRenew      = $todo.Count
        Installed    = $installedCount
        Failed       = $failedCount
        Simulated    = $wasSimulated
        Report       = $(if ($report) { $report.FullName })
        Success      = $failedCount -eq 0
    }

    $level = if ($result.Success) { 'Info' } else { 'Warning' }
    Write-CPLog -Level $level -Message ('Automatische vernieuwing klaar: {0} certificaten, {1} te vernieuwen, {2} geinstalleerd, {3} mislukt{4}' -f `
            $result.Certificates, $result.ToRenew, $result.Installed, $result.Failed, $(if ($wasSimulated) { ' (gesimuleerd)' }))
    $result
}
