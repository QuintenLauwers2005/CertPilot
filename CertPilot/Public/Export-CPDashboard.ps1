function Export-CPDashboard {
    <#
    .SYNOPSIS
        Schrijft een HTML-dashboard van de certificaten: tegels, een tijdlijn en een tabel.

    .DESCRIPTION
        Neemt de objecten van Test-CPCertificateExpiry aan uit de pipeline en schrijft
        een HTML-bestand met:

          - een tegel per status (Vervallen, Kritiek, Waarschuwing, OK) met het aantal;
          - een tijdlijn van de certificaten die binnen -TimelineDays vervallen, of al
            vervallen zijn;
          - het aantal certificaten per uitgever (CA, of self-signed);
          - een tabel met alle certificaten, die je sorteert door op een kolom te
            klikken, en filtert op status of met een zoekterm.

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

    .EXAMPLE
        Get-CPCertificateInventory -Credential $cred | Test-CPCertificateExpiry | Export-CPDashboard

        Schrijft certpilot-dashboard.html in ReportPath uit de configuratie.

    .EXAMPLE
        $status | Export-CPDashboard -Path .\reports -TimelineDays 90

        Schrijft het dashboard in .\reports, met een tijdlijn van 90 dagen.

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
        [int]$TimelineDays = 60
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
        if (-not $PSBoundParameters.ContainsKey('Path')) {
            $configurationParameters = @{}
            if ($PSBoundParameters.ContainsKey('ConfigurationPath')) {
                $configurationParameters.Path = $ConfigurationPath
            }
            try {
                $Path = (Import-CPConfiguration @configurationParameters).ReportPath
            }
            catch {
                throw ('Geef -Path op, of zet ReportPath in de configuratie. {0}' -f $_.Exception.Message)
            }
        }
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
  .track { background: #edf2f7; border-radius: 4px; height: 14px; overflow: hidden; }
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
  td.num { text-align: right; font-variant-numeric: tabular-nums; }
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
        if ($soon.Count -eq 0) {
            $null = $html.AppendLine(('<p class="empty">Geen enkel certificaat vervalt binnen {0} dagen.</p>' -f $TimelineDays))
        }
        foreach ($item in $soon) {
            $width = [math]::Round([math]::Max(0, $item.DaysRemaining) / $TimelineDays * 100, 1)
            $label = if ($item.DaysRemaining -lt 0) { 'vervallen sinds {0} d' -f (-$item.DaysRemaining) } else { '{0} dagen' -f $item.DaysRemaining }
            $name = if (@($item.Sites).Count -gt 0) { '{0} ({1})' -f $item.Subject, (@($item.Sites) -join ', ') } else { $item.Subject }
            $null = $html.AppendLine(('<div class="row"><div>{0}</div><div class="track"><div class="fill bar-{1}" style="width: {2}%"></div></div><div class="days">{3}</div></div>' -f
                    (& $encode $name), (& $encode $item.Status), $width.ToString([System.Globalization.CultureInfo]::InvariantCulture), (& $encode $label)))
        }
        $null = $html.AppendLine('</section>')

        # 3. Per uitgever.
        $byIssuer = @($sorted | Group-Object -Property { & $issuerName $_ } | Sort-Object -Property @{ Expression = 'Count'; Descending = $true }, Name)
        $null = $html.AppendLine('<section id="uitgevers">')
        $null = $html.AppendLine('<h2>Per uitgever</h2>')
        foreach ($group in $byIssuer) {
            $width = [math]::Round($group.Count / $sorted.Count * 100, 1)
            $null = $html.AppendLine(('<div class="row"><div>{0}</div><div class="track"><div class="fill bar-OK" style="width: {1}%; background: #3b5bdb"></div></div><div class="days">{2}</div></div>' -f
                    (& $encode $group.Name), $width.ToString([System.Globalization.CultureInfo]::InvariantCulture), $group.Count))
        }
        $null = $html.AppendLine('</section>')

        # 4. De tabel. data-sort geeft de waarde om op te sorteren, los van wat er staat.
        $null = $html.AppendLine('<section id="certificaten">')
        $null = $html.AppendLine('<h2>Alle certificaten</h2>')
        $null = $html.AppendLine('<div class="controls"><input id="zoek" type="search" placeholder="Zoek op naam, site of server"><select id="filter"><option value="">Alle statussen</option>')
        foreach ($status in $statuses) {
            $null = $html.AppendLine(('<option value="{0}">{0}</option>' -f $status))
        }
        $null = $html.AppendLine('</select></div>')
        $null = $html.AppendLine('<div class="wrap"><table id="tabel"><thead><tr><th data-type="text">Server</th><th data-type="text">Certificaat</th><th data-type="text">Sites</th><th data-type="text">Uitgever</th><th data-type="num">Vervaldatum</th><th data-type="num">Dagen</th><th data-type="text">Status</th></tr></thead><tbody>')
        foreach ($item in $sorted) {
            $sites = @($item.Sites) -join ', '
            $null = $html.AppendLine(('<tr class="status-{0}" data-status="{0}"><td>{1}</td><td>{2}</td><td>{3}</td><td>{4}</td><td class="num" data-sort="{5}">{6}</td><td class="num" data-sort="{7}">{7}</td><td class="status">{0}</td></tr>' -f
                    (& $encode $item.Status), (& $encode $item.ComputerName), (& $encode $item.Subject),
                    $(if ($sites) { & $encode $sites } else { '(geen)' }), (& $encode (& $issuerName $item)),
                    $item.NotAfter.ToString('yyyyMMddHHmm'), $item.NotAfter.ToString('yyyy-MM-dd'), [int]$item.DaysRemaining))
        }
        $null = $html.AppendLine('</tbody></table></div>')
        $null = $html.AppendLine('</section>')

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
