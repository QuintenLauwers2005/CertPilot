function Send-CPTeamsNotification {
    <#
    .SYNOPSIS
        Plaatst een kaart in een Teams-kanaal via een webhook van Teams Workflows.
    .DESCRIPTION
        Leest het webhook-adres uit een bestand en stuurt een Adaptive Card met een
        titel, een reeks gegevens (FactSet) en eventueel een lijst met details.

        Een melding is nooit de taak zelf. Daarom gooit deze functie geen fout: lukt
        het niet, dan volgt een waarschuwing en een regel in het log, en geeft ze
        $false terug. Het webhook-adres komt nooit in het log of in een melding, want
        wie het adres kent, kan in het kanaal posten.

        De sjabloon "Send webhook alerts to a channel" van Teams Workflows verwacht een
        bericht met attachments van het type application/vnd.microsoft.card.adaptive.

        Bij een netwerkfout (geen verbinding, naam niet gevonden, time-out) of een fout
        aan de kant van Teams (429 of 5xx) probeert de functie het opnieuw, na de
        pauzes uit RetrySeconds. Een fout als 400 of 404 komt niet vanzelf goed: die
        wordt meteen gemeld.
    .PARAMETER WebhookFile
        Het bestand met het webhook-adres.
    .PARAMETER Title
        De titel van de kaart.
    .PARAMETER Style
        De kleur van de titel: Good (groen), Warning (oranje) of Attention (rood).
    .PARAMETER Fact
        De gegevens op de kaart, als naam en waarde, in deze volgorde.
    .PARAMETER Detail
        Regels met details, bijvoorbeeld de mislukte certificaten. Maximaal 10 worden getoond.
    .PARAMETER Footer
        Een kleine regel onderaan, bijvoorbeeld het pad naar het rapport.
    .PARAMETER RetrySeconds
        De pauzes voor een nieuwe poging, in seconden. Standaard 10 en 30: in totaal
        drie pogingen. Een lege lijst: maar een poging, bijvoorbeeld voor een testmelding.
    .OUTPUTS
        $true als de melding verstuurd is, anders $false.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$WebhookFile,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Title,

        [ValidateSet('Good', 'Warning', 'Attention')]
        [string]$Style = 'Good',

        # IDictionary in plaats van OrderedDictionary: Pester 5 schrijft dat laatste in zijn mock
        # als [ordered], en dat is geen geldig type. Geef [ordered]@{...} mee voor een vaste volgorde.
        [System.Collections.IDictionary]$Fact,

        [string[]]$Detail = @(),

        [string]$Footer,

        [ValidateRange(0, 300)]
        [int[]]$RetrySeconds = @(10, 30)
    )

    $maxDetails = 10

    try {
        if (-not (Test-Path -LiteralPath $WebhookFile -PathType Leaf)) {
            throw ('het bestand met het webhook-adres bestaat niet: {0}' -f $WebhookFile)
        }
        $url = (Get-Content -LiteralPath $WebhookFile -Raw -ErrorAction Stop).Trim()
        if ($url -notmatch '^https://\S+$') {
            # Bewust zonder de inhoud van het bestand: dat kan het geheime adres zijn.
            throw ('{0} bevat geen geldig webhook-adres (het moet met https:// beginnen)' -f $WebhookFile)
        }

        $body = [System.Collections.Generic.List[object]]::new()
        $body.Add(@{ type = 'TextBlock'; text = $Title; weight = 'Bolder'; size = 'Medium'; color = $Style; wrap = $true })
        $body.Add(@{ type = 'TextBlock'; text = (Get-Date -Format 'yyyy-MM-dd HH:mm'); isSubtle = $true; spacing = 'None' })
        if ($Fact -and $Fact.Count -gt 0) {
            # Een FactSet verwacht tekst; getallen worden dus omgezet.
            $facts = foreach ($name in $Fact.Keys) { @{ title = [string]$name; value = [string]$Fact[$name] } }
            $body.Add(@{ type = 'FactSet'; facts = @($facts) })
        }
        if ($Detail.Count -gt 0) {
            $shown = @($Detail | Select-Object -First $maxDetails)
            if ($Detail.Count -gt $maxDetails) {
                $shown += ('... en nog {0}' -f ($Detail.Count - $maxDetails))
            }
            foreach ($line in $shown) {
                $body.Add(@{ type = 'TextBlock'; text = '- ' + $line; wrap = $true; spacing = 'Small' })
            }
        }
        if ($Footer) {
            $body.Add(@{ type = 'TextBlock'; text = $Footer; isSubtle = $true; size = 'Small'; wrap = $true })
        }

        $message = @{
            type        = 'message'
            attachments = @(@{
                    contentType = 'application/vnd.microsoft.card.adaptive'
                    content     = @{
                        '$schema' = 'http://adaptivecards.io/schemas/adaptive-card.json'
                        type      = 'AdaptiveCard'
                        version   = '1.4'
                        body      = @($body)
                    }
                })
        }
        $json = $message | ConvertTo-Json -Depth 10

        $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
        $attempt = 0
        while ($true) {
            try {
                $null = Invoke-RestMethod -Uri $url -Method Post -ContentType 'application/json; charset=utf-8' `
                    -Body $bytes -TimeoutSec 30 -ErrorAction Stop
                break
            }
            catch {
                if ($attempt -ge $RetrySeconds.Count -or -not (Test-CPTransientWebError -Exception $_.Exception)) {
                    throw
                }
                # Zonder de foutmelding: die kan het adres bevatten. De laatste fout volgt hieronder wel, zonder adres.
                Write-CPLog -Level Warning -Message ('Teams-melding: poging {0} mislukt, nieuwe poging over {1} seconden.' -f ($attempt + 1), $RetrySeconds[$attempt])
                Start-Sleep -Seconds $RetrySeconds[$attempt]
                $attempt++
            }
        }
        Write-CPLog -Level Info -Message ('Teams-melding verstuurd: {0}' -f $Title)
        $true
    }
    catch {
        # De foutmelding van Invoke-RestMethod kan het adres bevatten; dat halen we eruit.
        $reason = $_.Exception.Message
        if ($url) {
            $reason = $reason.Replace($url, '<webhook>')
        }
        $warning = 'Teams-melding niet verstuurd: {0}' -f $reason
        Write-CPLog -Level Warning -Message $warning
        Write-Warning $warning
        $false
    }
}

function Test-CPTransientWebError {
    <#
    .SYNOPSIS
        Geeft aan of een fout van Invoke-RestMethod vanzelf kan overgaan: een netwerkfout, of 429 of 5xx van de server.
    .PARAMETER Exception
        De fout.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [System.Exception]$Exception
    )

    # Een antwoord van de server, met een statuscode. HttpResponseException is ook een
    # HttpRequestException, dus deze test komt eerst.
    if ($Exception -is [Microsoft.PowerShell.Commands.HttpResponseException]) {
        $code = [int]$Exception.Response.StatusCode
        return $code -eq 429 -or $code -ge 500
    }
    # Geen antwoord: geen verbinding, naam niet gevonden, of een time-out.
    $Exception -is [System.Net.Http.HttpRequestException] -or
    $Exception -is [System.Net.Sockets.SocketException] -or
    $Exception -is [System.Threading.Tasks.TaskCanceledException] -or
    $Exception -is [System.TimeoutException]
}
