# CertPilot

CertPilot is een PowerShell-module die TLS-certificaten op Windows-servers met IIS beheert vanaf één centrale beheer-pc. De module zoekt de certificaten op elke server en koppelt ze aan de IIS-sites die ze gebruiken. Daarna geeft ze elk certificaat een status, maakt ze een rapport, en vernieuwt ze de certificaten die bijna of al vervallen zijn via ACME. Het nieuwe certificaat wordt meteen in IIS geïnstalleerd.

De aanleiding: publieke TLS-certificaten worden steeds korter geldig, tot 47 dagen vanaf maart 2029. Met de hand bijhouden en vernieuwen wordt dan onhaalbaar.

## Inhoud

1. [Wat CertPilot doet](#wat-certpilot-doet)
2. [Vereisten](#vereisten)
3. [Installatie](#installatie)
4. [Configuratie](#configuratie)
5. [Gebruik](#gebruik)
6. [De functies](#de-functies)
7. [Logging en rapporten](#logging-en-rapporten)
8. [Het labo](#het-labo)
9. [Projectstructuur](#projectstructuur)
10. [Tests](#tests)
11. [Bronnen en hulpmiddelen](#bronnen-en-hulpmiddelen)

## Wat CertPilot doet

CertPilot werkt in een keten van stappen. Elke stap is een eigen functie, en de uitvoer van de ene stap is de invoer van de volgende.

```
Get-CPCertificateInventory    certificaten en IIS-sites ophalen, alle servers tegelijk
        |
Test-CPCertificateExpiry      status geven: OK, Waarschuwing, Kritiek of Vervallen
        |
        +--> Export-CPReport             rapport in CSV en HTML
        +--> Export-CPDashboard          dashboard in HTML, met trend en laatste uitvoeringen
        |
Invoke-CPCertificateRenewal   nieuw certificaat aanvragen via ACME (DNS-01)
        |
Install-CPCertificate         importeren op de server, IIS-binding omzetten, controleren
```

Wie de functies niet wil kennen, gebruikt het menu `Start-CPInteractive`.

**De belangrijkste eigenschappen:**

- **Centraal.** Alleen de beheer-pc spreekt de servers aan, via PowerShell remoting, en alleen de beheer-pc spreekt de CA aan. Op de servers hoeft niets geïnstalleerd te worden.
- **Parallel.** Alle servers worden in één keer bevraagd. Een onbereikbare server houdt de andere niet tegen.
- **DNS-01.** Voor het bewijs dat een naam van jou is, zet CertPilot een TXT-record op de Windows DNS-server. Dat werkt voor elke server, ook zonder webserver of open poort 80.
- **Veilig installeren.** Het PFX-bestand komt nooit op de schijf van de server. Na het omzetten controleert CertPilot met een echte TLS-verbinding of de site het nieuwe certificaat toont. Is dat niet zo, dan gaan de bindings terug naar het oude certificaat.
- **Uitbreidbaar.** Een andere CA is een nieuw bestand in `Providers`, een ander doel (zoals RDP) is een nieuw bestand in `Targets`.

## Vereisten

| Waar | Wat |
|------|-----|
| Beheer-pc | Windows met PowerShell 7.2 of nieuwer |
| Beheer-pc | De module [Posh-ACME](https://poshac.me/docs/) 4.x, alleen nodig om te vernieuwen |
| Beheer-pc | De servers in `TrustedHosts` als je ze met een IP-adres aanspreekt |
| Servers | PowerShell remoting (WinRM), IIS met de module `IISAdministration` |
| Account | Adminrechten op de servers, en het recht om TXT-records te maken op de DNS-server (bijvoorbeeld lid van DnsAdmins) |
| CA | Een CA die ACME spreekt, zoals [step-ca](https://smallstep.com/docs/step-ca/), of een AD CS Enterprise CA. Het root-certificaat moet vertrouwd zijn op de servers; bij ACME ook op de beheer-pc. |
| AD CS | Alleen voor de provider `Adcs`: PowerShell remoting naar de CA-server, en een account met het recht *Enroll* op het sjabloon |
| DNS | Een Windows DNS-server voor de zone van de certificaten |

Inventaris, status en rapport werken ook zonder Posh-ACME, CA of DNS-server.

## Installatie

```powershell
git clone https://github.com/QuintenLauwers2005/CertPilot.git
cd CertPilot

# Alleen nodig om certificaten te vernieuwen
Install-Module -Name Posh-ACME -Scope CurrentUser

Import-Module .\CertPilot\CertPilot.psd1
Get-Command -Module CertPilot
```

## Configuratie

Kopieer het voorbeeld en pas het aan:

```powershell
Copy-Item .\CertPilot\Config\CertPilot.example.psd1 .\CertPilot\Config\CertPilot.psd1
```

`CertPilot.psd1` staat in `.gitignore`, zodat je eigen servers niet in git komen. Elke functie leest dit bestand vanzelf. Met `-ConfigurationPath` gebruik je een ander bestand.

| Sleutel | Verplicht | Betekenis |
|---------|-----------|-----------|
| `Servers` | ja | De servers om te inventariseren, als namen of IP-adressen |
| `CriticalDays` | ja | Minder dagen geldig dan dit: **Kritiek** |
| `WarningDays` | ja | Minder dagen geldig dan dit: **Waarschuwing**. Moet groter zijn dan `CriticalDays`. |
| `LogPath` | ja | Map voor het logbestand |
| `ReportPath` | ja | Map voor de rapporten |
| `Acme.DirectoryUrl` | nee | Adres van de ACME-directory, beginnend met `https://` |
| `Acme.DnsZone` | nee | De DNS-zone waarin de TXT-records komen |
| `Acme.DnsServer` | nee | De Windows DNS-server voor die zone |

Een relatief pad bij `LogPath` of `ReportPath` geldt tegenover de map van het configuratiebestand. Het blok `Acme` is alleen nodig om te vernieuwen.

**Over de drempels:** het voorbeeld gebruikt 7 en 16 dagen, afgestemd op certificaten van 47 dagen. 16 dagen is ongeveer een derde van de geldigheid; vanaf dan vernieuwt CertPilot. Bij certificaten van 90 dagen passen 7 en 30 beter.

CertPilot controleert het bestand bij het inlezen. Een ontbrekende sleutel of een ongeldige waarde geeft meteen een duidelijke fout, bijvoorbeeld `CriticalDays ontbreekt in de configuratie.`

## Gebruik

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

Het menu vraagt bij de start een keer het account. Bij keuze 3 toont het eerst welke certificaten vernieuwd worden, en vraagt het om bevestiging.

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
```

`-Delimiter ';'` zorgt dat Excel met een Belgische of Nederlandse taalinstelling de CSV meteen in kolommen opent.

## De functies

| Functie | Wat ze doet |
|---------|-------------|
| `Get-CPCertificateInventory` | Haalt de certificaten uit `LocalMachine\My` en de IIS-bindings op, op alle servers tegelijk, en koppelt ze op thumbprint |
| `Test-CPCertificateExpiry` | Geeft elk certificaat een `Status` met de drempels uit de configuratie of uit de parameters |
| `Export-CPReport` | Schrijft een CSV en een HTML-rapport, de meest dringende certificaten bovenaan, met een kleur per status |
| `Export-CPDashboard` | Schrijft `certpilot-dashboard.html`: tegels per status, een tijdlijn, een trend uit de rapporten, de laatste automatische vernieuwingen en een tabel om te sorteren en te filteren. Zonder externe bestanden. De geplande taak werkt het bij na elke uitvoering. |
| `Invoke-CPCertificateRenewal` | Vraagt een nieuw certificaat aan voor elk certificaat met status Waarschuwing, Kritiek of Vervallen |
| `Install-CPCertificate` | Importeert het nieuwe certificaat, zet de bindings om, controleert met TLS en zet terug bij een probleem |
| `Start-CPInteractive` | Het menu |

Elke functie heeft help met voorbeelden:

```powershell
Get-Help Install-CPCertificate -Full
Get-Help Invoke-CPCertificateRenewal -Examples
```

Functies die iets veranderen, ondersteunen `-WhatIf` en `-Confirm`.

## Logging en rapporten

Elke actie en elke fout komt in een logbestand per dag, in de map `LogPath`:

```
CertPilot\logs\certpilot-2026-11-11.log
```

```
2026-11-11 20:10:48 [Info] ACME-aanvraag gestart voor waarschuwing-01.certpilot.local bij https://localhost:9000/acme/acme/directory
2026-11-11 20:10:52 [Error] ACME-aanvraag voor waarschuwing-01.certpilot.local mislukt: No connection could be made ...
2026-11-11 20:10:56 [Info] Aanvraag klaar: 2 Mislukt
```

Een fout bij het loggen zelf stopt CertPilot nooit; ze geeft alleen een waarschuwing. Gevoelige waarden, zoals de TXT-waarde van een challenge, komen niet in het log.

De rapporten komen in de map `ReportPath`, als `certpilot-rapport-<datum>-<tijd>.csv` en `.html`. Een nieuw rapport overschrijft nooit een ouder.

## Het labo

CertPilot is ontwikkeld en getest in een labo met VirtualBox en Docker:

| Machine | Rol | Adres |
|---------|-----|-------|
| DC1 | Domeincontroller en DNS-server voor `certpilot.local` | 192.168.56.10 |
| WEB1 | IIS-server met 15 testsites | 192.168.56.20 |
| Beheer-pc | CertPilot, en step-ca in een Docker-container op poort 9000 | 192.168.56.1 |

De step-ca geeft certificaten uit die 47 dagen geldig zijn.

`Lab\Initialize-CPLab.ps1` maakt op WEB1 15 testsites met self-signed certificaten. Hun geldigheid gaat van al vervallen tot een jaar, zodat elke status voorkomt. Het script draait op WEB1 zelf, met adminrechten:

```powershell
$s = New-PSSession -ComputerName 192.168.56.20 -Credential $cred
Copy-Item .\Lab\Initialize-CPLab.ps1 -Destination C:\Lab\ -ToSession $s
Invoke-Command -Session $s { & C:\Lab\Initialize-CPLab.ps1 -Reset }
```

De certificaten van het labo verouderen elke dag. `-Reset` zet het labo terug naar de beginsituatie, ook de certificaten die CertPilot ondertussen vernieuwde. Gebruik het voor een demo of een nieuwe testreeks.

## Projectstructuur

```
CertPilot\
  CertPilot.psd1        manifest: versie, vereisten en de publieke functies
  CertPilot.psm1        laadt alle .ps1-bestanden uit de mappen hieronder
  Public\               de publieke functies, een per bestand
  Private\              interne hulpfuncties, een per bestand
  Providers\            waar certificaten vandaan komen (Acme.ps1, Adcs.ps1)
  Targets\              waar certificaten naartoe gaan (IIS.ps1, RDP.ps1)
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

Er zijn twee providers: `Acme` (bijvoorbeeld step-ca, met DNS-01 of HTTP-01) en `Adcs` (een AD CS Enterprise CA, met een certificaatsjabloon). `Invoke-CPCertificateRenewal` kiest met `-Provider`, anders met `Provider` in de configuratie, en anders `Acme`. Zie het blok `Adcs` in `CertPilot.example.psd1`.

Een **target** is een soort doel waarop een certificaat geïnstalleerd wordt. Het heeft twee vaste functies, die werken in een bestaande sessie naar de server:

- `Get-CP<Naam>Binding -Session <sessie> [-Thumbprint <thumbprint>]`
- `Set-CP<Naam>Binding -Session <sessie> -OldThumbprint <oud> -NewThumbprint <nieuw>`

Er zijn twee targets: `IIS` en `RDP` (Remote Desktop). Importeren, controleren met TLS en het oude certificaat opruimen doet `Install-CPCertificate` voor elk doel. Standaard zet het elke binding om die het oude certificaat gebruikt, in alle targets; met `-Target` beperk je dat. Een nieuw doel voeg je toe aan de lijst van `-Target` van `Install-CPCertificate`. De afspraken staan ook bovenaan `Providers\Acme.ps1` en `Targets\IIS.ps1`.

## Tests

CertPilot heeft twee soorten tests.

|  | Unittests (`Tests\Unit`) | Integratietests (`Tests\Integration`) |
|--|--------------------------|---------------------------------------|
| Wat | Elke functie apart, met mocks voor alles wat met servers praat | Meerdere onderdelen samen, tegen echte systemen |
| Nodig | Niets; ze draaien op elke machine | Het labo: DC1, WEB1 en de interne CA |
| In CI | Ja, bij elke push | Nee, GitHub kan het labo niet bereiken |

**Unittests** vervangen remoting, IIS, DNS en Posh-ACME door mocks. Waar het kan, voeren ze de echte scriptblokken uit die op de servers draaien, met nagebootste cmdlets.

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

**Integratietests** testen CertPilot tegen het labo: de inventaris van de 15 testsites, een server die niet bestaat, en de volledige keten van aanvragen en installeren. Ze dragen de Pester-tag `Integration` en worden in CI uitgesloten met `Filter.ExcludeTag`. Dat is een bewuste keuze: de pipeline blijft groen en betrouwbaar, en de echte systemen worden lokaal getest.

```powershell
# Op WEB1, voor een vaste beginsituatie
Invoke-Command -Session $s { & C:\Lab\Initialize-CPLab.ps1 -Reset }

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
| [RFC 8555: ACME](https://www.rfc-editor.org/rfc/rfc8555) | Werking van ACME en de DNS-01-challenge |
| CA/Browser Forum, ballot SC-081 [link controleren] | Maximale geldigheid van publieke certificaten: 47 dagen vanaf 2029 |
| Microsoft, documentatie van de module IISAdministration [link controleren] | IIS-sites en bindings lezen en aanpassen |
| [simple-acme](https://simple-acme.com) (opvolger van win-acme) | Vergelijking met een andere ACME-client |
| [Pester](https://pester.dev) | Unit-tests |
| [PSScriptAnalyzer](https://github.com/PowerShell/PSScriptAnalyzer) | Controle van de code |
| [Claude Code](https://claude.com/claude-code) (Anthropic) | Hulpmiddel bij het schrijven van code, tests en documentatie. Hoe het gebruikt werd, staat per onderdeel in het [leerlogboek](docs/leerlogboek.md). |

Welke alternatieven onderzocht en getest werden, en waarom ze afvielen, staat in het [designverslag](docs/design.md).
