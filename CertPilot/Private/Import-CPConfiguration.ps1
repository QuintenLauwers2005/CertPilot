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
    # Optioneel: alleen nodig om te vernieuwen, niet om te inventariseren.
    $optionalKeys = @('Provider', 'Acme', 'Adcs', 'Notification', 'Discovery')
    $problems = New-Object -TypeName 'System.Collections.Generic.List[string]'

    foreach ($key in $requiredKeys) {
        if (-not $data.ContainsKey($key)) {
            $problems.Add(('{0} ontbreekt in de configuratie.' -f $key))
        }
    }
    foreach ($key in $data.Keys) {
        if ($key -notin $requiredKeys -and $key -notin $optionalKeys) {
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

    $acme = $null
    if ($data.ContainsKey('Acme')) {
        $acmeKeys = 'DirectoryUrl', 'Challenge', 'DnsZone', 'DnsServer'
        $challengeValues = 'Dns01', 'Http01'
        if ($data.Acme -isnot [hashtable]) {
            $problems.Add('Acme moet een blok @{ ... } zijn met DirectoryUrl, en voor DNS-01 ook DnsZone en DnsServer.')
        }
        else {
            $acmeValid = $true

            # Challenge is optioneel; zonder is het Dns01, zoals voor deze sleutel bestond.
            $challenge = 'Dns01'
            if ($data.Acme.ContainsKey('Challenge')) {
                $challenge = $data.Acme.Challenge
                if ($challenge -notin $challengeValues) {
                    $problems.Add(('Acme.Challenge moet {0} zijn, maar is "{1}".' -f ($challengeValues -join ' of '), $challenge))
                    $acmeValid = $false
                }
            }

            # DnsZone en DnsServer zijn alleen nodig voor DNS-01, maar mogen er altijd staan.
            $requiredKeys = @('DirectoryUrl')
            if ($challenge -eq 'Dns01') {
                $requiredKeys += 'DnsZone', 'DnsServer'
            }
            foreach ($key in 'DirectoryUrl', 'DnsZone', 'DnsServer') {
                $value = $data.Acme[$key]
                if (-not $data.Acme.ContainsKey($key)) {
                    if ($key -in $requiredKeys) {
                        $problems.Add(('Acme.{0} ontbreekt in de configuratie.' -f $key))
                        $acmeValid = $false
                    }
                }
                elseif ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) {
                    $problems.Add(('Acme.{0} moet een niet-lege tekst zijn.' -f $key))
                    $acmeValid = $false
                }
            }
            foreach ($key in $data.Acme.Keys) {
                if ($key -notin $acmeKeys) {
                    Write-Warning ('Onbekende sleutel Acme.{0} in {1} wordt genegeerd.' -f $key, $fullPath)
                }
            }
            if ($data.Acme.DirectoryUrl -is [string] -and $data.Acme.DirectoryUrl -and $data.Acme.DirectoryUrl -notmatch '^https://') {
                $problems.Add(('Acme.DirectoryUrl moet met https:// beginnen, maar is {0}.' -f $data.Acme.DirectoryUrl))
                $acmeValid = $false
            }
            if ($acmeValid) {
                $acme = [PSCustomObject]@{
                    DirectoryUrl = $data.Acme.DirectoryUrl
                    Challenge    = $challenge
                    DnsZone      = $data.Acme.DnsZone
                    DnsServer    = $data.Acme.DnsServer
                }
            }
        }
    }

    # Optioneel: AD CS als CA, met de configuratiestring van de CA.
    $adcs = $null
    if ($data.ContainsKey('Adcs')) {
        $adcsKeys = 'CertificationAuthority', 'Template', 'Server'
        if ($data.Adcs -isnot [hashtable]) {
            $problems.Add('Adcs moet een blok @{ ... } zijn met CertificationAuthority, en eventueel Template en Server.')
        }
        else {
            $adcsValid = $true
            $authority = $data.Adcs.CertificationAuthority
            if (-not $data.Adcs.ContainsKey('CertificationAuthority')) {
                $problems.Add('Adcs.CertificationAuthority ontbreekt in de configuratie.')
                $adcsValid = $false
            }
            elseif ($authority -isnot [string] -or $authority -notmatch '^[^\\]+\\[^\\]+$') {
                $problems.Add(('Adcs.CertificationAuthority moet <server>\<naam van de CA> zijn, maar is "{0}".' -f $authority))
                $adcsValid = $false
            }
            foreach ($key in 'Template', 'Server') {
                $value = $data.Adcs[$key]
                if ($data.Adcs.ContainsKey($key) -and ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value))) {
                    $problems.Add(('Adcs.{0} moet een niet-lege tekst zijn.' -f $key))
                    $adcsValid = $false
                }
            }
            foreach ($key in $data.Adcs.Keys) {
                if ($key -notin $adcsKeys) {
                    Write-Warning ('Onbekende sleutel Adcs.{0} in {1} wordt genegeerd.' -f $key, $fullPath)
                }
            }
            if ($adcsValid) {
                $adcs = [PSCustomObject]@{
                    CertificationAuthority = $authority
                    Template               = if ($data.Adcs.Template) { $data.Adcs.Template } else { 'WebServer' }
                    Server                 = if ($data.Adcs.Server) { $data.Adcs.Server } else { $authority.Split('\')[0] }
                }
            }
        }
    }

    # Optioneel: welke CA Invoke-CPCertificateRenewal gebruikt. Zonder: Acme.
    $provider = 'Acme'
    if ($data.ContainsKey('Provider')) {
        $providerValues = 'Acme', 'Adcs'
        if ($data.Provider -notin $providerValues) {
            $problems.Add(('Provider moet {0} zijn, maar is "{1}".' -f ($providerValues -join ' of '), $data.Provider))
        }
        else {
            $provider = $data.Provider
            if ($provider -eq 'Adcs' -and -not $data.ContainsKey('Adcs')) {
                $problems.Add('Provider Adcs heeft een blok Adcs nodig, met CertificationAuthority.')
            }
            elseif ($provider -eq 'Acme' -and -not $data.ContainsKey('Acme')) {
                $problems.Add('Provider Acme heeft een blok Acme nodig, met DirectoryUrl.')
            }
        }
    }

    # Optioneel: meldingen in Teams. Het webhook-adres zelf staat in een apart bestand,
    # zodat het geheim niet in de configuratie staat.
    $notification = $null
    if ($data.ContainsKey('Notification')) {
        $notificationKeys = 'TeamsWebhookFile', 'When'
        $whenValues = 'Always', 'OnChange', 'OnFailure'
        if ($data.Notification -isnot [hashtable]) {
            $problems.Add('Notification moet een blok @{ ... } zijn met TeamsWebhookFile en eventueel When.')
        }
        else {
            $notificationValid = $true
            $webhookFile = $data.Notification.TeamsWebhookFile
            if (-not $data.Notification.ContainsKey('TeamsWebhookFile')) {
                $problems.Add('Notification.TeamsWebhookFile ontbreekt in de configuratie.')
                $notificationValid = $false
            }
            elseif ($webhookFile -isnot [string] -or [string]::IsNullOrWhiteSpace($webhookFile)) {
                $problems.Add('Notification.TeamsWebhookFile moet een niet-leeg pad zijn.')
                $notificationValid = $false
            }

            $when = 'OnChange'
            if ($data.Notification.ContainsKey('When')) {
                $when = $data.Notification.When
                if ($when -notin $whenValues) {
                    $problems.Add(('Notification.When moet {0} zijn, maar is "{1}".' -f ($whenValues -join ', '), $when))
                    $notificationValid = $false
                }
            }
            foreach ($key in $data.Notification.Keys) {
                if ($key -notin $notificationKeys) {
                    Write-Warning ('Onbekende sleutel Notification.{0} in {1} wordt genegeerd.' -f $key, $fullPath)
                }
            }

            if ($notificationValid) {
                # %LOCALAPPDATA% en dergelijke invullen; een relatief pad geldt tegenover de map van de configuratie.
                $webhookFile = [Environment]::ExpandEnvironmentVariables($webhookFile)
                if (-not [System.IO.Path]::IsPathRooted($webhookFile)) {
                    $webhookFile = Join-Path -Path $configDirectory -ChildPath $webhookFile
                }
                $notification = [PSCustomObject]@{
                    TeamsWebhookFile = [System.IO.Path]::GetFullPath($webhookFile)
                    When             = $when
                }
            }
        }
    }

    # Optioneel: wat Find-CPTlsEndpoint scant als er geen bron opgegeven wordt.
    $discovery = $null
    if ($data.ContainsKey('Discovery')) {
        $discoveryKeys = 'ZoneName', 'DnsServer', 'Subnet', 'Port'
        if ($data.Discovery -isnot [hashtable]) {
            $problems.Add('Discovery moet een blok @{ ... } zijn met ZoneName en DnsServer, of Subnet.')
        }
        else {
            $discoveryValid = $true
            foreach ($key in 'ZoneName', 'DnsServer') {
                $value = $data.Discovery[$key]
                if ($data.Discovery.ContainsKey($key) -and ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value))) {
                    $problems.Add(('Discovery.{0} moet een niet-lege tekst zijn.' -f $key))
                    $discoveryValid = $false
                }
            }
            if ($data.Discovery.ContainsKey('ZoneName') -ne $data.Discovery.ContainsKey('DnsServer')) {
                $problems.Add('Discovery.ZoneName en Discovery.DnsServer horen samen.')
                $discoveryValid = $false
            }

            $subnets = @()
            if ($data.Discovery.ContainsKey('Subnet')) {
                $subnets = @($data.Discovery.Subnet)
                foreach ($range in $subnets) {
                    try {
                        $null = ConvertFrom-CPSubnet -Subnet $range
                    }
                    catch {
                        $problems.Add(('Discovery.Subnet: {0}' -f $_.Exception.Message))
                        $discoveryValid = $false
                    }
                }
            }
            if (-not $data.Discovery.ContainsKey('ZoneName') -and $subnets.Count -eq 0) {
                $problems.Add('Discovery heeft ZoneName en DnsServer nodig, of Subnet.')
                $discoveryValid = $false
            }

            $ports = @(443)
            if ($data.Discovery.ContainsKey('Port')) {
                $ports = @($data.Discovery.Port)
                if ($ports.Count -eq 0 -or @($ports | Where-Object { $_ -isnot [int] -or $_ -lt 1 -or $_ -gt 65535 }).Count -gt 0) {
                    $problems.Add('Discovery.Port moet een of meer poortnummers tussen 1 en 65535 bevatten.')
                    $discoveryValid = $false
                }
            }
            foreach ($key in $data.Discovery.Keys) {
                if ($key -notin $discoveryKeys) {
                    Write-Warning ('Onbekende sleutel Discovery.{0} in {1} wordt genegeerd.' -f $key, $fullPath)
                }
            }

            if ($discoveryValid) {
                $discovery = [PSCustomObject]@{
                    ZoneName  = $data.Discovery.ZoneName
                    DnsServer = $data.Discovery.DnsServer
                    Subnet    = [string[]]$subnets
                    Port      = [int[]]$ports
                }
            }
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
        Provider     = $provider
        Acme         = $acme
        Adcs         = $adcs
        Notification = $notification
        Discovery    = $discovery
    }
}
