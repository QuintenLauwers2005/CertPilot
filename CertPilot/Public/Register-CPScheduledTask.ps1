function Register-CPScheduledTask {
    <#
    .SYNOPSIS
        Maakt een geplande taak die elke dag Invoke-CPAutoRenewal uitvoert.

    .DESCRIPTION
        Maakt in Taakplanner een taak in de map \CertPilot\. De taak start pwsh.exe,
        laadt deze module en voert Invoke-CPAutoRenewal uit met het opgegeven
        accountbestand. De opdracht staat leesbaar in Taakplanner.

        pwsh.exe start zonder venster, via conhost.exe --headless. Een taak met een
        venster wordt op Windows 11 in Windows Terminal geopend, en daar na enkele
        seconden afgesloten (0xC000013A). Zonder venster hangt de taak niet af van de
        standaardterminal, en verschijnt er ook niets op het scherm.

        De taak draait als de huidige gebruiker, alleen als die aangemeld is. Zo kan
        ze het accountbestand lezen, het Posh-ACME-account van die gebruiker gebruiken
        en de CA vertrouwen, zonder dat Windows een wachtwoord moet bewaren. Een gemiste
        uitvoering (pc uit) wordt ingehaald bij de volgende aanmelding. De taak start
        ook op batterij: de standaard van Taakplanner (niet op batterij) liet op een
        laptop hele dagen weg.

        Exit code van pwsh.exe:
          0  alles gelukt
          1  minstens een certificaat mislukt
          2  gestopt, bijvoorbeeld door een ontbrekend accountbestand
        conhost.exe geeft die code niet door: "Laatste resultaat" in Taakplanner is
        altijd 0. Of de vernieuwing lukte, staat in het log, in het rapport en in de
        Teams-melding. Het tabblad Instellingen van Start-CPGui leest het resultaat
        daarom uit de samenvatting in het log, en niet uit Taakplanner.

    .PARAMETER AccountFile
        Een bestand met het account, gemaakt met Get-Credential | Export-Clixml door
        dezelfde gebruiker. Het wordt nu al gecontroleerd.

    .PARAMETER At
        Het uur waarop de taak elke dag start. Standaard 07:00.

    .PARAMETER TaskName
        De naam van de taak in de map \CertPilot\.

    .PARAMETER Status
        Welke statussen vernieuwd worden. Standaard Kritiek en Vervallen.

    .PARAMETER ConfigurationPath
        Een configuratiebestand. Standaard Config\CertPilot.psd1 in de module.

    .PARAMETER RemoveOldCertificate
        De taak verwijdert de oude certificaten als geen binding ze nog gebruikt.

    .PARAMETER Force
        Werkt een bestaande taak met dezelfde naam bij.

    .EXAMPLE
        Register-CPScheduledTask -AccountFile "$env:LOCALAPPDATA\CertPilot-lab\dc1-credential.xml" -RemoveOldCertificate

        Vernieuwt elke dag om 07:00 wat kritiek of vervallen is.

    .EXAMPLE
        Register-CPScheduledTask -AccountFile .\account.xml -At '22:30' -Force

        Werkt de bestaande taak bij, zodat ze voortaan om 22:30 draait.

    .EXAMPLE
        Register-CPScheduledTask -AccountFile .\account.xml -WhatIf

        Toont welke taak er gemaakt zou worden.

    .OUTPUTS
        Microsoft.Management.Infrastructure.CimInstance#MSFT_ScheduledTask

    .NOTES
        Verwijderen: Unregister-CPScheduledTask. Meteen starten om te testen:
        Start-ScheduledTask -TaskPath '\CertPilot\' -TaskName '<naam>'.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('Microsoft.Management.Infrastructure.CimInstance#MSFT_ScheduledTask')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$AccountFile,

        [datetime]$At = '07:00',

        [ValidateNotNullOrEmpty()]
        [ValidatePattern('^[^\\/:*?"<>|]+$')]
        [string]$TaskName = 'CertPilot vernieuwing',

        [ValidateSet('Waarschuwing', 'Kritiek', 'Vervallen')]
        [string[]]$Status = @('Kritiek', 'Vervallen'),

        [ValidateNotNullOrEmpty()]
        [string]$ConfigurationPath,

        [switch]$RemoveOldCertificate,

        [switch]$Force
    )

    $taskPath = '\CertPilot\'

    # Het accountbestand nu al controleren: anders merk je de fout pas bij de eerste uitvoering.
    $accountFullPath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($AccountFile)
    if (-not (Test-Path -LiteralPath $accountFullPath -PathType Leaf)) {
        throw ('Accountbestand niet gevonden: {0}. Maak het aan met Get-Credential | Export-Clixml.' -f $accountFullPath)
    }
    $account = Import-Clixml -LiteralPath $accountFullPath
    if ($account -isnot [System.Management.Automation.PSCredential]) {
        throw ('{0} bevat geen account (PSCredential).' -f $accountFullPath)
    }

    $existing = Get-ScheduledTask -TaskPath $taskPath -TaskName $TaskName -ErrorAction SilentlyContinue
    if ($existing -and -not $Force) {
        throw ('De taak {0}{1} bestaat al. Gebruik -Force om ze bij te werken, of Unregister-CPScheduledTask.' -f $taskPath, $TaskName)
    }

    # De opdracht voor pwsh.exe. Enkele aanhalingstekens in een pad worden verdubbeld.
    $quote = { param($text) "'" + ($text -replace "'", "''") + "'" }
    $manifest = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'CertPilot.psd1'
    $renewal = 'Invoke-CPAutoRenewal -AccountFile {0} -Status {1}' -f (& $quote $accountFullPath), (($Status | ForEach-Object { & $quote $_ }) -join ',')
    if ($RemoveOldCertificate) {
        $renewal += ' -RemoveOldCertificate'
    }
    if ($PSBoundParameters.ContainsKey('ConfigurationPath')) {
        $configurationFullPath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ConfigurationPath)
        $renewal += ' -ConfigurationPath {0}' -f (& $quote $configurationFullPath)
    }
    $command = 'try {{ Import-Module {0} -ErrorAction Stop; $result = {1}; if (-not $result.Success) {{ exit 1 }} }} catch {{ exit 2 }}' -f (& $quote $manifest), $renewal

    # Zonder venster: conhost.exe --headless start pwsh.exe zonder console op het scherm.
    $conhost = Join-Path -Path $env:SystemRoot -ChildPath 'System32\conhost.exe'
    $pwsh = Join-Path -Path $PSHOME -ChildPath 'pwsh.exe'
    $arguments = '--headless "{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "{1}"' -f $pwsh, $command
    $user = '{0}\{1}' -f $env:USERDOMAIN, $env:USERNAME

    $description = 'CertPilot: vernieuwt elke dag om {0:HH:mm} de certificaten met status {1}. Gemaakt met Register-CPScheduledTask.' -f $At, ($Status -join ', ')
    if (-not $PSCmdlet.ShouldProcess(('{0}{1}, elke dag om {2:HH:mm}, als {3}' -f $taskPath, $TaskName, $At, $user), 'Geplande taak maken')) {
        return
    }

    # PowerShell 7 zet het tijdstip altijd om naar UTC (met een Z op het einde). Taakplanner
    # houdt een UTC-tijd vast, zodat de taak in de zomertijd een uur later zou draaien.
    # Zonder Z leest Taakplanner het als lokale tijd: elke dag om hetzelfde uur.
    $trigger = New-ScheduledTaskTrigger -Daily -At $At
    $trigger.StartBoundary = $At.ToString('yyyy-MM-ddTHH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)

    $taskParameters = @{
        TaskName    = $TaskName
        TaskPath    = $taskPath
        Description = $description
        Action      = New-ScheduledTaskAction -Execute $conhost -Argument $arguments
        Trigger     = $trigger
        # Interactive: alleen als de gebruiker aangemeld is, en zonder bewaard wachtwoord.
        Principal   = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
        # Ook op batterij: standaard start Taakplanner niet op batterij, en op een laptop
        # viel zo een hele dag weg. Een uitvoering duurt maar even.
        Settings    = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 1) `
            -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        Force       = [bool]$existing
        ErrorAction = 'Stop'
    }
    $task = Register-ScheduledTask @taskParameters

    Write-CPLog -Message ('Geplande taak {0}{1} {2}: elke dag om {3:HH:mm}, als {4}' -f $taskPath, $TaskName, $(if ($existing) { 'bijgewerkt' } else { 'gemaakt' }), $At, $user)
    $task
}
