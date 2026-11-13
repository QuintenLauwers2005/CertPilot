function Wait-CPHttpChallenge {
    <#
    .SYNOPSIS
        Wacht tot de webserver het bestand van een HTTP-01-challenge geeft.
    .DESCRIPTION
        Vraagt http://<naam>/.well-known/acme-challenge/<token> op, tot de inhoud
        gelijk is aan de waarde. Een 404, een time-out of een andere inhoud telt als
        "nog niet". De CA controleert maar een keer: daarom eerst zelf kijken.

        Let op: deze pc zoekt de naam op zoals hij dat altijd doet (hosts-bestand,
        DNS), en de CA misschien anders. Deze controle bewijst dat de webserver het
        bestand goed geeft, niet dat de CA de naam vindt.
    .PARAMETER DnsName
        De naam waarvoor het certificaat is, bijvoorbeeld kritiek-01.certpilot.local.
    .PARAMETER Token
        Het token van de challenge.
    .PARAMETER Value
        De inhoud die het bestand moet hebben.
    .PARAMETER RetryCount
        Het maximale aantal pogingen.
    .PARAMETER RetryIntervalSeconds
        Het aantal seconden tussen twee pogingen.
    .OUTPUTS
        Niets. Na de laatste poging zonder succes volgt een TimeoutException.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$DnsName,

        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z0-9_-]+$')]
        [string]$Token,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Value,

        [ValidateRange(1, 60)]
        [int]$RetryCount = 10,

        [ValidateRange(0, 300)]
        [int]$RetryIntervalSeconds = 3
    )

    $url = 'http://{0}/.well-known/acme-challenge/{1}' -f $DnsName, $Token
    $lastProblem = 'geen antwoord'

    for ($attempt = 1; $attempt -le $RetryCount; $attempt++) {
        try {
            # -NoProxy: een proxy zou de vraag ergens anders laten uitkomen dan bij de webserver.
            $response = Invoke-WebRequest -Uri $url -TimeoutSec 10 -NoProxy -ErrorAction Stop
            $content = $response.Content
            if ($content -is [byte[]]) {
                $content = [System.Text.Encoding]::UTF8.GetString($content)
            }
            if ([string]$content -ceq $Value) {
                Write-Verbose ('HTTP-01-challenge voor {0} gevonden na {1} poging(en).' -f $DnsName, $attempt)
                return
            }
            # Bewust zonder de inhoud: dat kan een waarde van een andere aanvraag zijn.
            $lastProblem = 'het bestand heeft een andere inhoud'
        }
        catch {
            $lastProblem = $_.Exception.Message
        }
        Write-Verbose ('Poging {0}: {1}' -f $attempt, $lastProblem)

        if ($attempt -lt $RetryCount) {
            Start-Sleep -Seconds $RetryIntervalSeconds
        }
    }

    throw [System.TimeoutException]::new(
        ('{0} gaf de verwachte inhoud niet na {1} poging(en). Laatste probleem: {2}' -f $url, $RetryCount, $lastProblem)
    )
}
