function Export-CPReport {
    <#
    .SYNOPSIS
        Schrijft een CSV- en een HTML-rapport van de certificaten en hun status.

    .DESCRIPTION
        Neemt de objecten van Test-CPCertificateExpiry aan uit de pipeline. Schrijft
        een CSV voor verdere verwerking en een HTML-rapport om te lezen. Beide staan
        gesorteerd op het aantal resterende dagen, zodat de meest dringende
        certificaten bovenaan staan. In het HTML-rapport krijgt elke status een kleur.

        De bestanden heten certpilot-rapport-<datum>-<tijd>.csv en .html, zodat een
        nieuw rapport een ouder nooit overschrijft.

    .PARAMETER InputObject
        Een object van het type CertPilot.CertificateInventoryItem met een eigenschap
        Status. Stuur de inventaris dus eerst door Test-CPCertificateExpiry.

    .PARAMETER Path
        De map voor de rapporten. Wordt aangemaakt als ze nog niet bestaat. Zonder
        -Path komt de map uit ReportPath in de configuratie.

    .PARAMETER ConfigurationPath
        Een configuratiebestand, voor ReportPath als -Path ontbreekt. Standaard
        Config\CertPilot.psd1 in de module.

    .PARAMETER Delimiter
        Scheidingsteken in de CSV. Gebruik ';' als Excel met een Belgische of
        Nederlandse taalinstelling alles in een kolom toont.

    .EXAMPLE
        Get-CPCertificateInventory -ComputerName 192.168.56.20 -Credential $cred |
            Test-CPCertificateExpiry |
            Export-CPReport -Path C:\CertPilot\reports

        Maakt een CSV- en een HTML-rapport in C:\CertPilot\reports.

    .EXAMPLE
        $inventaris | Test-CPCertificateExpiry | Export-CPReport -Path .\reports -Delimiter ';'

        Maakt een CSV die Excel met een Belgische taalinstelling meteen in kolommen opent.

    .EXAMPLE
        $inventaris | Test-CPCertificateExpiry | Export-CPReport -Path .\reports -WhatIf

        Toont welke bestanden geschreven zouden worden, zonder iets te schrijven.

    .OUTPUTS
        System.IO.FileInfo: het CSV- en het HTML-bestand.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.IO.FileInfo])]
    param(
        # Het type wordt in process gecontroleerd, met Test-CPInventoryItem.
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

        [char]$Delimiter = ','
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
            Write-Warning 'Geen certificaten ontvangen; er is geen rapport geschreven.'
            return
        }

        $sorted = @($items | Sort-Object -Property DaysRemaining, ComputerName, Subject)
        $timestamp = Get-Date
        $baseName = 'certpilot-rapport-{0}' -f $timestamp.ToString('yyyy-MM-dd-HHmmss')
        $csvPath = Join-Path -Path $directory -ChildPath "$baseName.csv"
        $htmlPath = Join-Path -Path $directory -ChildPath "$baseName.html"

        # Sites en DnsNames zijn lijsten. In een CSV of HTML-tabel zou dat
        # System.String[] worden, dus voegen we ze samen tot een tekst.
        $csvRows = foreach ($item in $sorted) {
            [PSCustomObject]@{
                ComputerName  = $item.ComputerName
                Subject       = $item.Subject
                Sites         = @($item.Sites) -join ', '
                NotAfter      = $item.NotAfter.ToString('yyyy-MM-dd HH:mm:ss')
                DaysRemaining = $item.DaysRemaining
                Status        = $item.Status
                Thumbprint    = $item.Thumbprint
                DnsNames      = @($item.DnsNames) -join ', '
                Issuer        = $item.Issuer
            }
        }

        $htmlRows = foreach ($item in $sorted) {
            $sites = @($item.Sites) -join ', '
            [PSCustomObject][ordered]@{
                'Server'          = $item.ComputerName
                'Certificaat'     = $item.Subject
                'Sites'           = if ($sites) { $sites } else { '(geen)' }
                'Vervaldatum'     = $item.NotAfter.ToString('yyyy-MM-dd')
                'Dagen resterend' = $item.DaysRemaining
                'Status'          = $item.Status
            }
        }

        $counts = foreach ($status in 'Vervallen', 'Kritiek', 'Waarschuwing', 'OK') {
            $number = @($sorted | Where-Object Status -eq $status).Count
            '<span class="badge status-{0}">{1} {0}</span>' -f $status, $number
        }

        $head = @'
<meta charset="utf-8">
<title>CertPilot - certificaatrapport</title>
<style>
  body { font-family: "Segoe UI", Arial, sans-serif; margin: 2em; color: #222; }
  h1 { font-size: 1.5em; margin-bottom: 0.2em; }
  p.summary { margin: 0.5em 0 1.5em 0; }
  table { border-collapse: collapse; }
  th, td { border: 1px solid #ccc; padding: 6px 12px; text-align: left; }
  th { background: #2f3e4e; color: #fff; }
  .badge { display: inline-block; padding: 2px 10px; margin-right: 6px; border-radius: 10px; font-weight: bold; }
  td.status { font-weight: bold; }
  .status-Vervallen { background: #f5c2c7; color: #842029; }
  .status-Kritiek { background: #ffd8a8; color: #8a3b00; }
  .status-Waarschuwing { background: #fff3bf; color: #6b5300; }
  .status-OK { background: #d3f9d8; color: #1b5e20; }
</style>
'@
        $preContent = '<h1>CertPilot - certificaatrapport</h1><p class="summary">Gemaakt op {0}: {1} certificaten. {2}</p>' -f `
            $timestamp.ToString('yyyy-MM-dd HH:mm'), $sorted.Count, ($counts -join ' ')

        # ConvertTo-Html zet elke rij op een eigen regel, met Status als laatste cel.
        # Die rij krijgt een klasse, zodat de CSS ze kan kleuren.
        $html = $htmlRows | ConvertTo-Html -Head $head -PreContent $preContent | ForEach-Object {
            $_ -replace '^<tr>(?<cells>.*)<td>(?<status>Vervallen|Kritiek|Waarschuwing|OK)</td></tr>$',
            '<tr class="status-${status}">${cells}<td class="status">${status}</td></tr>'
        }

        if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
            if ($PSCmdlet.ShouldProcess($directory, 'Map aanmaken')) {
                New-Item -Path $directory -ItemType Directory -Force -ErrorAction Stop -WhatIf:$false -Confirm:$false | Out-Null
            }
        }

        if ($PSCmdlet.ShouldProcess($csvPath, 'CSV-rapport schrijven')) {
            $csvRows | Export-Csv -LiteralPath $csvPath -Delimiter $Delimiter -NoTypeInformation -Encoding utf8BOM -ErrorAction Stop -WhatIf:$false -Confirm:$false
            Write-CPLog -Level Info -Message ('CSV-rapport geschreven: {0} ({1} certificaten)' -f $csvPath, $sorted.Count)
            Get-Item -LiteralPath $csvPath
        }

        if ($PSCmdlet.ShouldProcess($htmlPath, 'HTML-rapport schrijven')) {
            Set-Content -LiteralPath $htmlPath -Value $html -Encoding utf8 -ErrorAction Stop -WhatIf:$false -Confirm:$false
            Write-CPLog -Level Info -Message ('HTML-rapport geschreven: {0}' -f $htmlPath)
            Get-Item -LiteralPath $htmlPath
        }
    }
}
