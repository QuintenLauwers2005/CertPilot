function Wait-CPDnsTxtRecord {
    <#
    .SYNOPSIS
        Wacht tot een DNS-server een TXT-record met de verwachte waarde geeft.
    .DESCRIPTION
        Vraagt het record rechtstreeks aan de DNS-server, zonder de cache van deze
        pc. Probeert het een aantal keer, met een pauze ertussen.

        Dit hoort voor de CA de challenge controleert: de CA kijkt maar een keer.
        Staat het record er dan nog niet, dan mislukt de aanvraag. Zo ging de eerste
        poging in fase B mis.

        Geeft niets terug als het record er is, en een TimeoutException als het na
        alle pogingen nog ontbreekt.
    .PARAMETER RecordName
        De volledige naam, bijvoorbeeld _acme-challenge.web1.certpilot.local.
    .PARAMETER Value
        De verwachte waarde van het TXT-record.
    .PARAMETER DnsServer
        De DNS-server om te bevragen. Gebruik dezelfde als de CA.
    .PARAMETER RetryCount
        Hoe vaak het record opgevraagd wordt.
    .PARAMETER RetryIntervalSeconds
        Hoeveel seconden er tussen twee pogingen zit.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$RecordName,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Value,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$DnsServer,

        [ValidateRange(1, 60)]
        [int]$RetryCount = 10,

        [ValidateRange(0, 300)]
        [int]$RetryIntervalSeconds = 3
    )

    for ($attempt = 1; $attempt -le $RetryCount; $attempt++) {
        $found = @()
        try {
            # -DnsOnly en -NoHostsFile: alleen het antwoord van de DNS-server telt.
            $answers = Resolve-DnsName -Name $RecordName -Type TXT -Server $DnsServer -DnsOnly -NoHostsFile -ErrorAction Stop
            # Een lange TXT-waarde kan in stukken komen; samen vormen ze de waarde.
            $found = @($answers | Where-Object { $_.Type -eq 'TXT' } | ForEach-Object { $_.Strings -join '' })
        }
        catch {
            # Bestaat de naam (nog) niet, dan geeft Resolve-DnsName een fout. Dat is
            # hier gewoon "nog niet gevonden".
            Write-Verbose ('Poging {0}: {1}' -f $attempt, $_.Exception.Message)
        }

        if ($found -contains $Value) {
            Write-Verbose ('TXT-record {0} gevonden op {1} na {2} poging(en).' -f $RecordName, $DnsServer, $attempt)
            return
        }

        if ($attempt -lt $RetryCount) {
            Start-Sleep -Seconds $RetryIntervalSeconds
        }
    }

    throw [System.TimeoutException]::new(
        ('TXT-record {0} met de verwachte waarde verscheen niet op {1} na {2} poging(en).' -f $RecordName, $DnsServer, $RetryCount)
    )
}
