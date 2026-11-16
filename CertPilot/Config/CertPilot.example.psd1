# Voorbeeldconfiguratie voor CertPilot.
#
# Kopieer dit bestand naar CertPilot.psd1 in dezelfde map en pas het aan.
# CertPilot.psd1 staat in .gitignore, zodat je eigen servers niet in git komen.
#
# Een relatief pad bij LogPath of ReportPath geldt tegenover deze map, niet
# tegenover de map waarin je PowerShell toevallig staat.
@{
    # Servers die CertPilot inventariseert: namen of IP-adressen.
    Servers      = @('192.168.56.20')

    # Minder dan CriticalDays dagen geldig: Kritiek.
    # Minder dan WarningDays dagen geldig: Waarschuwing.
    # CriticalDays moet kleiner zijn dan WarningDays. Beide tussen 1 en 3650.
    #
    # Afgestemd op certificaten van 47 dagen, de maximale geldigheid vanaf maart
    # 2029 (CA/Browser Forum, ballot SC-081). WarningDays = 16 is ongeveer een
    # derde van 47 dagen: vanaf dan vernieuwt CertPilot. Gebruik je langer geldige
    # certificaten, zoals de oude 90 dagen, dan passen 7 en 30 beter.
    CriticalDays = 7
    WarningDays  = 16

    # Mappen voor het logbestand en de rapporten. Ze worden aangemaakt als ze ontbreken.
    LogPath      = '..\logs'
    ReportPath   = '..\reports'

    # Optioneel, alleen nodig voor Invoke-CPCertificateRenewal: waar CertPilot nieuwe
    # certificaten aanvraagt (ACME), en hoe het bewijst dat de namen van ons zijn.
    #
    # Challenge: Dns01 (de standaard) zet een TXT-record op de DNS-server in DnsZone en
    # DnsServer. Http01 zet een bestand op de webserver zelf; de CA haalt het op via
    # http://<naam>/.well-known/acme-challenge/, dus elke site heeft een http-binding op
    # poort 80 nodig. Http01 heeft geen DnsZone of DnsServer nodig, en kan geen wildcards.
    Acme         = @{
        DirectoryUrl = 'https://localhost:9000/acme/acme/directory'
        Challenge    = 'Dns01'
        DnsZone      = 'certpilot.local'
        DnsServer    = '192.168.56.10'
    }

    # Optioneel: AD CS als tweede CA. Provider kiest welke CA Invoke-CPCertificateRenewal
    # gebruikt: Acme (de standaard) of Adcs. Ook met -Provider bij Invoke-CPCertificateRenewal.
    #
    # CertificationAuthority: de configuratiestring <server>\<naam van de CA>, zoals
    # Initialize-CPLabAdcs.ps1 die toont. Template: het certificaatsjabloon, standaard
    # WebServer. Server: waar certreq draait (de CA-server), standaard de server uit
    # CertificationAuthority; geef het IP-adres als deze pc die naam niet kent.
    # Het account (-Credential) heeft het recht Enroll op het sjabloon nodig.
    #
    # Provider     = 'Adcs'
    # Adcs         = @{
    #     CertificationAuthority = 'DC1.certpilot.local\CertPilot-Lab-AD-CA'
    #     Template               = 'WebServer'
    #     Server                 = '192.168.56.10'
    # }

    # Optioneel: wat Find-CPTlsEndpoint (en keuze 5 in Start-CPInteractive) scant als je
    # geen bron opgeeft. ZoneName en DnsServer: elke naam met een A-record in de zone,
    # met het adres uit de zone en de naam als SNI. Subnet: IPv4-bereiken, samen hoogstens
    # 1024 adressen. Port: standaard 443. Scan alleen een netwerk dat je zelf beheert.
    Discovery    = @{
        ZoneName  = 'certpilot.local'
        DnsServer = '192.168.56.10'
        Port      = @(443, 3389)
    }

    # Optioneel: een melding in Teams na Invoke-CPAutoRenewal (en dus na de geplande taak).
    # Maak in een Teams-kanaal een workflow met de sjabloon "Send webhook alerts to a
    # channel", en bewaar het webhook-adres in een bestand BUITEN de repository: wie het
    # adres kent, kan in het kanaal posten. Hier staat alleen het pad naar dat bestand.
    #
    # When: Always (na elke uitvoering), OnChange (als er iets vernieuwd of mislukt is,
    # de standaard) of OnFailure (alleen als er iets mislukt is).
    #
    # Notification = @{
    #     TeamsWebhookFile = '%LOCALAPPDATA%\CertPilot-lab\teams-webhook.txt'
    #     When             = 'OnChange'
    # }
}
