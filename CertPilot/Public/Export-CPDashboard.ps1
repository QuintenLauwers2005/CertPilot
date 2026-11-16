function Export-CPDashboard {
    <#
    .SYNOPSIS
        Schrijft een HTML-dashboard van de certificaten: tegels, een tijdlijn en een tabel.

    .DESCRIPTION
        Neemt de objecten van Test-CPCertificateExpiry aan uit de pipeline en schrijft
        een HTML-bestand met:

          - een tegel per status (Vervallen, Kritiek, Waarschuwing, OK) met het aantal;
          - een tijdlijn van de certificaten die binnen -TimelineDays vervallen, of al
            vervallen zijn, met een lijn waar Kritiek en Waarschuwing beginnen;
          - een trend: het aantal certificaten per status per dag, uit de
            CSV-rapporten van Export-CPReport in dezelfde map;
          - het aantal certificaten per uitgever (CA, of self-signed);
          - de laatste uitvoeringen van Invoke-CPAutoRenewal (de geplande taak), uit
            het logbestand;
          - een tabel met alle certificaten, die je sorteert door op een kolom te
            klikken, en filtert op status of met een zoekterm;
          - met -Scan: de gescande certificaten op servers die niet in Servers van de
            configuratie staan, en de self-signed certificaten.

        Het bestand heet altijd certpilot-dashboard.html en wordt bij elke uitvoering
        overschreven, zodat je het als bladwijzer kunt bewaren. De rapporten van
        Export-CPReport blijven er per uitvoering naast staan.

        Het bestand staat op zichzelf: CSS en JavaScript staan erin, en er wordt niets
        van internet geladen. Elke waarde uit een certificaat wordt HTML-gecodeerd,
        want een naam in een certificaat kan van iemand anders komen.

    .PARAMETER InputObject
        Een CertPilot.CertificateInventoryItem met een eigenschap Status (stuur de
        inventaris dus eerst door Test-CPCertificateExpiry).

    .PARAMETER Path
        De map voor het dashboard. Wordt aangemaakt als ze nog niet bestaat. Zonder
        -Path komt de map uit ReportPath in de configuratie.

    .PARAMETER ConfigurationPath
        Een configuratiebestand, voor ReportPath als -Path ontbreekt. Standaard
        Config\CertPilot.psd1 in de module.

    .PARAMETER TimelineDays
        Hoeveel dagen vooruit de tijdlijn kijkt. Standaard 60.

    .PARAMETER HistoryDays
        Hoeveel dagen terug de trend kijkt. Standaard 30.

    .PARAMETER Scan
        Resultaten van Find-CPTlsEndpoint, voor de sectie met wat CertPilot niet beheert.

    .PARAMETER LogPath
        De map met de logbestanden, voor de laatste uitvoeringen. Anders LogPath uit
        de configuratie. Zonder beide valt die sectie weg.

    .PARAMETER CriticalDays
        De drempel voor Kritiek, voor de lijn in de tijdlijn. Anders uit de
        configuratie, of 7.

    .PARAMETER WarningDays
        De drempel voor Waarschuwing, voor de lijn in de tijdlijn. Anders uit de
        configuratie, of 30.

    .EXAMPLE
        Get-CPCertificateInventory -Credential $cred | Test-CPCertificateExpiry | Export-CPDashboard

        Schrijft certpilot-dashboard.html in ReportPath uit de configuratie.

    .EXAMPLE
        $status | Export-CPDashboard -Path .\reports -TimelineDays 90

        Schrijft het dashboard in .\reports, met een tijdlijn van 90 dagen.

    .EXAMPLE
        $scan = Find-CPTlsEndpoint -Credential $cred
        $status | Export-CPDashboard -Scan $scan

        Voegt de certificaten uit de netwerkscan toe die CertPilot niet beheert.

    .EXAMPLE
        $status | Export-CPDashboard -Path .\reports | Invoke-Item

        Schrijft het dashboard en opent het in de standaardbrowser.

    .OUTPUTS
        System.IO.FileInfo: het HTML-bestand.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject,

        [Parameter(Position = 0)]
        [ValidateNotNullOrEmpty()]
        [ValidateScript({
                if (-not (Test-Path -Path $_ -IsValid)) {
                    throw "'$_' is geen geldig pad, of het station bestaat niet."
                }
                if (Test-Path -LiteralPath $_ -PathType Leaf) {
                    throw "'$_' is een bestand. Geef een map op."
                }
                $true
            })]
        [string]$Path,

        [ValidateNotNullOrEmpty()]
        [string]$ConfigurationPath,

        [ValidateRange(7, 730)]
        [int]$TimelineDays = 60,

        [ValidateRange(1, 365)]
        [int]$HistoryDays = 30,

        [AllowEmptyCollection()]
        [object[]]$Scan,

        [ValidateNotNullOrEmpty()]
        [string]$LogPath,

        [ValidateRange(1, 3650)]
        [int]$CriticalDays,

        [ValidateRange(1, 3650)]
        [int]$WarningDays
    )

    begin {
        $items = New-Object -TypeName 'System.Collections.Generic.List[object]'
    }

    process {
        if (-not (Test-CPInventoryItem -InputObject $InputObject)) {
            return
        }
        if (-not $InputObject.PSObject.Properties['Status']) {
            throw ('Het certificaat {0} op {1} heeft geen Status. Stuur de inventaris eerst door Test-CPCertificateExpiry.' -f $InputObject.Thumbprint, $InputObject.ComputerName)
        }
        $items.Add($InputObject)
    }

    end {
        # De configuratie geeft ReportPath, LogPath en de drempels, als ze er is.
        try {
            $configuration = Get-CPOptionalConfiguration -BoundParameters $PSBoundParameters
        }
        catch {
            if ($PSBoundParameters.ContainsKey('Path')) {
                throw
            }
            throw ('Geef -Path op, of zet ReportPath in de configuratie. {0}' -f $_.Exception.Message)
        }
        if (-not $PSBoundParameters.ContainsKey('Path')) {
            if (-not $configuration) {
                throw 'Geef -Path op, of zet ReportPath in de configuratie.'
            }
            $Path = $configuration.ReportPath
        }
        if (-not $PSBoundParameters.ContainsKey('LogPath') -and $configuration -and $configuration.LogPath) {
            $LogPath = $configuration.LogPath
        }
        $thresholds = Get-CPExpiryThreshold -BoundParameters $PSBoundParameters -Configuration $configuration
        $critical = if ($thresholds.ContainsKey('CriticalDays')) { $thresholds.CriticalDays } else { 7 }
        $warning = if ($thresholds.ContainsKey('WarningDays')) { $thresholds.WarningDays } else { 30 }
        $directory = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)

        if ($items.Count -eq 0) {
            Write-Warning 'Geen certificaten ontvangen; er is geen dashboard geschreven.'
            return
        }

        $timestamp = Get-Date
        $statuses = 'Vervallen', 'Kritiek', 'Waarschuwing', 'OK'
        $sorted = @($items | Sort-Object -Property DaysRemaining, ComputerName, Subject)
        $encode = { param($value) [System.Net.WebUtility]::HtmlEncode([string]$value) }
        # De uitgever kort: de CN, of Self-signed als uitgever en onderwerp gelijk zijn.
        $issuerName = {
            param($item)
            if ($item.Issuer -and $item.Issuer -eq $item.Subject) { 'Self-signed' }
            elseif ([string]$item.Issuer -match 'CN=([^,]+)') { $Matches[1].Trim() }
            elseif ($item.Issuer) { [string]$item.Issuer }
            else { 'Onbekend' }
        }

        $invariant = [System.Globalization.CultureInfo]::InvariantCulture
        $percent = { param($part, $whole) ([math]::Round($part / $whole * 100, 1)).ToString($invariant) }

        # Trend: per dag het laatste rapport van Export-CPReport, de laatste HistoryDays dagen.
        $trend = @()
        if (Test-Path -LiteralPath $directory -PathType Container) {
            $since = $timestamp.Date.AddDays(-$HistoryDays)
            $reports = foreach ($file in Get-ChildItem -LiteralPath $directory -Filter 'certpilot-rapport-*.csv' -File) {
                if ($file.Name -match '^certpilot-rapport-(\d{4}-\d{2}-\d{2})-(\d{6})\.csv$') {
                    $day = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd', $invariant)
                    if ($day -ge $since) {
                        [PSCustomObject]@{ Day = $day; Time = $Matches[2]; File = $file }
                    }
                }
            }
            $trend = @(foreach ($group in ($reports | Group-Object -Property Day | Sort-Object -Property { [datetime]$_.Group[0].Day })) {
                    $latest = $group.Group | Sort-Object -Property Time | Select-Object -Last 1
                    try {
                        # Komma of puntkomma, naargelang -Delimiter bij Export-CPReport.
                        $header = Get-Content -LiteralPath $latest.File.FullName -TotalCount 1
                        $delimiter = if ($header -match ';' -and $header -notmatch ',') { ';' } else { ',' }
                        $rows = @(Import-Csv -LiteralPath $latest.File.FullName -Delimiter $delimiter)
                        $counts = [ordered]@{}
                        foreach ($status in $statuses) {
                            $counts[$status] = @($rows | Where-Object { $_.Status -eq $status }).Count
                        }
                        [PSCustomObject]@{ Day = $latest.Day; Counts = $counts; Total = $rows.Count }
                    }
                    catch {
                        Write-Verbose ('Rapport {0} overgeslagen: {1}' -f $latest.File.Name, $_.Exception.Message)
                    }
                })
        }

        # Laatste uitvoeringen: de samenvatting die Invoke-CPAutoRenewal in het log schrijft.
        $runs = @()
        if ($LogPath -and (Test-Path -LiteralPath $LogPath -PathType Container)) {
            $pattern = '^(?<time>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) \[\w+\] Automatische vernieuwing klaar: (?<total>\d+) certificaten, (?<todo>\d+) te vernieuwen, (?<done>\d+) geinstalleerd, (?<failed>\d+) mislukt'
            $runs = @(Get-ChildItem -LiteralPath $LogPath -Filter 'certpilot-*.log' -File | Sort-Object -Property Name |
                    ForEach-Object { Get-Content -LiteralPath $_.FullName } |
                    ForEach-Object {
                        if ($_ -match $pattern) {
                            [PSCustomObject]@{ Time = $Matches.time; Total = [int]$Matches.total; ToRenew = [int]$Matches.todo; Installed = [int]$Matches.done; Failed = [int]$Matches.failed }
                        }
                    } | Select-Object -Last 10)
            [array]::Reverse($runs)
        }

        $html = New-Object -TypeName System.Text.StringBuilder
        $null = $html.AppendLine('<!DOCTYPE html>')
        $null = $html.AppendLine('<html lang="nl">')
        $null = $html.AppendLine('<head>')
        $null = $html.AppendLine('<meta charset="utf-8">')
        # Niets van buiten laden, ook niet als er toch iets in een waarde zou glippen.
        $null = $html.AppendLine('<meta http-equiv="Content-Security-Policy" content="default-src ''none''; style-src ''unsafe-inline''; script-src ''unsafe-inline''">')
        $null = $html.AppendLine('<meta name="viewport" content="width=device-width, initial-scale=1">')
        $null = $html.AppendLine('<title>CertPilot - dashboard</title>')
        $null = $html.AppendLine(@'
<style>
  :root { --text: #1f2933; --muted: #52606d; --line: #d9e2ec; --panel: #ffffff; --page: #f5f7fa; --head: #2f3e4e; }
  * { box-sizing: border-box; }
  body { font-family: "Segoe UI", Arial, sans-serif; margin: 0; padding: 24px; background: var(--page); color: var(--text); }
  h1 { font-size: 1.6em; margin: 0 0 4px 0; }
  h2 { font-size: 1.15em; margin: 0 0 12px 0; }
  p.meta { color: var(--muted); margin: 0 0 20px 0; }
  section { background: var(--panel); border: 1px solid var(--line); border-radius: 8px; padding: 16px 20px; margin-bottom: 20px; }
  .tiles { display: grid; grid-template-columns: repeat(auto-fit, minmax(160px, 1fr)); gap: 12px; margin-bottom: 20px; }
  .tile { border-radius: 8px; padding: 14px 18px; border: 1px solid var(--line); }
  .tile .count { font-size: 2.2em; font-weight: 700; line-height: 1.1; }
  .tile .label { font-weight: 600; }
  .status-Vervallen { background: #f8d7da; color: #842029; }
  .status-Kritiek { background: #ffe3c2; color: #8a3b00; }
  .status-Waarschuwing { background: #fff3bf; color: #6b5300; }
  .status-OK { background: #d3f9d8; color: #1b5e20; }
  .bar-Vervallen { background: #c92a2a; }
  .bar-Kritiek { background: #e8590c; }
  .bar-Waarschuwing { background: #f0b400; }
  .bar-OK { background: #2f9e44; }
  .row { display: grid; grid-template-columns: minmax(180px, 2fr) 5fr minmax(110px, 1fr); gap: 12px; align-items: center; padding: 4px 0; }
  .track { background: #edf2f7; border-radius: 4px; height: 14px; overflow: hidden; position: relative; }
  .marker { position: absolute; top: 0; bottom: 0; width: 2px; background: #1f2933; opacity: 0.55; }
  .legend { color: var(--muted); margin: -6px 0 10px 0; font-size: 0.9em; }
  .legend span { display: inline-block; margin-right: 14px; }
  .swatch { display: inline-block; width: 10px; height: 10px; border-radius: 2px; margin-right: 4px; vertical-align: middle; }
  .trend { display: flex; align-items: flex-end; gap: 4px; height: 150px; padding-top: 8px; overflow-x: auto; }
  .day { display: flex; flex-direction: column; align-items: center; min-width: 28px; flex: 1; }
  .stack { width: 100%; max-width: 36px; display: flex; flex-direction: column; justify-content: flex-end; }
  .stack div { width: 100%; }
  .daylabel { font-size: 0.75em; color: var(--muted); margin-top: 4px; white-space: nowrap; }
  td.failed { color: #842029; font-weight: 600; }
  .fill { height: 100%; border-radius: 4px; min-width: 3px; }
  .days { text-align: right; color: var(--muted); font-variant-numeric: tabular-nums; }
  .empty { color: var(--muted); }
  .controls { display: flex; flex-wrap: wrap; gap: 12px; margin-bottom: 12px; }
  .controls input, .controls select { padding: 6px 10px; border: 1px solid var(--line); border-radius: 6px; font: inherit; }
  .controls input { min-width: 240px; }
  table { border-collapse: collapse; width: 100%; }
  th, td { border-bottom: 1px solid var(--line); padding: 6px 10px; text-align: left; vertical-align: top; }
  th { background: var(--head); color: #fff; cursor: pointer; user-select: none; white-space: nowrap; }
  th.sorted-asc::after { content: " \25B2"; }
  th.sorted-desc::after { content: " \25BC"; }
  td.num, th.num { text-align: right; font-variant-numeric: tabular-nums; }
  td.status { font-weight: 600; }
  .wrap { overflow-x: auto; }
</style>
'@)
        $null = $html.AppendLine('</head>')
        $null = $html.AppendLine('<body>')
        $null = $html.AppendLine('<h1>CertPilot - dashboard</h1>')
        # Niet ForEach-Object ComputerName: die vorm toont met -WhatIf een melding per object.
        $servers = @($sorted | ForEach-Object { $_.ComputerName } | Sort-Object -Unique)
        $null = $html.AppendLine(('<p class="meta">Bijgewerkt op {0}: {1} certificaten op {2} server(s).</p>' -f
                $timestamp.ToString('yyyy-MM-dd HH:mm'), $sorted.Count, $servers.Count))

        # 1. Tegels per status.
        $null = $html.AppendLine('<div class="tiles">')
        foreach ($status in $statuses) {
            $count = @($sorted | Where-Object Status -eq $status).Count
            $null = $html.AppendLine(('<div class="tile status-{0}" data-status="{0}"><div class="count">{1}</div><div class="label">{0}</div></div>' -f $status, $count))
        }
        $null = $html.AppendLine('</div>')

        # 2. Tijdlijn: wat binnen TimelineDays vervalt, de meest dringende eerst.
        $soon = @($sorted | Where-Object { $_.DaysRemaining -le $TimelineDays })
        $null = $html.AppendLine('<section id="tijdlijn">')
        $null = $html.AppendLine(('<h2>Vervalt binnen {0} dagen</h2>' -f $TimelineDays))
        $markers = ''
        $legend = @()
        foreach ($threshold in @(@{ Days = $critical; Name = 'Kritiek' }, @{ Days = $warning; Name = 'Waarschuwing' })) {
            if ($threshold.Days -le $TimelineDays) {
                $markers += '<div class="marker" style="left: {0}%"></div>' -f (& $percent $threshold.Days $TimelineDays)
                $legend += '<span>| {0}: minder dan {1} dagen</span>' -f $threshold.Name, $threshold.Days
            }
        }
        if ($legend) {
            $null = $html.AppendLine(('<p class="legend">{0}</p>' -f ($legend -join '')))
        }
        if ($soon.Count -eq 0) {
            $null = $html.AppendLine(('<p class="empty">Geen enkel certificaat vervalt binnen {0} dagen.</p>' -f $TimelineDays))
        }
        foreach ($item in $soon) {
            $width = [math]::Round([math]::Max(0, $item.DaysRemaining) / $TimelineDays * 100, 1)
            $label = if ($item.DaysRemaining -lt 0) { 'vervallen sinds {0} d' -f (-$item.DaysRemaining) } else { '{0} dagen' -f $item.DaysRemaining }
            $name = if (@($item.Sites).Count -gt 0) { '{0} ({1})' -f $item.Subject, (@($item.Sites) -join ', ') } else { $item.Subject }
            $null = $html.AppendLine(('<div class="row"><div>{0}</div><div class="track"><div class="fill bar-{1}" style="width: {2}%"></div>{4}</div><div class="days">{3}</div></div>' -f
                    (& $encode $name), (& $encode $item.Status), $width.ToString($invariant), (& $encode $label), $markers))
        }
        $null = $html.AppendLine('</section>')

        # 3. Trend per dag, als gestapelde staven.
        $null = $html.AppendLine('<section id="trend">')
        $null = $html.AppendLine(('<h2>Trend, laatste {0} dagen</h2>' -f $HistoryDays))
        if ($trend.Count -eq 0) {
            $null = $html.AppendLine(('<p class="empty">Nog geen rapporten van Export-CPReport in de laatste {0} dagen.</p>' -f $HistoryDays))
        }
        else {
            $null = $html.AppendLine(('<p class="legend">{0}</p>' -f (@($statuses | ForEach-Object { '<span><i class="swatch bar-{0}"></i>{0}</span>' -f $_ }) -join '')))
            $highest = [math]::Max(1, ($trend | Measure-Object -Property Total -Maximum).Maximum)
            $null = $html.AppendLine('<div class="trend">')
            foreach ($day in $trend) {
                $tooltip = '{0}: {1}' -f $day.Day.ToString('yyyy-MM-dd'), (@($statuses | ForEach-Object { '{0} {1}' -f $day.Counts[$_], $_ }) -join ', ')
                $segments = @(foreach ($status in $statuses) {
                        if ($day.Counts[$status] -gt 0) {
                            '<div class="bar-{0}" style="height: {1}px"></div>' -f $status, [math]::Max(2, [math]::Round($day.Counts[$status] / $highest * 120))
                        }
                    }) -join ''
                $null = $html.AppendLine(('<div class="day" title="{0}"><div class="stack">{1}</div><div class="daylabel">{2}</div></div>' -f
                        (& $encode $tooltip), $segments, $day.Day.ToString('dd/MM')))
            }
            $null = $html.AppendLine('</div>')
        }
        $null = $html.AppendLine('</section>')

        # 4. Per uitgever.
        $byIssuer = @($sorted | Group-Object -Property { & $issuerName $_ } | Sort-Object -Property @{ Expression = 'Count'; Descending = $true }, Name)
        $null = $html.AppendLine('<section id="uitgevers">')
        $null = $html.AppendLine('<h2>Per uitgever</h2>')
        foreach ($group in $byIssuer) {
            $width = [math]::Round($group.Count / $sorted.Count * 100, 1)
            $null = $html.AppendLine(('<div class="row"><div>{0}</div><div class="track"><div class="fill bar-OK" style="width: {1}%; background: #3b5bdb"></div></div><div class="days">{2}</div></div>' -f
                    (& $encode $group.Name), $width.ToString($invariant), $group.Count))
        }
        $null = $html.AppendLine('</section>')

        # 5. Laatste uitvoeringen van de geplande taak (Invoke-CPAutoRenewal).
        if ($LogPath) {
            $null = $html.AppendLine('<section id="uitvoeringen">')
            $null = $html.AppendLine('<h2>Laatste automatische vernieuwingen</h2>')
            if ($runs.Count -eq 0) {
                $null = $html.AppendLine('<p class="empty">Nog geen automatische vernieuwing in het log.</p>')
            }
            else {
                $null = $html.AppendLine('<div class="wrap"><table><thead><tr><th>Tijdstip</th><th class="num">Certificaten</th><th class="num">Te vernieuwen</th><th class="num">Geinstalleerd</th><th class="num">Mislukt</th></tr></thead><tbody>')
                foreach ($run in $runs) {
                    $null = $html.AppendLine(('<tr><td>{0}</td><td class="num">{1}</td><td class="num">{2}</td><td class="num">{3}</td><td class="num{4}">{5}</td></tr>' -f
                            (& $encode $run.Time), $run.Total, $run.ToRenew, $run.Installed, $(if ($run.Failed -gt 0) { ' failed' } else { '' }), $run.Failed))
                }
                $null = $html.AppendLine('</tbody></table></div>')
            }
            $null = $html.AppendLine('</section>')
        }

        # 6. De tabel. data-sort geeft de waarde om op te sorteren, los van wat er staat.
        $null = $html.AppendLine('<section id="certificaten">')
        $null = $html.AppendLine('<h2>Alle certificaten</h2>')
        $null = $html.AppendLine('<div class="controls"><input id="zoek" type="search" placeholder="Zoek op naam, site of server"><select id="filter"><option value="">Alle statussen</option>')
        foreach ($status in $statuses) {
            $null = $html.AppendLine(('<option value="{0}">{0}</option>' -f $status))
        }
        $null = $html.AppendLine('</select></div>')
        $null = $html.AppendLine('<div class="wrap"><table id="tabel"><thead><tr><th data-type="text">Server</th><th data-type="text">Certificaat</th><th data-type="text">Sites</th><th data-type="text">Uitgever</th><th class="num" data-type="num">Vervaldatum</th><th class="num" data-type="num">Dagen</th><th data-type="text">Status</th></tr></thead><tbody>')
        foreach ($item in $sorted) {
            $sites = @($item.Sites) -join ', '
            $null = $html.AppendLine(('<tr class="status-{0}" data-status="{0}"><td>{1}</td><td>{2}</td><td>{3}</td><td>{4}</td><td class="num" data-sort="{5}">{6}</td><td class="num" data-sort="{7}">{7}</td><td class="status">{0}</td></tr>' -f
                    (& $encode $item.Status), (& $encode $item.ComputerName), (& $encode $item.Subject),
                    $(if ($sites) { & $encode $sites } else { '(geen)' }), (& $encode (& $issuerName $item)),
                    $item.NotAfter.ToString('yyyyMMddHHmm'), $item.NotAfter.ToString('yyyy-MM-dd'), [int]$item.DaysRemaining))
        }
        $null = $html.AppendLine('</tbody></table></div>')
        $null = $html.AppendLine('</section>')

        # 7. Uit de netwerkscan: wat CertPilot niet beheert, en wat self-signed is.
        if ($PSBoundParameters.ContainsKey('Scan')) {
            $scanned = @($Scan | Where-Object { $_ -and $_.Thumbprint })
            $attention = @($scanned | Where-Object { $_.InConfiguration -eq $false -or $_.SelfSigned -eq $true } |
                    Sort-Object -Property @{ Expression = { [bool]$_.InConfiguration } }, DaysRemaining, ComputerName, Port)
            $null = $html.AppendLine('<section id="scan">')
            $null = $html.AppendLine('<h2>Uit de netwerkscan</h2>')
            $null = $html.AppendLine(('<p class="meta">{0} eindpunt(en) met een certificaat gescand; {1} niet op een server uit de configuratie, {2} self-signed.</p>' -f
                    $scanned.Count, @($scanned | Where-Object { $_.InConfiguration -eq $false }).Count, @($scanned | Where-Object { $_.SelfSigned -eq $true }).Count))
            if ($attention.Count -gt 0) {
                $null = $html.AppendLine('<div class="wrap"><table><thead><tr><th>Server</th><th>Adres</th><th class="num">Poort</th><th>Certificaat</th><th>Uitgever</th><th class="num">Dagen</th><th>Status</th><th>Opmerking</th></tr></thead><tbody>')
                foreach ($endpoint in $attention) {
                    $remarks = @(
                        if ($endpoint.InConfiguration -eq $false) { 'niet in Servers' }
                        if ($endpoint.SelfSigned -eq $true) { 'self-signed' }
                    ) -join ', '
                    $null = $html.AppendLine(('<tr class="status-{0}"><td>{1}</td><td>{2}</td><td class="num">{3}</td><td>{4}</td><td>{5}</td><td class="num">{6}</td><td class="status">{0}</td><td>{7}</td></tr>' -f
                            (& $encode $endpoint.Status), (& $encode $endpoint.ComputerName), (& $encode $endpoint.Address), [int]$endpoint.Port,
                            (& $encode $endpoint.Subject), (& $encode (& $issuerName $endpoint)), (& $encode $endpoint.DaysRemaining), (& $encode $remarks)))
                }
                $null = $html.AppendLine('</tbody></table></div>')
            }
            $null = $html.AppendLine('</section>')
        }

        $null = $html.AppendLine(@'
<script>
(function () {
  var table = document.getElementById('tabel');
  var rows = Array.prototype.slice.call(table.tBodies[0].rows);
  var search = document.getElementById('zoek');
  var filter = document.getElementById('filter');
  function apply() {
    var text = search.value.toLowerCase();
    var status = filter.value;
    rows.forEach(function (row) {
      var show = (!status || row.getAttribute('data-status') === status) &&
        (!text || row.textContent.toLowerCase().indexOf(text) !== -1);
      row.style.display = show ? '' : 'none';
    });
  }
  search.addEventListener('input', apply);
  filter.addEventListener('change', apply);
  var headers = table.tHead.rows[0].cells;
  Array.prototype.forEach.call(headers, function (th, index) {
    th.addEventListener('click', function () {
      var ascending = !th.classList.contains('sorted-asc');
      Array.prototype.forEach.call(headers, function (h) { h.classList.remove('sorted-asc', 'sorted-desc'); });
      th.classList.add(ascending ? 'sorted-asc' : 'sorted-desc');
      var numeric = th.getAttribute('data-type') === 'num';
      rows.sort(function (a, b) {
        var x = a.cells[index], y = b.cells[index];
        var vx = x.getAttribute('data-sort') || x.textContent, vy = y.getAttribute('data-sort') || y.textContent;
        var result = numeric ? (Number(vx) - Number(vy)) : vx.localeCompare(vy);
        return ascending ? result : -result;
      });
      rows.forEach(function (row) { table.tBodies[0].appendChild(row); });
    });
  });
})();
</script>
'@)
        $null = $html.AppendLine('</body>')
        $null = $html.AppendLine('</html>')

        if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
            if ($PSCmdlet.ShouldProcess($directory, 'Map aanmaken')) {
                New-Item -Path $directory -ItemType Directory -Force -ErrorAction Stop -WhatIf:$false -Confirm:$false | Out-Null
            }
        }

        $dashboardPath = Join-Path -Path $directory -ChildPath 'certpilot-dashboard.html'
        if ($PSCmdlet.ShouldProcess($dashboardPath, 'Dashboard schrijven')) {
            Set-Content -LiteralPath $dashboardPath -Value $html.ToString() -Encoding utf8 -NoNewline -ErrorAction Stop -WhatIf:$false -Confirm:$false
            Write-CPLog -Level Info -Message ('Dashboard geschreven: {0} ({1} certificaten)' -f $dashboardPath, $sorted.Count)
            Get-Item -LiteralPath $dashboardPath
        }
    }
}
