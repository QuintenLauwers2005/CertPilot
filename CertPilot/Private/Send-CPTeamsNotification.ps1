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

        [string]$Footer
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

        $null = Invoke-RestMethod -Uri $url -Method Post -ContentType 'application/json; charset=utf-8' `
            -Body ([System.Text.Encoding]::UTF8.GetBytes($json)) -TimeoutSec 30 -ErrorAction Stop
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
