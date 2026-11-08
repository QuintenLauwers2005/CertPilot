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
    CriticalDays = 7
    WarningDays  = 30

    # Mappen voor het logbestand en de rapporten. Ze worden aangemaakt als ze ontbreken.
    LogPath      = '..\logs'
    ReportPath   = '..\reports'
}
