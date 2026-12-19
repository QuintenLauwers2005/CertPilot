function Get-CPAutoRenewalOutcome {
    <#
    .SYNOPSIS
        Zoekt in het log hoe de automatische vernieuwing liep die op een bepaald moment startte.
    .DESCRIPTION
        De geplande taak start pwsh.exe via conhost.exe --headless, en conhost.exe geeft
        de exitcode niet door: Taakplanner toont daarom altijd 0, ook als er iets misliep.
        Invoke-CPAutoRenewal schrijft op het einde wel altijd een samenvatting in het log:

          Automatische vernieuwing klaar: ...   (Info: gelukt, Warning: niet alles gelukt)
          Automatische vernieuwing gestopt: ... (Error: gestopt door een fout)

        Deze functie geeft de eerste samenvatting na Since. Ze leest het logbestand van
        die dag en van de dag erna, voor een uitvoering die over middernacht loopt.
    .PARAMETER Since
        Wanneer de uitvoering startte, bijvoorbeeld LastRunTime van Get-ScheduledTaskInfo.
    .PARAMETER Directory
        De map met de logbestanden. Standaard de map van Write-CPLog.
    .OUTPUTS
        PSCustomObject met Time, Success, Stopped en Detail, of niets als er geen
        samenvatting is.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [datetime]$Since,

        [ValidateNotNullOrEmpty()]
        [string]$Directory = (Get-CPLogDirectory)
    )

    $pattern = '^(?<time>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) \[(?<level>\w+)\] Automatische vernieuwing (?<kind>klaar|gestopt): (?<detail>.*)$'
    # Het log noteert hele seconden; LastRunTime kan een fractie later liggen.
    $from = $Since.AddSeconds(-1)
    foreach ($day in 0, 1) {
        $file = Join-Path -Path $Directory -ChildPath ('certpilot-{0}.log' -f $Since.Date.AddDays($day).ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture))
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
            continue
        }
        foreach ($line in Get-Content -LiteralPath $file) {
            if ($line -notmatch $pattern) {
                continue
            }
            $time = [datetime]::ParseExact($Matches.time, 'yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)
            if ($time -lt $from) {
                continue
            }
            return [PSCustomObject]@{
                PSTypeName = 'CertPilot.AutoRenewalOutcome'
                Time       = $time
                Success    = $Matches.kind -eq 'klaar' -and $Matches.level -eq 'Info'
                Stopped    = $Matches.kind -eq 'gestopt'
                Detail     = $Matches.detail
            }
        }
    }
}
