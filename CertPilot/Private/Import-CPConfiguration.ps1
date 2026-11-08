function Import-CPConfiguration {
    <#
    .SYNOPSIS
        Leest het configuratiebestand van CertPilot in en controleert het.
    .DESCRIPTION
        Leest een .psd1-bestand met Import-PowerShellDataFile. Controleert of alle
        verplichte sleutels er zijn en of de waarden kloppen. Alle problemen worden
        samen gemeld in een fout, zodat je ze in een keer kunt verbeteren.

        Een relatief pad bij LogPath of ReportPath geldt tegenover de map van het
        configuratiebestand. De uitvoer bevat altijd volledige paden.
    .PARAMETER Path
        Het configuratiebestand. Standaard Config\CertPilot.psd1 in de module.
    #>
    [CmdletBinding()]
    [OutputType('CertPilot.Configuration')]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Path = (Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Config\CertPilot.psd1')
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw [System.IO.FileNotFoundException]::new(
            ('Configuratiebestand niet gevonden: {0}. Kopieer CertPilot.example.psd1 naar CertPilot.psd1 en pas het aan.' -f $Path),
            $Path
        )
    }
    $fullPath = (Resolve-Path -LiteralPath $Path).ProviderPath
    $configDirectory = Split-Path -Path $fullPath -Parent

    try {
        $data = Import-PowerShellDataFile -LiteralPath $fullPath -ErrorAction Stop
    }
    catch {
        throw [System.IO.InvalidDataException]::new(
            ('Configuratiebestand {0} kon niet gelezen worden: {1}' -f $fullPath, $_.Exception.Message),
            $_.Exception
        )
    }

    $requiredKeys = 'Servers', 'CriticalDays', 'WarningDays', 'LogPath', 'ReportPath'
    $problems = New-Object -TypeName 'System.Collections.Generic.List[string]'

    foreach ($key in $requiredKeys) {
        if (-not $data.ContainsKey($key)) {
            $problems.Add(('{0} ontbreekt in de configuratie.' -f $key))
        }
    }
    foreach ($key in $data.Keys) {
        if ($key -notin $requiredKeys) {
            Write-Warning ('Onbekende sleutel {0} in {1} wordt genegeerd.' -f $key, $fullPath)
        }
    }

    $servers = @()
    if ($data.ContainsKey('Servers')) {
        $servers = @($data.Servers)
        if ($servers.Count -eq 0) {
            $problems.Add('Servers bevat geen enkele server.')
        }
        elseif (@($servers | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
            $problems.Add('Servers mag alleen niet-lege namen of IP-adressen bevatten.')
        }
    }

    $thresholdsValid = $true
    foreach ($key in 'CriticalDays', 'WarningDays') {
        if (-not $data.ContainsKey($key)) {
            $thresholdsValid = $false
            continue
        }
        $value = $data[$key]
        if ($value -isnot [int]) {
            $problems.Add(('{0} moet een geheel getal zijn, maar is "{1}".' -f $key, $value))
            $thresholdsValid = $false
        }
        elseif ($value -lt 1 -or $value -gt 3650) {
            $problems.Add(('{0} moet tussen 1 en 3650 liggen, maar is {1}.' -f $key, $value))
            $thresholdsValid = $false
        }
    }
    if ($thresholdsValid -and $data.CriticalDays -ge $data.WarningDays) {
        $problems.Add(('CriticalDays ({0}) moet kleiner zijn dan WarningDays ({1}).' -f $data.CriticalDays, $data.WarningDays))
    }

    $resolvedPaths = @{}
    foreach ($key in 'LogPath', 'ReportPath') {
        if (-not $data.ContainsKey($key)) {
            continue
        }
        $value = $data[$key]
        if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) {
            $problems.Add(('{0} moet een niet-leeg pad zijn.' -f $key))
            continue
        }
        if (-not [System.IO.Path]::IsPathRooted($value)) {
            $value = Join-Path -Path $configDirectory -ChildPath $value
        }
        try {
            $resolvedPaths[$key] = [System.IO.Path]::GetFullPath($value)
        }
        catch {
            $problems.Add(('{0} is geen geldig pad: {1}' -f $key, $data[$key]))
        }
    }

    if ($problems.Count -gt 0) {
        throw [System.IO.InvalidDataException]::new(
            ('Fout in configuratiebestand {0}:{1}{2}' -f $fullPath, [Environment]::NewLine, ($problems -join [Environment]::NewLine))
        )
    }

    [PSCustomObject]@{
        PSTypeName   = 'CertPilot.Configuration'
        Path         = $fullPath
        Servers      = [string[]]$servers
        CriticalDays = $data.CriticalDays
        WarningDays  = $data.WarningDays
        LogPath      = $resolvedPaths.LogPath
        ReportPath   = $resolvedPaths.ReportPath
    }
}
