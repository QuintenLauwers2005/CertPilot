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
          5. een samenvatting teruggeven en loggen;
          6. het dashboard bijwerken (Export-CPDashboard), met deze uitvoering erin;
             met het blok Discovery in de configuratie ook met een netwerkscan;
          7. met het blok Notification in de configuratie: een melding in Teams.
             Een mislukt dashboard of een mislukte melding stopt de vernieuwing nooit.

        Mislukt een certificaat, dan gaan de andere door, en is Success $false. Een
        server die de inventaris niet kan bereiken, maakt Success ook $false: de
        uitvoering ziet dan niet alle certificaten, en mag niet "niets te vernieuwen"
        melden. De andere servers gaan wel door. Een fout bij het account of de
        configuratie stopt alles, voor er iets verandert.

        Heeft de pc nog geen netwerk, bijvoorbeeld net na de slaapstand, dan wacht de
        functie eerst tot 2 minuten (Wait-CPNetwork). Komt er geen netwerk, dan stopt
        ze met de fout "Geen netwerk", in plaats van elke server onbereikbaar te noemen.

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

    $notification = $null
    try {
        $configurationParameters = @{}
        $importParameters = @{}
        if ($PSBoundParameters.ContainsKey('ConfigurationPath')) {
            $configurationParameters.ConfigurationPath = $ConfigurationPath
            $importParameters.Path = $ConfigurationPath
        }
        # Eerst de configuratie, zodat ook een fout met het account een melding kan geven.
        $configuration = Import-CPConfiguration @importParameters
        $notification = $configuration.Notification

        if (-not (Test-Path -LiteralPath $AccountFile -PathType Leaf)) {
            throw ('Accountbestand niet gevonden: {0}. Maak het aan met Get-Credential | Export-Clixml.' -f $AccountFile)
        }
        $credential = Import-Clixml -LiteralPath $AccountFile
        if ($credential -isnot [System.Management.Automation.PSCredential]) {
            throw ('{0} bevat geen account (PSCredential).' -f $AccountFile)
        }

        # Net na of voor de slaapstand is er soms nog geen netwerk. Zonder deze stap zou
        # elke server "niet bereikbaar" lijken, terwijl het aan de pc zelf ligt.
        if (-not (Wait-CPNetwork)) {
            throw 'Geen netwerk: deze pc had na 2 minuten nog geen netwerkverbinding (slaapstand, of geen wifi?). Er is niets veranderd.'
        }

        # 2. Inventaris en status. Een onbereikbare server is geen fout die alles
        # stopt, maar een waarschuwing van Get-CPRemoteCertificateData; die wordt
        # hier opgevangen, zodat ze in de samenvatting en de melding komt.
        $inventoryWarnings = $null
        $inventory = @(Get-CPCertificateInventory -Credential $credential @configurationParameters -WarningVariable inventoryWarnings |
                Test-CPCertificateExpiry @configurationParameters)
        $unreachable = @(Get-CPUnreachableServer -Warning $inventoryWarnings)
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
        $failure = $_
        Write-CPLog -Level Error -Message ('Automatische vernieuwing gestopt: {0}' -f $failure.Exception.Message)
        # Een fout die alles stopt, is voor elke instelling van When een reden om te melden.
        if ($notification -and -not $WhatIfPreference) {
            $null = Send-CPTeamsNotification -WebhookFile $notification.TeamsWebhookFile -Style Attention `
                -Title 'CertPilot: automatische vernieuwing gestopt' -Detail $failure.Exception.Message
        }
        throw $failure
    }

    $installedCount = @($installed | Where-Object { $_.Result -eq 'Geinstalleerd' }).Count
    $failedCount = @($requested | Where-Object { $_.Result -eq 'Mislukt' }).Count + @($installed | Where-Object { $_.Result -eq 'Mislukt' }).Count
    $wasSimulated = $todo.Count -gt 0 -and $requested.Count -eq 0
    $unreachableNames = [string[]]@($unreachable | ForEach-Object { $_.ComputerName })

    $result = [PSCustomObject]@{
        PSTypeName   = 'CertPilot.AutoRenewalResult'
        Started      = $started
        Finished     = Get-Date
        Certificates = $inventory.Count
        ToRenew      = $todo.Count
        Installed    = $installedCount
        Failed       = $failedCount
        Unreachable  = $unreachableNames
        Simulated    = $wasSimulated
        Report       = $(if ($report) { $report.FullName })
        Success      = $failedCount -eq 0 -and $unreachableNames.Count -eq 0
        Dashboard    = $null
        Notified     = $null
    }

    $level = if ($result.Success) { 'Info' } else { 'Warning' }
    $unreachableText = if ($unreachableNames.Count -gt 0) { ', {0} server(s) niet bereikbaar: {1}' -f $unreachableNames.Count, ($unreachableNames -join ', ') }
    Write-CPLog -Level $level -Message ('Automatische vernieuwing klaar: {0} certificaten, {1} te vernieuwen, {2} geinstalleerd, {3} mislukt{4}{5}' -f `
            $result.Certificates, $result.ToRenew, $result.Installed, $result.Failed, $unreachableText, $(if ($wasSimulated) { ' (gesimuleerd)' }))

    # 6. Het dashboard, na de samenvatting in het log, zodat deze uitvoering erin
    # staat. Een fout hier maakt de vernieuwing niet mislukt: ze wordt gelogd.
    if ($reportInput.Count -gt 0) {
        $dashboardParameters = @{}
        if ($configuration.Discovery) {
            try {
                $dashboardParameters.Scan = @(Find-CPTlsEndpoint -Credential $credential @configurationParameters)
            }
            catch {
                Write-CPLog -Level Warning -Message ('Netwerkscan voor het dashboard mislukt: {0}' -f $_.Exception.Message)
            }
        }
        try {
            $dashboard = $reportInput | Export-CPDashboard @configurationParameters @dashboardParameters | Select-Object -Last 1
            if ($dashboard) {
                $result.Dashboard = $dashboard.FullName
            }
        }
        catch {
            Write-CPLog -Level Warning -Message ('Dashboard kon niet bijgewerkt worden: {0}' -f $_.Exception.Message)
            Write-Warning ('Dashboard kon niet bijgewerkt worden: {0}' -f $_.Exception.Message)
        }
    }

    # 7. Melding in Teams, als dat ingesteld is. Niet bij -WhatIf: dan is er niets gebeurd.
    if ($notification -and -not $WhatIfPreference) {
        $send = switch ($notification.When) {
            'Always' { $true }
            'OnChange' { ($result.Installed + $result.Failed + $unreachableNames.Count) -gt 0 }
            'OnFailure' { ($result.Failed + $unreachableNames.Count) -gt 0 }
        }
        if ($send) {
            $failures = @(
                $unreachable | ForEach-Object { 'Server {0} niet bereikbaar: {1}' -f $_.ComputerName, $_.Reason }
                $requested + $installed | Where-Object { $_.Result -eq 'Mislukt' } |
                    ForEach-Object { '{0} op {1}: {2}' -f $_.Subject, $_.ComputerName, $_.Message }
            )
            if ($result.Failed -gt 0) {
                $title = 'CertPilot: {0} certificaat/certificaten mislukt' -f $result.Failed
                $style = 'Attention'
            }
            elseif ($unreachableNames.Count -gt 0) {
                $title = 'CertPilot: {0} server(s) niet bereikbaar' -f $unreachableNames.Count
                $style = 'Attention'
            }
            elseif ($result.Installed -gt 0) {
                $title = 'CertPilot: {0} certificaat/certificaten vernieuwd' -f $result.Installed
                $style = 'Good'
            }
            else {
                $title = 'CertPilot: niets te vernieuwen'
                $style = 'Good'
            }
            $facts = [ordered]@{
                'Servers'       = (@($inventory | ForEach-Object { $_.ComputerName } | Sort-Object -Unique) -join ', ')
                'Certificaten'  = $result.Certificates
                'Te vernieuwen' = $result.ToRenew
                'Geinstalleerd' = $result.Installed
                'Mislukt'       = $result.Failed
            }
            if ($unreachableNames.Count -gt 0) {
                $facts['Niet bereikbaar'] = $unreachableNames -join ', '
            }
            $footer = if ($result.Dashboard) { 'Dashboard: ' + $result.Dashboard } elseif ($result.Report) { 'Rapport: ' + $result.Report } else { $null }
            $result.Notified = Send-CPTeamsNotification -WebhookFile $notification.TeamsWebhookFile -Title $title -Style $style `
                -Fact $facts -Detail $failures -Footer $footer
        }
        else {
            $result.Notified = $false
        }
    }
    $result
}
