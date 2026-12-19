# CertPilot

CertPilot is een PowerShell-module die TLS-certificaten op Windows-servers beheert vanaf één centrale beheer-pc. De module zoekt de certificaten op elke server en koppelt ze aan de IIS-sites en aan Remote Desktop die ze gebruiken. Daarna geeft ze elk certificaat een status, maakt ze een rapport en een dashboard, en vernieuwt ze de certificaten die bijna of al vervallen zijn, via ACME of via AD CS. Het nieuwe certificaat wordt meteen geïnstalleerd en gecontroleerd.

Een geplande taak kan dat elke dag zonder vragen doen, met een melding in Teams. Een netwerkscan toont ook de certificaten op servers die CertPilot (nog) niet beheert.

De aanleiding: publieke TLS-certificaten worden steeds korter geldig, tot 47 dagen vanaf maart 2029. Met de hand bijhouden en vernieuwen wordt dan onhaalbaar.

## Inhoud

1. [Wat CertPilot doet](#wat-certpilot-doet)
2. [Vereisten](#vereisten)
3. [Installatie](#installatie)
4. [Configuratie](#configuratie)
5. [Aan de slag zonder labo](#aan-de-slag-zonder-labo)
6. [Gebruik](#gebruik)
7. [De functies](#de-functies)
8. [Logging, rapporten en dashboard](#logging-rapporten-en-dashboard)
9. [Het labo](#het-labo)
10. [Projectstructuur](#projectstructuur)
11. [Tests](#tests)
12. [Bronnen en hulpmiddelen](#bronnen-en-hulpmiddelen)

## Wat CertPilot doet

CertPilot werkt in een keten van stappen. Elke stap is een eigen functie, en de uitvoer van de ene stap is de invoer van de volgende.

```
Get-CPCertificateInventory    certificaten, IIS-sites en RDP ophalen, alle servers tegelijk
        |
Test-CPCertificateExpiry      status geven: OK, Waarschuwing, Kritiek of Vervallen
        |
        +--> Export-CPReport             rapport in CSV en HTML
        +--> Export-CPDashboard          dashboard in HTML, met trend en laatste uitvoeringen
        |
Invoke-CPCertificateRenewal   nieuw certificaat aanvragen: ACME (DNS-01 of HTTP-01) of AD CS
        |
Install-CPCertificate         importeren op de server, IIS- en RDP-bindings omzetten, controleren
```

Daarnaast:

- `Invoke-CPAutoRenewal` doet de hele keten zonder vragen, en `Register-CPScheduledTask` laat dat elke dag gebeuren.
- `Find-CPTlsEndpoint` scant het netwerk zoals een browser, zonder account, en toont ook certificaten op servers die niet in de configuratie staan.
- Wie de functies niet wil kennen, gebruikt het venster `Start-CPGui` of het menu `Start-CPInteractive`.

**De belangrijkste eigenschappen:**

- **Centraal.** Alleen de beheer-pc spreekt de servers aan, via PowerShell remoting, en alleen de beheer-pc spreekt de CA aan. Op de servers hoeft niets geïnstalleerd te worden.
- **Parallel.** Alle servers worden in één keer bevraagd. Een onbereikbare server houdt de andere niet tegen.
- **Twee CA's.** ACME (bijvoorbeeld step-ca), met DNS-01 op de Windows DNS-server of HTTP-01 op de webserver, of een AD CS Enterprise CA met een certificaatsjabloon.
- **Veilig installeren.** Het PFX-bestand komt nooit op de schijf van de server. Na het omzetten controleert CertPilot met een echte TLS-verbinding of de site, of Remote Desktop, het nieuwe certificaat toont. Is dat niet zo, dan gaan de bindings terug naar het oude certificaat, en wordt het nieuwe weer verwijderd.
- **Automatisch.** Een geplande taak vernieuwt elke dag wat kritiek of vervallen is, werkt het dashboard bij en meldt het resultaat in Teams.
- **Uitbreidbaar.** Een andere CA is een nieuw bestand in `Providers`, een ander doel is een nieuw bestand in `Targets`.

## Vereisten

| Waar | Wat |
|------|-----|
| Beheer-pc | Windows met PowerShell 7.2 of nieuwer |
| Beheer-pc | De module [Posh-ACME](https://poshac.me/docs/) 4.x, alleen nodig om via ACME te vernieuwen |
| Beheer-pc | De servers in `TrustedHosts` als je ze met een IP-adres aanspreekt |
| Servers | PowerShell remoting (WinRM), IIS met de module `IISAdministration` |
| Account | Adminrechten op de servers, en voor DNS-01 het recht om TXT-records te maken op de DNS-server (bijvoorbeeld lid van DnsAdmins) |
| CA | Een CA die ACME spreekt, zoals [step-ca](https://smallstep.com/docs/step-ca/), of een AD CS Enterprise CA. Het root-certificaat moet vertrouwd zijn op de servers; bij ACME ook op de beheer-pc. |
| AD CS | Alleen voor de provider `Adcs`: PowerShell remoting naar de CA-server, en een account met het recht *Enroll* op het sjabloon |
| DNS | Een Windows DNS-server voor de zone van de certificaten (DNS-01, en de netwerkscan op zone) |
| HTTP-01 | Alleen voor HTTP-01: per site een http-binding op poort 80, en de namen opzoekbaar voor de CA |
| Teams | Alleen voor meldingen: een workflow met de sjabloon "Send webhook alerts to a channel" |

Inventaris, status, rapport, dashboard en netwerkscan werken ook zonder Posh-ACME, CA of DNS-server.

## Installatie

```powershell
git clone https://github.com/QuintenLauwers2005/CertPilot.git
cd CertPilot

# Alleen nodig om certificaten via ACME te vernieuwen
Install-Module -Name Posh-ACME -Scope CurrentUser

Import-Module .\CertPilot\CertPilot.psd1
Get-Command -Module CertPilot
```

## Configuratie

**Met het venster** is er geen bestand met de hand nodig: `Start-CPGui` opent de eerste keer op het tabblad **Instellingen**, en **Opslaan** maakt `CertPilot.psd1` met de servers, de drempels en de mappen. Daar test je ook de verbinding met elke server. Meldingen in Teams zet je daar ook aan. De blokken voor een CA en de netwerkscan voeg je daarna met de hand toe, met de uitleg uit het voorbeeld.

**Zonder venster:** kopieer het voorbeeld en pas het aan:

```powershell
Copy-Item .\CertPilot\Config\CertPilot.example.psd1 .\CertPilot\Config\CertPilot.psd1
```

`CertPilot.psd1` staat in `.gitignore`, zodat je eigen servers niet in git komen. Elke functie leest dit bestand vanzelf. Met `-ConfigurationPath` gebruik je een ander bestand. Een parameter gaat altijd voor op de configuratie.

| Sleutel | Verplicht | Betekenis |
|---------|-----------|-----------|
| `Servers` | ja | De servers om te inventariseren, als namen of IP-adressen |
| `CriticalDays` | ja | Minder dagen geldig dan dit: **Kritiek** |
| `WarningDays` | ja | Minder dagen geldig dan dit: **Waarschuwing**. Moet groter zijn dan `CriticalDays`. |
| `LogPath` | ja | Map voor het logbestand |
| `ReportPath` | ja | Map voor de rapporten en het dashboard |
| `Provider` | nee | `Acme` (standaard) of `Adcs`: bij welke CA `Invoke-CPCertificateRenewal` aanvraagt |
| `Acme.DirectoryUrl` | voor ACME | Adres van de ACME-directory, beginnend met `https://` |
| `Acme.Challenge` | nee | `Dns01` (standaard) of `Http01` |
| `Acme.DnsZone` | voor DNS-01 | De DNS-zone waarin de TXT-records komen |
| `Acme.DnsServer` | voor DNS-01 | De Windows DNS-server voor die zone |
| `Adcs.CertificationAuthority` | voor AD CS | De CA als `<server>\<naam van de CA>`, bijvoorbeeld `DC1.certpilot.local\CertPilot-Lab-AD-CA` |
| `Adcs.Template` | nee | Het certificaatsjabloon, standaard `WebServer` |
| `Adcs.Server` | nee | Waar `certreq` draait: de CA-server. Standaard de server uit `CertificationAuthority`; geef het IP-adres als de beheer-pc die naam niet kent. |
| `Discovery.ZoneName`, `Discovery.DnsServer` | nee | Wat `Find-CPTlsEndpoint` scant zonder bron: elke naam met een A-record in de zone |
| `Discovery.Subnet` | nee | Of IPv4-bereiken, samen hoogstens 1024 adressen |
| `Discovery.Port` | nee | De poorten, standaard 443 |
| `Notification.TeamsWebhookFile` | nee | Het pad naar een bestand met het webhookadres van Teams. Het adres zelf staat **niet** in de configuratie. |
| `Notification.When` | nee | `Always`, `OnChange` (standaard) of `OnFailure` |

Een relatief pad bij `LogPath` of `ReportPath` geldt tegenover de map van het configuratiebestand. De blokken `Acme`, `Adcs`, `Discovery` en `Notification` zijn optioneel; `CertPilot.example.psd1` legt elk blok uit.

**Over de drempels:** het voorbeeld gebruikt 7 en 16 dagen, afgestemd op certificaten van 47 dagen. 16 dagen is ongeveer een derde van de geldigheid; vanaf dan vernieuwt CertPilot. Bij certificaten van 90 dagen passen 7 en 30 beter.

**Over het webhookadres:** wie het adres kent, kan in het kanaal posten. Bewaar het daarom in een bestand buiten de repository, bijvoorbeeld `%LOCALAPPDATA%\CertPilot\teams-webhook.txt`. CertPilot zet het nooit in het log.

CertPilot controleert het bestand bij het inlezen. Een ontbrekende sleutel of een ongeldige waarde geeft meteen een duidelijke fout, bijvoorbeeld `CriticalDays ontbreekt in de configuratie.`

## Aan de slag zonder labo

Zonder tweede server of domein kan CertPilot de certificaten van je eigen pc bewaken. CertPilot spreekt je pc dan aan als `localhost`, via remoting, net zoals een server.

| Wat | Op je eigen pc |
|-----|----------------|
| Inventaris, status, rapport en dashboard | Ja, met IIS op je pc |
| Netwerkscan | Ja: die gebruikt geen remoting |
| Vernieuwen via ACME | Alleen met een eigen CA, zoals step-ca in Docker, en met HTTP-01. DNS-01 heeft een Windows DNS-server nodig. |
| Vernieuwen via AD CS | Nee: daarvoor is een domein nodig |
| Remote Desktop | Niet op Windows Home: daar draait geen RDP-server |

**Eenmalig klaarmaken:**

1. **IIS aanzetten.** Voer dit uit in een PowerShell als administrator, of kies bij Windows-onderdelen "Internet Information Services":

   ```powershell
   Enable-WindowsOptionalFeature -Online -All -FeatureName IIS-WebServerRole, IIS-WebServer, IIS-ManagementScriptingTools
   ```

2. **Het venster openen** met `Start-CPGui`, en bij Instellingen op **Deze pc toevoegen** klikken. Het paneel **Deze pc** toont wat er nog ontbreekt, met een knop voor elk probleem:
   - **Remoting aanzetten:** Windows vraagt om toestemming, en daarna voert Windows PowerShell `Enable-PSRemoting -SkipNetworkProfileCheck -Force` uit. Zonder het venster voer je dat commando zelf uit in Windows PowerShell als administrator.
   - **Opnieuw openen als administrator:** CertPilot leest en installeert de certificaten van je pc alleen met adminrechten. Zonder het venster start je PowerShell zelf als administrator.
3. **Verbinding testen,** en op **Opslaan** klikken.
4. **Optioneel, testsites:** `Lab\Initialize-CPLab.ps1` werkt ook op je eigen pc, in Windows PowerShell als administrator. Het maakt 15 IIS-sites met certificaten in elke status. Zie [Het labo](#het-labo).

**Wat `Enable-PSRemoting` verandert:**
- De dienst WinRM start, en start voortaan mee met Windows.
- Er komt een listener op poort 5985, en een regel in de firewall. Op een openbaar netwerk geldt die regel alleen voor je eigen subnet. Alleen een administrator van je pc kan zo verbinden.
- Op Windows 10 en 11 wordt `LocalAccountTokenFilterPolicy` op 1 gezet. Daardoor krijgt een lokaal administratoraccount dat via het netwerk verbindt, volle adminrechten.

**Terugdraaien:** voer dit uit in Windows PowerShell als administrator, in deze volgorde.

```powershell
Disable-PSRemoting -Force
winrm delete winrm/config/Listener?Address=*+Transport=HTTP
Set-NetFirewallRule -DisplayName 'Windows Remote Management (HTTP-In)' -Enabled False
Stop-Service -Name WinRM
Set-Service -Name WinRM -StartupType Manual
Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name LocalAccountTokenFilterPolicy -Value 0
```

## Gebruik

### Met het venster

```powershell
Import-Module .\CertPilot\CertPilot.psd1
Start-CPGui
```

Een venster (WPF) met vier tabbladen:

- **Inventaris:** tegels per status en een tabel met elk certificaat. Klik op een kolom om te sorteren, en zoek op naam, server, site, uitgever of status. Vink certificaten aan, of klik op "Selecteer wat aandacht vraagt", en klik op "Geselecteerde vernieuwen". Na een bevestiging worden ze aangevraagd en geïnstalleerd; een paneel boven de tabel toont het resultaat, met de reden van wat mislukte. "Rapport maken" schrijft het rapport in HTML (om te lezen) en CSV (voor Excel), met knoppen om elk bestand of de map te openen; "Dashboard openen" werkt het dashboard bij en opent het.
- **Netwerkscan:** scant met het blok `Discovery` uit de configuratie, en markeert servers die niet in `Servers` staan en self-signed certificaten. Het dashboard gebruikt daarna deze scan.
- **Instellingen:**
  - servers toevoegen en verwijderen; "Deze pc toevoegen" voegt `localhost` toe. Het paneel **Deze pc** toont dan wat er op je pc nog ontbreekt, met knoppen om remoting aan te zetten en het venster opnieuw als administrator te openen (zie [Aan de slag zonder labo](#aan-de-slag-zonder-labo));
  - **Verbinding testen:** per server de naam, WinRM (poort 5985), het aanmelden, de adminrechten en IIS, met in gewone taal wat er ontbreekt en wat je eraan doet;
  - de drempels en de mappen, en **Opslaan**. Alleen die waarden veranderen in het bestand; commentaar en de andere blokken blijven staan. Het venster controleert het resultaat voor het het bestand vervangt;
  - het **account** voor de servers. Zonder `-Credential` gebruikt het venster je eigen Windows-account;
  - **Meldingen in Teams:** plak het webhookadres uit de workflow, kies wanneer (als er iets vernieuwd werd of misliep, alleen bij een fout, of altijd), en klik op "Testmelding sturen" en daarna op "Opslaan en aanzetten". Het adres komt in `%LOCALAPPDATA%\CertPilot\teams-webhook.txt`; de configuratie krijgt alleen het pad. Het venster toont het adres daarna nooit meer. "Uitzetten" haalt het blok `Notification` weg en laat het bestand staan;
  - de **geplande taak** aanmaken, bijwerken of verwijderen, met de toestand van de laatste uitvoering. Het account wordt daarvoor met `Export-Clixml` bewaard in `%LOCALAPPDATA%\CertPilot\account.xml`.
- **Log van vandaag:** de laatste regels van het logbestand.

De servers worden op de achtergrond bevraagd, zodat het venster blijft reageren. Zolang er een vernieuwing loopt, kan het venster niet sluiten. Het venster werkt alleen op Windows met een bureaublad; het menu en de geplande taak werken ook zonder.

### Met het menu

```powershell
Import-Module .\CertPilot\CertPilot.psd1
Start-CPInteractive
```

```
CertPilot
  1. Inventaris en status tonen
  2. Rapport maken (CSV en HTML)
  3. Certificaten vernieuwen
  4. Logbestand van vandaag tonen
  5. Netwerk scannen
  6. Dashboard openen
  0. Afsluiten
Keuze:
```

Het menu vraagt bij de start een keer het account. Bij keuze 3 toont het eerst welke certificaten vernieuwd worden, en vraagt het om bevestiging. Keuze 5 en 6 scannen met het blok `Discovery` uit de configuratie.

### Met commando's

```powershell
Import-Module .\CertPilot\CertPilot.psd1
$cred = Get-Credential

# Inventaris en status van de servers uit de configuratie
$status = Get-CPCertificateInventory -Credential $cred | Test-CPCertificateExpiry
$status | Group-Object Status -NoElement

# Rapport
$status | Export-CPReport -Delimiter ';' | Invoke-Item

# Dashboard, met de certificaten uit een netwerkscan die CertPilot niet beheert
$status | Export-CPDashboard -Scan (Find-CPTlsEndpoint -Credential $cred) | Invoke-Item

# Eerst kijken wat er zou gebeuren
$status | Invoke-CPCertificateRenewal -Credential $cred -WhatIf

# De volledige keten: vernieuwen wat kritiek of vervallen is
$status | Where-Object Status -in 'Kritiek', 'Vervallen' |
    Invoke-CPCertificateRenewal -Credential $cred |
    Install-CPCertificate -Credential $cred -RemoveOldCertificate

# Aanvragen bij AD CS in plaats van ACME, of met HTTP-01 in plaats van DNS-01
$renewed = $status | Invoke-CPCertificateRenewal -Credential $cred -Provider Adcs
$renewed = $status | Invoke-CPCertificateRenewal -Credential $cred -Challenge Http01

# Alleen de IIS-sites omzetten, Remote Desktop niet
$renewed | Install-CPCertificate -Credential $cred -Target IIS
```

`-Delimiter ';'` zorgt dat Excel met een Belgische of Nederlandse taalinstelling de CSV meteen in kolommen opent.

### Automatisch, met een geplande taak

```powershell
# Het account een keer bewaren; Windows versleutelt het bestand voor deze gebruiker op deze pc
$null = New-Item -ItemType Directory -Path "$env:LOCALAPPDATA\CertPilot" -Force
Get-Credential | Export-Clixml "$env:LOCALAPPDATA\CertPilot\account.xml"

# Elke dag om 07:00: vernieuwen wat kritiek of vervallen is, dashboard bijwerken, melding in Teams
Register-CPScheduledTask -AccountFile "$env:LOCALAPPDATA\CertPilot\account.xml" -RemoveOldCertificate

# Meteen een keer starten om te testen
Start-ScheduledTask -TaskPath '\CertPilot\' -TaskName 'CertPilot vernieuwing'

# Weer verwijderen
Unregister-CPScheduledTask
```

De taak draait als de huidige gebruiker, alleen als die aangemeld is, zodat Windows geen wachtwoord moet bewaren. Een gemiste uitvoering wordt ingehaald bij de volgende aanmelding. De taak start ook op batterij. Heeft de pc nog geen netwerk, bijvoorbeeld net na de slaapstand, dan wacht ze tot 2 minuten, en anders stopt ze met "Geen netwerk". Een melding in Teams die door een netwerkfout niet vertrekt, wordt nog twee keer geprobeerd. De taak start PowerShell zonder venster; daardoor toont Taakplanner als "Laatste resultaat" altijd 0. Of de vernieuwing lukte, staat in het log, het dashboard en de Teams-melding. Het tabblad Instellingen van het venster leest het resultaat daarom uit het log: bijvoorbeeld "niet alles gelukt: ..., 1 server(s) niet bereikbaar: WEB1".

## De functies

| Functie | Wat ze doet |
|---------|-------------|
| `Get-CPCertificateInventory` | Haalt de certificaten uit `LocalMachine\My`, de IIS-bindings en het certificaat van Remote Desktop op, op alle servers tegelijk, en koppelt ze op thumbprint |
| `Test-CPCertificateExpiry` | Geeft elk certificaat een `Status` met de drempels uit de configuratie of uit de parameters |
| `Export-CPReport` | Schrijft een CSV en een HTML-rapport, de meest dringende certificaten bovenaan, met een kleur per status. Ook voor de resultaten van een netwerkscan. |
| `Export-CPDashboard` | Schrijft `certpilot-dashboard.html`: tegels per status, een tijdlijn met de drempels, een trend uit de rapporten, de verdeling per uitgever, de laatste automatische vernieuwingen, een tabel om te sorteren en te filteren, en met `-Scan` wat CertPilot niet beheert. Zonder externe bestanden. |
| `Find-CPTlsEndpoint` | Scant namen, IP-bereiken of een DNS-zone op TLS-certificaten, zoals een browser, zonder remoting naar de toestellen. Ook RDP op poort 3389. Zegt per eindpunt of de server in de configuratie staat. |
| `Invoke-CPCertificateRenewal` | Vraagt een nieuw certificaat aan voor elk certificaat met status Waarschuwing, Kritiek of Vervallen, bij ACME of AD CS |
| `Install-CPCertificate` | Importeert het nieuwe certificaat, zet de bindings om (IIS en RDP), controleert met TLS en zet terug bij een probleem |
| `Invoke-CPAutoRenewal` | De volledige keten zonder vragen, met het account uit een bestand: inventaris, vernieuwen, installeren, rapport, dashboard en melding |
| `Register-CPScheduledTask` | Maakt een geplande taak die elke dag `Invoke-CPAutoRenewal` uitvoert |
| `Unregister-CPScheduledTask` | Verwijdert die taak |
| `Start-CPGui` | Het venster: inventaris met selectief vernieuwen, rapport, netwerkscan, dashboard, instellingen met verbindingstest en geplande taak, en log |
| `Start-CPInteractive` | Het menu |

Elke functie heeft help met voorbeelden:

```powershell
Get-Help Install-CPCertificate -Full
Get-Help Invoke-CPCertificateRenewal -Examples
```

Functies die iets veranderen, ondersteunen `-WhatIf` en `-Confirm`.

## Logging, rapporten en dashboard

Elke actie en elke fout komt in een logbestand per dag, in de map `LogPath`:

```
CertPilot\logs\certpilot-2026-11-11.log
```

```
2026-11-11 20:10:48 [Info] ACME-aanvraag gestart voor waarschuwing-01.certpilot.local bij https://localhost:9000/acme/acme/directory
2026-11-11 20:10:52 [Error] ACME-aanvraag voor waarschuwing-01.certpilot.local mislukt: No connection could be made ...
2026-11-11 20:10:56 [Info] Aanvraag klaar: 2 Mislukt
```

Een fout bij het loggen zelf stopt CertPilot nooit; ze geeft alleen een waarschuwing. Gevoelige waarden, zoals de waarde van een challenge of het webhookadres, komen niet in het log.

De rapporten komen in de map `ReportPath`, als `certpilot-rapport-<datum>-<tijd>.csv` en `.html`, of `certpilot-scan-...` voor een netwerkscan. Een nieuw rapport overschrijft nooit een ouder.

Het dashboard staat in dezelfde map, altijd als `certpilot-dashboard.html`, zodat je het als bladwijzer kunt bewaren. De trend leest de rapporten in die map, en de laatste uitvoeringen komen uit het log. Elke waarde uit een certificaat wordt HTML-gecodeerd, en het bestand laadt niets van buiten.

## Het labo

CertPilot is ontwikkeld en getest in een labo met VirtualBox en Docker:

| Machine | Rol | Adres |
|---------|-----|-------|
| DC1 | Domeincontroller, DNS-server voor `certpilot.local`, en AD CS (`CertPilot-Lab-AD-CA`) | 192.168.56.10 |
| WEB1 | IIS-server met 15 testsites, en Remote Desktop | 192.168.56.20 |
| Beheer-pc | CertPilot, en step-ca in een Docker-container op poort 9000 | 192.168.56.1 |

De step-ca geeft certificaten uit die 47 dagen geldig zijn; AD CS met het sjabloon `WebServer` 2 jaar.

| Script | Draait op | Wat het doet |
|--------|-----------|--------------|
| `Lab\Initialize-CPLab.ps1` | WEB1 | 15 testsites met self-signed certificaten, van al vervallen tot een jaar geldig, met een https- en een http-binding |
| `Lab\Initialize-CPLabRdp.ps1` | WEB1 | Remote Desktop aan, met een self-signed certificaat dat binnen 10 dagen vervalt |
| `Lab\Initialize-CPLabAdcs.ps1` | DC1 | AD CS als Enterprise Root CA, en het sjabloon `WebServer` gepubliceerd |
| `Lab\Set-CPLabDnsRecords.ps1` | beheer-pc | Een A-record per testsite op DC1, voor HTTP-01 |
| `Lab\Set-CPLabDnsTxt.ps1` | beheer-pc | Een TXT-record op DC1, voor de vergelijking met simple-acme |

De scripts voor WEB1 en DC1 kopieer je met een sessie, en voer je daar uit:

```powershell
$s = New-PSSession -ComputerName 192.168.56.20 -Credential $cred
Copy-Item .\Lab\Initialize-CPLab.ps1 -Destination C:\CertPilotLab\ -ToSession $s
Invoke-Command -Session $s { & C:\CertPilotLab\Initialize-CPLab.ps1 -Reset }
```

De certificaten van het labo verouderen elke dag. `-Reset` zet het labo terug naar de beginsituatie, ook de certificaten die CertPilot ondertussen bij step-ca of AD CS vernieuwde. Gebruik het voor een demo of een nieuwe testreeks.

## Projectstructuur

```
CertPilot\
  CertPilot.psd1        manifest: versie, vereisten en de publieke functies
  CertPilot.psm1        laadt alle .ps1-bestanden uit de mappen hieronder
  Public\               de publieke functies, een per bestand
  Private\              interne hulpfuncties, een per bestand
  Providers\            waar certificaten vandaan komen (Acme.ps1, Adcs.ps1)
  Targets\              waar certificaten naartoe gaan (IIS.ps1, RDP.ps1)
  Gui\                  het venster van Start-CPGui: CertPilot.xaml (opmaak) en Gui.ps1 (code)
  Config\               CertPilot.example.psd1, en je eigen CertPilot.psd1
Tests\
  Unit\                 Pester-tests met mocks, draaien overal en in CI
  Integration\          Pester-tests tegen het labo, alleen lokaal
Lab\                    scripts voor het labo
docs\                   leerlogboek en designverslag
.github\workflows\      CI: PSScriptAnalyzer en Pester bij elke push
```

### Een provider of target toevoegen

Een **provider** levert een certificaat. Ze heeft een functie `Request-CP<Naam>Certificate` met minstens `-DnsName`, en geeft een object van het type `CertPilot.IssuedCertificate` terug, met onder meer `Thumbprint`, `NotAfter`, `PfxPath` en `PfxPassword`.

Er zijn twee providers: `Acme` (bijvoorbeeld step-ca, met DNS-01 of HTTP-01) en `Adcs` (een AD CS Enterprise CA, met een certificaatsjabloon). `Invoke-CPCertificateRenewal` kiest met `-Provider`, anders met `Provider` in de configuratie, en anders `Acme`.

Een **target** is een soort doel waarop een certificaat geïnstalleerd wordt. Het heeft twee vaste functies, die werken in een bestaande sessie naar de server:

- `Get-CP<Naam>Binding -Session <sessie> [-Thumbprint <thumbprint>]`
- `Set-CP<Naam>Binding -Session <sessie> -OldThumbprint <oud> -NewThumbprint <nieuw>`

Er zijn twee targets: `IIS` en `RDP` (Remote Desktop). Importeren, controleren met TLS en het oude certificaat opruimen doet `Install-CPCertificate` voor elk doel. Standaard zet het elke binding om die het oude certificaat gebruikt, in alle targets; met `-Target` beperk je dat. Mislukt een target, dan gaan de targets die al omgezet waren, terug. Een nieuw doel voeg je toe aan de lijst van `-Target` van `Install-CPCertificate`. De afspraken staan ook bovenaan `Providers\Acme.ps1` en `Targets\IIS.ps1`.

## Tests

CertPilot heeft twee soorten tests.

|  | Unittests (`Tests\Unit`) | Integratietests (`Tests\Integration`) |
|--|--------------------------|---------------------------------------|
| Wat | Elke functie apart, met mocks voor alles wat met servers praat | Meerdere onderdelen samen, tegen echte systemen |
| Nodig | Niets; ze draaien op elke machine | Het labo: DC1, WEB1 en de interne CA |
| In CI | Ja, bij elke push | Nee, GitHub kan het labo niet bereiken |

**Unittests** vervangen remoting, IIS, DNS, Posh-ACME en `certreq` door mocks. Waar het kan, voeren ze de echte scriptblokken uit die op de servers draaien, met nagebootste cmdlets. Voor de netwerkscan en Remote Desktop draait er een echte TLS-server op localhost, en voor AD CS een test-CA die de aanvraag echt tekent.

```powershell
Import-Module Pester -RequiredVersion 5.7.1
Invoke-Pester -Path .\Tests\Unit

# Met codedekking
$config = New-PesterConfiguration
$config.Run.Path = '.\Tests\Unit'
$config.CodeCoverage.Enabled = $true
$config.CodeCoverage.Path = '.\CertPilot'
Invoke-Pester -Configuration $config
```

**Integratietests** testen CertPilot tegen het labo:
- de inventaris van de 15 testsites, en een server die niet bestaat;
- de volledige keten van aanvragen en installeren via ACME;
- de netwerkscan, vergeleken met de inventaris;
- Remote Desktop omzetten naar een testcertificaat en weer terug, met een CNG- en een CSP-sleutel;
- een aanvraag bij AD CS, en de fout bij een sjabloon dat niet bestaat;
- het dashboard met de echte gegevens.

Behalve de volledige keten laten ze het labo achter zoals ze het vonden. Een test waarvoor het labo niet klaar is (geen CA, geen RDP, geen AD CS), wordt overgeslagen met de reden erbij. Ze dragen de Pester-tag `Integration` en worden in CI uitgesloten met `Filter.ExcludeTag`. Dat is een bewuste keuze: de pipeline blijft groen en betrouwbaar, en de echte systemen worden lokaal getest. De geplande taak is met de hand in het labo getest; de stappen en resultaten staan in het [leerlogboek](docs/leerlogboek.md).

```powershell
# Op WEB1, voor een vaste beginsituatie
Invoke-Command -Session $s { & C:\CertPilotLab\Initialize-CPLab.ps1 -Reset }

# Op de beheer-pc
Invoke-Pester -Path .\Tests\Integration -Output Detailed
```

De integratietests verwachten het account in `%LOCALAPPDATA%\CertPilot-lab\dc1-credential.xml` (gemaakt met `Get-Credential | Export-Clixml`). De test van de volledige keten verandert het labo echt; draait de CA niet, of is er niets te vernieuwen, dan wordt hij overgeslagen met de reden erbij.

**Codecontrole:**

```powershell
Invoke-ScriptAnalyzer -Path .\CertPilot -Recurse
Invoke-ScriptAnalyzer -Path .\Lab -Recurse
```

Bij elke push en pull request voert GitHub Actions PSScriptAnalyzer en de unittests uit, met vaste versies (Pester 5.7.1, PSScriptAnalyzer 1.25.0). De tests werken ook met Pester 6. De codedekking ligt boven 90%.

## Bronnen en hulpmiddelen

| Bron | Gebruikt voor |
|------|---------------|
| [Posh-ACME](https://poshac.me/docs/) | ACME-client op de beheer-pc |
| [step-ca](https://smallstep.com/docs/step-ca/) (Docker-image `smallstep/step-ca`) | Interne CA met ACME in het labo |
| [RFC 8555: ACME](https://www.rfc-editor.org/rfc/rfc8555) | Werking van ACME, de DNS-01- en de HTTP-01-challenge |
| CA/Browser Forum, ballot SC-081 [link controleren] | Maximale geldigheid van publieke certificaten: 47 dagen vanaf 2029 |
| Microsoft, documentatie van de module IISAdministration [link controleren] | IIS-sites en bindings lezen en aanpassen |
| Microsoft, documentatie van AD CS, `Install-AdcsCertificationAuthority` en `certreq` [link controleren] | De tweede CA in het labo, en aanvragen met een eigen CSR |
| Microsoft Open Specifications, [MS-RDPBCGR] 2.2.1.1 en 2.2.1.2 [link controleren] | De RDP-aanvraag voor de TLS-handshake |
| Microsoft, `Win32_TSGeneralSetting` [link controleren] | Het certificaat van Remote Desktop instellen |
| Microsoft 365, Teams Workflows en het einde van de Office 365-connectors [link controleren] | Meldingen in Teams |
| [simple-acme](https://simple-acme.com) (opvolger van win-acme) | Vergelijking met een andere ACME-client |
| [Pester](https://pester.dev) | Unit-tests |
| [PSScriptAnalyzer](https://github.com/PowerShell/PSScriptAnalyzer) | Controle van de code |
| [Claude Code](https://claude.com/claude-code) (Anthropic) | Hulpmiddel bij het schrijven van code, tests en documentatie, in Visual Studio Code. Hoe het gebruikt werd, staat per onderdeel in het [leerlogboek](docs/leerlogboek.md). [aanvullen: waar het gesprek staat, zie hieronder] |
| [Claude](https://claude.ai) (Anthropic), [gedeelde chat](https://claude.ai/share/4da35795-7dd0-4214-b6b0-8acee90309be) | [aanvullen: waarvoor je deze chat gebruikte] |

Welke alternatieven onderzocht en getest werden, en waarom ze afvielen, staat in het [designverslag](docs/design.md).
