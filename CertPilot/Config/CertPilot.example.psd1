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
    # certificaten aanvraagt (ACME), en waar het de TXT-records voor DNS-01 zet.
    Acme         = @{
        DirectoryUrl = 'https://localhost:9000/acme/acme/directory'
        DnsZone      = 'certpilot.local'
        DnsServer    = '192.168.56.10'
    }
}
