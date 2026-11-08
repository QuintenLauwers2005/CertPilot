function Write-CPLog {
    <#
    .SYNOPSIS
        Schrijft een regel naar het CertPilot-logbestand.
    .DESCRIPTION
        Elke regel bevat het tijdstip, het niveau en de boodschap. Zonder -Path komt de
        regel in logs\certpilot-<datum>.log in de modulemap. Een fout bij het loggen
        geeft alleen een waarschuwing, zodat het script dat logt niet crasht.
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
    if (-not $PSBoundParameters.ContainsKey('Path')) {
        $logDirectory = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'logs'
        $Path = Join-Path -Path $logDirectory -ChildPath ('certpilot-{0}.log' -f $now.ToString('yyyy-MM-dd'))
    }

    $line = '{0} [{1}] {2}' -f $now.ToString('yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Verbose $line

    # Loggen is nooit de actie zelf: een aanroeper met -WhatIf of -Confirm mag het
    # logbestand niet overslaan of er telkens een bevestiging voor vragen.
    try {
        $directory = Split-Path -Path $Path -Parent
        if ($directory -and -not (Test-Path -LiteralPath $directory -PathType Container)) {
            New-Item -Path $directory -ItemType Directory -Force -ErrorAction Stop -WhatIf:$false -Confirm:$false | Out-Null
        }
        Add-Content -LiteralPath $Path -Value $line -Encoding UTF8 -ErrorAction Stop -WhatIf:$false -Confirm:$false
    }
    catch {
        Write-Warning ('Kon niet naar het logbestand {0} schrijven: {1}' -f $Path, $_.Exception.Message)
    }
}
