function Write-CPLog {
    <#
    .SYNOPSIS
        Schrijft een regel naar het CertPilot-logbestand.
    .DESCRIPTION
        Elke regel bevat het tijdstip, het niveau en de boodschap. Zonder -Path komt de
        regel in certpilot-<datum>.log, in de map LogPath uit de configuratie, of
        anders in logs in de modulemap (zie Get-CPLogDirectory). Een fout bij het
        loggen geeft alleen een waarschuwing, zodat het script dat logt niet crasht.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Message,

        [ValidateSet('Info', 'Warning', 'Error')]
        [string]$Level = 'Info',

        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    $now = Get-Date
    $line = '{0} [{1}] {2}' -f $now.ToString('yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Verbose $line

    # Loggen is nooit de actie zelf: een aanroeper met -WhatIf of -Confirm mag het
    # logbestand niet overslaan of er telkens een bevestiging voor vragen.
    $logFile = $Path
    try {
        # Ook het opzoeken van de map staat in de try: niets aan het loggen mag crashen.
        if (-not $logFile) {
            $logFile = Join-Path -Path (Get-CPLogDirectory) -ChildPath ('certpilot-{0}.log' -f $now.ToString('yyyy-MM-dd'))
        }
        $directory = Split-Path -Path $logFile -Parent
        if ($directory -and -not (Test-Path -LiteralPath $directory -PathType Container)) {
            New-Item -Path $directory -ItemType Directory -Force -ErrorAction Stop -WhatIf:$false -Confirm:$false | Out-Null
        }
        Add-Content -LiteralPath $logFile -Value $line -Encoding UTF8 -ErrorAction Stop -WhatIf:$false -Confirm:$false
    }
    catch {
        $target = if ($logFile) { $logFile } else { '(de logmap kon niet bepaald worden)' }
        Write-Warning ('Kon niet naar het logbestand {0} schrijven: {1}' -f $target, $_.Exception.Message)
    }
}
