function Start-CPInteractive {
    <#
    .SYNOPSIS
        Opent een eenvoudig menu om CertPilot te gebruiken zonder de functies te kennen.

    .DESCRIPTION
        Toont een menu met de belangrijkste taken. Elke keuze roept de publieke
        functies van CertPilot aan; het menu heeft geen eigen logica. Wat het menu
        doet, kan dus ook in een script of een geplande taak.

          1. Inventaris en status tonen (Get-CPCertificateInventory, Test-CPCertificateExpiry)
          2. Rapport maken (Export-CPReport), en het HTML-rapport openen
          3. Certificaten vernieuwen (Invoke-CPCertificateRenewal, Install-CPCertificate),
             pas na een overzicht en een bevestiging
          4. De laatste regels van het logbestand van vandaag tonen
          5. Het netwerk scannen (Find-CPTlsEndpoint) met het blok Discovery uit de
             configuratie, en eventueel een rapport maken
          6. Het dashboard bijwerken (Export-CPDashboard) en openen; met het blok
             Discovery ook met een netwerkscan
          0. Afsluiten

        De servers, drempels en mappen komen uit de configuratie. Het account wordt
        een keer gevraagd. De inventaris wordt bewaard tot er iets vernieuwd is, zodat
        keuze 2 en 3 de servers niet telkens opnieuw bevragen.

        Een fout sluit het menu niet: ze wordt getoond en gelogd, en het menu komt terug.

    .PARAMETER Credential
        Een account met adminrechten op de servers, dat ook TXT-records mag aanmaken
        op de DNS-server. Zonder deze parameter vraagt het menu er een bij de start.

    .PARAMETER ConfigurationPath
        Een configuratiebestand. Standaard Config\CertPilot.psd1 in de module.

    .EXAMPLE
        Start-CPInteractive

        Opent het menu en vraagt het account.

    .EXAMPLE
        $cred = Import-Clixml "$env:LOCALAPPDATA\CertPilot-lab\dc1-credential.xml"
        Start-CPInteractive -Credential $cred

        Opent het menu met een bewaard account.

    .EXAMPLE
        Start-CPInteractive -ConfigurationPath .\test.psd1

        Opent het menu met een andere configuratie, bijvoorbeeld voor een testomgeving.

    .NOTES
        Het menu schrijft met Write-Host, omdat het alleen op het scherm hoort en niet
        in de pipeline.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '',
        Justification = 'Een interactief menu hoort op het scherm, niet in de pipeline.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Het menu vraagt zelf een bevestiging voor er iets verandert; de functies die het aanroept ondersteunen ShouldProcess.')]
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty,

        [ValidateNotNullOrEmpty()]
        [string]$ConfigurationPath
    )

    $configurationParameters = @{}
    if ($PSBoundParameters.ContainsKey('ConfigurationPath')) {
        $configurationParameters.ConfigurationPath = $ConfigurationPath
    }

    # De configuratie een keer controleren, zodat een fout meteen duidelijk is.
    $importParameters = @{}
    if ($PSBoundParameters.ContainsKey('ConfigurationPath')) {
        $importParameters.Path = $ConfigurationPath
    }
    $configuration = Import-CPConfiguration @importParameters

    if ($Credential -eq [System.Management.Automation.PSCredential]::Empty) {
        $asked = Get-Credential -Message 'Account voor de servers en de DNS-server'
        if ($asked) {
            $Credential = $asked
        }
    }

    $renewable = 'Waarschuwing', 'Kritiek', 'Vervallen'
    $status = $null
    $getStatus = {
        Write-Host ('Inventaris van {0} ...' -f ($configuration.Servers -join ', '))
        $found = @(Get-CPCertificateInventory -Credential $Credential @configurationParameters | Test-CPCertificateExpiry @configurationParameters)
        if ($found.Count -eq 0) {
            # Geen certificaten is iets anders dan alles OK: meestal was een server onbereikbaar.
            Write-Host 'Er werden geen certificaten gevonden. Kijk de waarschuwingen hierboven na.' -ForegroundColor Yellow
        }
        $found
    }

    # Het rapport schrijven en het HTML-bestand openen: voor keuze 2 en 5.
    $writeReport = {
        param($reportItems)
        $files = @($reportItems | Export-CPReport @configurationParameters)
        foreach ($file in $files) {
            Write-Host ('Geschreven: {0}' -f $file.FullName)
        }
        $html = $files | Where-Object { $_.Extension -eq '.html' } | Select-Object -First 1
        if ($html) {
            Invoke-Item -LiteralPath $html.FullName
        }
    }

    Write-CPLog -Message 'Menu gestart'
    while ($true) {
        Write-Host ''
        Write-Host 'CertPilot' -ForegroundColor Cyan
        Write-Host '  1. Inventaris en status tonen'
        Write-Host '  2. Rapport maken (CSV en HTML)'
        Write-Host '  3. Certificaten vernieuwen'
        Write-Host '  4. Logbestand van vandaag tonen'
        Write-Host '  5. Netwerk scannen'
        Write-Host '  6. Dashboard openen'
        Write-Host '  0. Afsluiten'
        $choice = Read-Host 'Keuze'

        # Geen invoer meer (bijvoorbeeld een script zonder toetsenbord): stoppen in
        # plaats van eindeloos het menu te tonen.
        if ($null -eq $choice) {
            break
        }

        try {
            switch ($choice.Trim()) {
                '1' {
                    $status = & $getStatus
                    $status | Sort-Object -Property DaysRemaining |
                        Format-Table -Property ComputerName, Subject, DaysRemaining, Status, @{ Name = 'Sites'; Expression = { $_.Sites -join ', ' } } -AutoSize |
                        Out-Host
                    $status | Group-Object -Property Status -NoElement | Format-Table -Property Name, Count -AutoSize | Out-Host
                }
                '2' {
                    if (-not $status) {
                        $status = & $getStatus
                    }
                    if ($status.Count -eq 0) {
                        break
                    }
                    & $writeReport $status
                }
                '3' {
                    if (-not $status) {
                        $status = & $getStatus
                    }
                    if ($status.Count -eq 0) {
                        break
                    }
                    $todo = @($status | Where-Object { $_.Status -in $renewable })
                    if ($todo.Count -eq 0) {
                        Write-Host 'Er is niets te vernieuwen: alle certificaten zijn OK.' -ForegroundColor Green
                        break
                    }

                    Write-Host ('Deze {0} certificaat/certificaten worden vernieuwd:' -f $todo.Count)
                    $todo | Sort-Object -Property DaysRemaining |
                        Format-Table -Property ComputerName, Subject, DaysRemaining, Status, @{ Name = 'Sites'; Expression = { $_.Sites -join ', ' } } -AutoSize |
                        Out-Host

                    $answer = Read-Host 'Doorgaan? (j/n)'
                    if ($answer -notmatch '^\s*j') {
                        Write-Host 'Niets veranderd.'
                        break
                    }

                    # Eerst aanvragen en bewaren, dan installeren wat aangevraagd is. Zo staan
                    # ook de aanvragen die mislukten, met hun reden, in het overzicht.
                    $requested = @($todo | Invoke-CPCertificateRenewal -Credential $Credential @configurationParameters)
                    $installed = @($requested | Where-Object { $_.Result -eq 'Aangevraagd' } |
                            Install-CPCertificate -Credential $Credential -RemoveOldCertificate)
                    $overview = @($requested | Where-Object { $_.Result -ne 'Aangevraagd' }) + $installed

                    $overview | Format-Table -Property ComputerName, Subject, Result, Message -AutoSize -Wrap | Out-Host
                    $summary = @(foreach ($outcome in 'Geinstalleerd', 'Mislukt', 'Overgeslagen') {
                            $count = @($overview | Where-Object { $_.Result -eq $outcome }).Count
                            if ($count -gt 0) { '{0} {1}' -f $count, $outcome }
                        }) -join ', '
                    $color = if (@($overview | Where-Object { $_.Result -ne 'Geinstalleerd' }).Count -gt 0) { 'Yellow' } else { 'Green' }
                    Write-Host $summary -ForegroundColor $color

                    # De oude inventaris klopt niet meer; de volgende keuze haalt een nieuwe op.
                    $status = $null
                }
                '4' {
                    $logFile = Join-Path -Path (Get-CPLogDirectory) -ChildPath ('certpilot-{0}.log' -f (Get-Date -Format 'yyyy-MM-dd'))
                    if (Test-Path -LiteralPath $logFile -PathType Leaf) {
                        Get-Content -LiteralPath $logFile -Tail 20 | Out-Host
                    }
                    else {
                        Write-Host ('Er is vandaag nog geen logbestand ({0}).' -f $logFile)
                    }
                }
                '5' {
                    if (-not $configuration.Discovery) {
                        Write-Host 'Zet een blok Discovery in de configuratie om het netwerk te scannen (zie CertPilot.example.psd1).' -ForegroundColor Yellow
                        break
                    }
                    Write-Host 'Netwerk scannen ...'
                    $scan = @(Find-CPTlsEndpoint -Credential $Credential @configurationParameters)
                    if ($scan.Count -eq 0) {
                        Write-Host 'Geen certificaten gevonden.'
                        break
                    }
                    $scan | Format-Table -Property ComputerName, Address, Port, DaysRemaining, Status,
                    @{ Name = 'In configuratie'; Expression = { if ($null -eq $_.InConfiguration) { '' } elseif ($_.InConfiguration) { 'ja' } else { 'nee' } } } -AutoSize |
                        Out-Host
                    $scan | Group-Object -Property Status -NoElement | Format-Table -Property Name, Count -AutoSize | Out-Host
                    $unmanaged = @($scan | Where-Object { $_.InConfiguration -eq $false }).Count
                    if ($unmanaged -gt 0) {
                        Write-Host ('{0} certificaat/certificaten op een server die niet in Servers staat.' -f $unmanaged) -ForegroundColor Yellow
                    }
                    $answer = Read-Host 'Rapport maken? (j/n)'
                    if ($answer -match '^\s*j') {
                        & $writeReport $scan
                    }
                }
                '6' {
                    if (-not $status) {
                        $status = & $getStatus
                    }
                    if ($status.Count -eq 0) {
                        break
                    }
                    $dashboardParameters = @{}
                    if ($configuration.Discovery) {
                        Write-Host 'Netwerk scannen voor het dashboard ...'
                        $dashboardParameters.Scan = @(Find-CPTlsEndpoint -Credential $Credential @configurationParameters)
                    }
                    $dashboard = $status | Export-CPDashboard @configurationParameters @dashboardParameters | Select-Object -Last 1
                    if ($dashboard) {
                        Write-Host ('Geschreven: {0}' -f $dashboard.FullName)
                        Invoke-Item -LiteralPath $dashboard.FullName
                    }
                }
                '0' {
                    Write-CPLog -Message 'Menu gesloten'
                    return
                }
                default {
                    Write-Host ('Onbekende keuze: {0}. Kies 0, 1, 2, 3, 4, 5 of 6.' -f $choice) -ForegroundColor Yellow
                }
            }
        }
        catch {
            Write-Host ('Fout: {0}' -f $_.Exception.Message) -ForegroundColor Red
            Write-CPLog -Level Error -Message ('Menu, keuze {0}: {1}' -f $choice, $_.Exception.Message)
        }
    }
}
