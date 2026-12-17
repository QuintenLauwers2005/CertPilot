function Save-CPConfiguration {
    <#
    .SYNOPSIS
        Schrijft waarden naar het configuratiebestand, zonder de rest van het bestand te veranderen.
    .DESCRIPTION
        Bedoeld voor het tabblad Instellingen van Start-CPGui. Alleen de waarden van de
        gevraagde sleutels worden vervangen; commentaar, volgorde en de andere blokken
        (Acme, Adcs, Discovery, Notification) blijven zoals ze waren. De parser van
        PowerShell zoekt de plaats van elke waarde op, zodat een tekst als
        "Servers" in commentaar niet meetelt. Een sleutel die er nog niet is, komt
        onderaan in het blok.

        Bestaat het bestand niet, dan wordt een kort nieuw bestand gemaakt met uitleg
        en de verplichte sleutels.

        Het resultaat wordt eerst in een tijdelijk bestand in dezelfde map geschreven
        en gecontroleerd met Import-CPConfiguration. Pas als dat lukt, vervangt het
        het echte bestand. Een fout laat het bestand dus ongemoeid.
    .PARAMETER Path
        Het configuratiebestand.
    .PARAMETER Value
        De sleutels en hun nieuwe waarden: Servers (tekst of lijst), CriticalDays,
        WarningDays (getallen), LogPath en ReportPath (tekst), en Notification (een
        blok, als [ordered]@{ ... }). $null als waarde verwijdert de sleutel, met zijn
        blok, uit het bestand.
    .OUTPUTS
        De configuratie zoals Import-CPConfiguration ze leest, na het opslaan.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('CertPilot.Configuration')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter(Mandatory)]
        [hashtable]$Value
    )

    $allowed = 'Servers', 'CriticalDays', 'WarningDays', 'LogPath', 'ReportPath', 'Notification'
    foreach ($key in $Value.Keys) {
        if ($key -notin $allowed) {
            throw ('Save-CPConfiguration kan {0} niet schrijven. Alleen {1}.' -f $key, ($allowed -join ', '))
        }
    }

    $fullPath = [System.IO.Path]::GetFullPath($Path)
    $exists = Test-Path -LiteralPath $fullPath -PathType Leaf
    $encoding = [System.Text.UTF8Encoding]::new($false)
    if ($exists) {
        # ReadAllText herkent een BOM; die wordt bij het schrijven behouden.
        $bytes = [System.IO.File]::ReadAllBytes($fullPath)
        $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
        if ($hasBom) {
            $encoding = [System.Text.UTF8Encoding]::new($true)
        }
        $text = [System.IO.File]::ReadAllText($fullPath)
    }
    else {
        $text = @'
# Configuratie van CertPilot, gemaakt in het venster (Start-CPGui).
#
# Meer instellingen staan met uitleg in CertPilot.example.psd1 in deze map: een CA
# om te vernieuwen (Acme of Adcs), de netwerkscan (Discovery) en meldingen in Teams
# (Notification). Kopieer een blok daarvandaan naar hier als je het nodig hebt.
@{
    # Servers die CertPilot inventariseert: namen of IP-adressen. localhost is deze pc.
    Servers      = @()

    # Minder dan CriticalDays dagen geldig: Kritiek. Minder dan WarningDays: Waarschuwing.
    CriticalDays = 7
    WarningDays  = 16

    # Mappen voor het logbestand en de rapporten. Een relatief pad geldt tegenover deze map.
    LogPath      = '..\logs'
    ReportPath   = '..\reports'
}
'@ -replace "`r?`n", [Environment]::NewLine
    }

    $newText = Set-CPConfigurationText -Text $text -Value $Value

    if (-not $PSCmdlet.ShouldProcess($fullPath, 'Configuratie opslaan')) {
        return
    }

    $directory = Split-Path -Path $fullPath -Parent
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        $null = New-Item -Path $directory -ItemType Directory -Force
    }
    # In dezelfde map, zodat relatieve paden in de controle hetzelfde betekenen.
    $temporary = Join-Path -Path $directory -ChildPath ('.certpilot-{0}.psd1' -f [guid]::NewGuid().ToString('N'))
    try {
        [System.IO.File]::WriteAllText($temporary, $newText, $encoding)
        try {
            $null = Import-CPConfiguration -Path $temporary -WarningAction SilentlyContinue
        }
        catch {
            # De melding noemt het echte bestand, niet het tijdelijke.
            throw ($_.Exception.Message.Replace($temporary, $fullPath))
        }
        Move-Item -LiteralPath $temporary -Destination $fullPath -Force
    }
    finally {
        if (Test-Path -LiteralPath $temporary) {
            Remove-Item -LiteralPath $temporary -Force
        }
    }

    Write-CPLog -Message ('Configuratie opgeslagen in {0}: {1}' -f $fullPath, (@($Value.Keys | Sort-Object) -join ', '))
    Import-CPConfiguration -Path $fullPath
}

function Set-CPConfigurationText {
    <#
    .SYNOPSIS
        Vervangt in de tekst van een psd1-bestand de waarden van sleutels in het buitenste blok.
    .DESCRIPTION
        Zuiver tekstwerk, zonder bestanden: Save-CPConfiguration gebruikt het, en de
        tests kunnen het rechtstreeks controleren.
    .PARAMETER Text
        De inhoud van het psd1-bestand.
    .PARAMETER Value
        De sleutels en hun nieuwe waarden.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Verandert alleen een tekst in het geheugen.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Text,

        [Parameter(Mandatory)]
        [hashtable]$Value
    )

    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($Text, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) {
        throw ('Het configuratiebestand kan niet gelezen worden: {0} (regel {1}).' -f $errors[0].Message, $errors[0].Extent.StartLineNumber)
    }
    $hashtable = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.HashtableAst] }, $false)
    if (-not $hashtable) {
        throw 'Het configuratiebestand bevat geen blok @{ ... }.'
    }

    $newLine = if ($Text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $edits = [System.Collections.Generic.List[object]]::new()
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($key in $Value.Keys) {
        $pair = $hashtable.KeyValuePairs | Where-Object { $_.Item1.Extent.Text.Trim('''"') -eq $key } | Select-Object -First 1
        if ($null -eq $Value[$key]) {
            # Verwijderen: van het begin van de regel tot en met het einde van de regel.
            if ($pair) {
                $start = $pair.Item1.Extent.StartOffset
                while ($start -gt 0 -and $Text[$start - 1] -in ' ', "`t") {
                    $start--
                }
                $end = $pair.Item2.Extent.EndOffset
                while ($end -lt $Text.Length -and $Text[$end] -in ' ', "`t", ';') {
                    $end++
                }
                if ($end -lt $Text.Length -and $Text[$end] -eq "`r") {
                    $end++
                }
                if ($end -lt $Text.Length -and $Text[$end] -eq "`n") {
                    $end++
                }
                $edits.Add([PSCustomObject]@{ Start = $start; End = $end; Text = '' })
            }
            continue
        }
        $literal = ConvertTo-CPConfigurationLiteral -InputObject $Value[$key] -NewLine $newLine
        if ($pair) {
            $edits.Add([PSCustomObject]@{ Start = $pair.Item2.Extent.StartOffset; End = $pair.Item2.Extent.EndOffset; Text = $literal })
        }
        else {
            $missing.Add(('    {0} = {1}' -f $key, $literal))
        }
    }
    if ($missing.Count -gt 0) {
        # Voor de sluitende accolade van het buitenste blok.
        $close = $hashtable.Extent.EndOffset - 1
        $edits.Add([PSCustomObject]@{ Start = $close; End = $close; Text = ($missing -join $newLine) + $newLine })
    }

    $builder = [System.Text.StringBuilder]::new($Text)
    foreach ($edit in ($edits | Sort-Object -Property Start -Descending)) {
        $null = $builder.Remove($edit.Start, $edit.End - $edit.Start).Insert($edit.Start, $edit.Text)
    }
    $builder.ToString()
}

function ConvertTo-CPConfigurationLiteral {
    <#
    .SYNOPSIS
        Schrijft een waarde zoals ze in een psd1-bestand hoort: tekst tussen enkele aanhalingstekens, een lijst als @(...), een blok als @{ ... }.
    .PARAMETER InputObject
        Een getal, een tekst, een lijst van teksten, of een blok met teksten en getallen.
    .PARAMETER NewLine
        Het regeleinde voor een blok, zoals in de rest van het bestand.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [object]$InputObject,

        [string]$NewLine = [Environment]::NewLine
    )

    if ($InputObject -is [int] -or $InputObject -is [long]) {
        return [string]$InputObject
    }
    if ($InputObject -is [System.Collections.IDictionary]) {
        # Een blok in het buitenste blok: de sleutels acht spaties ver, op een lijn uitgelijnd.
        $width = @($InputObject.Keys | ForEach-Object { ([string]$_).Length } | Measure-Object -Maximum).Maximum
        $lines = foreach ($key in $InputObject.Keys) {
            '        {0} = {1}' -f ([string]$key).PadRight($width), (ConvertTo-CPConfigurationLiteral -InputObject $InputObject[$key])
        }
        return '@{' + $NewLine + ($lines -join $NewLine) + $NewLine + '    }'
    }
    if ($InputObject -is [string]) {
        return "'{0}'" -f $InputObject.Replace("'", "''")
    }
    $items = @($InputObject | Where-Object { $null -ne $_ } | ForEach-Object { "'{0}'" -f ([string]$_).Replace("'", "''") })
    '@({0})' -f ($items -join ', ')
}
