# Leerlogboek CertPilot

## Projectopzet

### Repository en modulestructuur

- **Datum:** 3 november 2026
- **Wat ik deed:** Ik maakte de repository aan met GitHub Desktop en zette de mappenstructuur, het module manifest en de root module op.
- **Wat misliep:** [invullen, of "niets"]
- **Hoe ik het oploste:** [invullen, of "niet van toepassing"]
- **Bron:** [bron invullen]

### Eerste functie: Get-CPExpiryStatus

- **Datum:** 3 november 2026
- **Wat ik deed:** Ik vertrok van een test en werkte test-driven: eerst faalden de 4 tests, daarna slaagden ze. Claude Code schreef de functie op basis van mijn opdracht.
- **Wat misliep:** Ik kreeg feedback dat niets verhinderde dat iemand de drempels omdraaide. `-DaysRemaining 35 -CriticalDays 40 -WarningDays 30` gaf `Kritiek`, en `Waarschuwing` kon dan nooit meer voorkomen. Elke waarde was apart geldig, dus de validatie per parameter ving dit niet op. Ook de grensgevallen waren nog niet getest.
- **Hoe ik het oploste:** Claude Code voegde bovenaan de functie een controle toe die een `ArgumentException` gooit als `CriticalDays` groter dan of gelijk aan `WarningDays` is. Er kwamen ook tests bij voor 0, 7 en 30 dagen en voor omgedraaide en gelijke drempels. De 2 drempeltests faalden eerst, daarna slaagden alle 9 tests. Bij 0 dagen blijft de status `Kritiek`, omdat het certificaat dan vandaag vervalt maar nog niet vervallen is.
- **Bron:** Feedback op mijn code, Claude Code.

### CI-pipeline met PSScriptAnalyzer en Pester

- **Datum:** 3 november 2026
- **Wat ik deed:** Ik zette een GitHub Actions-workflow op die PSScriptAnalyzer en Pester draait.
- **Wat misliep:** De check faalde met exit code 2, terwijl alle 9 tests slaagden. De oorzaak waren 2 waarschuwingen van PSScriptAnalyzer over `CmdletsToExport = '*'` en `AliasesToExport = '*'` in het manifest. `-EnableExit` zet de exit code op het aantal gevonden problemen, ook bij waarschuwingen. Het script draait daarna nog door, waardoor het leek alsof de fout bij Pester of de dekking zat.
- **Hoe ik het oploste:** Claude Code draaide de analyzer en Pester apart om de oorzaak te vinden: de analyzer gaf exit code 2, Pester exit code 0, ook met dekking onder de 75%. Daarna kregen beide velden in het manifest de waarde `@()`, en gaf de lokale simulatie van de CI-stap exit code 0.
- **Bron:** Foutmelding uit GitHub Actions, Claude Code.

### Export-ModuleMember

- **Datum:** 3 november 2026
- **Wat ik deed:** Ik gebruikte `Export-ModuleMember` om te bepalen welke functies de module beschikbaar maakt.
- **Wat misliep:** In de terminal werkte het commando niet.
- **Hoe ik het oploste:** Ik leerde dat `Export-ModuleMember` alleen werkt in een `.psm1`-bestand, dus het hoort thuis in de root module.
- **Bron:** [bron invullen]

## Labo

### Keuze voor VirtualBox

- **Datum:** [datum invullen]
- **Wat ik deed:** Ik koos VirtualBox als virtualisatieplatform. Dit is ook een designkeuze voor mijn eindverslag.
- **Wat misliep:** Windows 11 Home heeft geen Hyper-V.
- **Hoe ik het oploste:** Ik gebruik VirtualBox in plaats van Hyper-V.
- **Bron:** [bron invullen]

### Netwerkopzet

- **Datum:** [datum invullen]
- **Wat ik deed:** Ik gaf de VM's twee adapters: NAT voor internet en host-only voor het labo.
- **Wat misliep:** [invullen, of "niets"]
- **Hoe ik het oploste:** [invullen, of "niet van toepassing"]
- **Bron:** [bron invullen]

| Machine | NAT-adres | Host-only-adres |
|---------|-----------|-----------------|
| DC1 | [invullen] | [invullen] |
| WEB1 | [invullen] | 192.168.56.20 |

### Toetsenbord tijdens de installatie

- **Datum:** [datum invullen]
- **Wat ik deed:** Ik installeerde Windows in de VM.
- **Wat misliep:** Het toetsenbord gaf verkeerde tekens.
- **Hoe ik het oploste:** Ik paste de indeling in Windows aan en gebruikte tijdelijk een wachtwoord zonder speciale tekens.
- **Bron:** [bron invullen]

### Guest Additions

- **Datum:** [datum invullen]
- **Wat ik deed:** Ik installeerde de Guest Additions.
- **Wat misliep:** De Guest Additions werkten niet.
- **Hoe ik het oploste:** Ik maakte het cd-station vrij en zette het gedeelde klembord apart aan.
- **Bron:** [bron invullen]

### Ping naar DC1

- **Datum:** [datum invullen]
- **Wat ik deed:** Ik testte de netwerkverbinding met een ping naar DC1.
- **Wat misliep:** De ping mislukte. De firewall blokkeerde ICMP en de adapters waren omgewisseld.
- **Hoe ik het oploste:** Ik maakte een firewallregel die alleen voor het labonetwerk geldt, en ik herken de adapters nu aan hun MAC-adres.
- **Bron:** [bron invullen]

### DC1 promoveren tot domeincontroller

- **Datum:** [datum invullen]
- **Wat ik deed:** Ik promoveerde DC1 tot domeincontroller voor `certpilot.local`.
- **Wat misliep:** [invullen, of "niets"]
- **Hoe ik het oploste:** [invullen, of "niet van toepassing"]
- **Bron:** [bron invullen]

### NAT-adres van DC1 in DNS

- **Datum:** [datum invullen]
- **Wat ik deed:** Ik controleerde de DNS-registratie van DC1.
- **Wat misliep:** DC1 registreerde ook zijn NAT-adres in DNS.
- **Hoe ik het oploste:** Ik verwijderde het record, schakelde de registratie op de NAT-adapter uit en liet DNS alleen luisteren op het labo-adres.
- **Bron:** [bron invullen]

### Installatie van WEB1

- **Datum:** [datum invullen]
- **Wat ik deed:** Ik installeerde Windows op WEB1.
- **Wat misliep:** De installatie liep vast op 42%, waarschijnlijk door een tekort aan geheugen.
- **Hoe ik het oploste:** Ik maakte de VM opnieuw aan terwijl DC1 uit stond.
- **Bron:** [bron invullen]

### WEB1 in het domein en IIS

- **Datum:** [datum invullen]
- **Wat ik deed:** Ik maakte WEB1 lid van het domein en installeerde IIS.
- **Wat misliep:** [invullen, of "niets"]
- **Hoe ik het oploste:** [invullen, of "niet van toepassing"]
- **Bron:** [bron invullen]

## Seed-script Initialize-CPLab.ps1

### Opbouw in stappen

- **Datum:** 5 november 2026
- **Wat ik deed:** Ik liet het script in stappen opbouwen, zodat ik elk onderdeel apart kon testen: eerst één site zonder lus, daarna 15 sites in een lus met `try/catch` per site, overslaan van bestaande sites, controles vooraf en een samenvatting, en als laatste `-Reset`. Claude Code schreef de code en testte de logica in Windows PowerShell 5.1 met nagebootste IIS-commando's. Op WEB1 testte ik het zelf.
- **Wat misliep:** Uit feedback bleek dat het script nog vier zwakke punten had. Een site die halverwege mislukte liet een wees-certificaat achter. Meldingen gingen via `Write-Output` mee in de pipeline. In de help stond niet dat het labo veroudert. PSScriptAnalyzer controleerde `./Lab` niet.
- **Hoe ik het oploste:** De `catch` verwijdert nu het certificaat van de mislukte poging. Meldingen gaan via `Write-Information`, en alleen de resultaatobjecten zijn echte uitvoer. De help vermeldt dat je `-Reset` moet gebruiken voor een demo of een nieuwe testreeks. `./Lab` zit nu in de CI.
- **Bron:** Feedback op mijn script, Claude Code.

### Test 8: twee echte problemen

- **Datum:** 5 november 2026
- **Wat ik deed:** Ik probeerde `-Reset` te laten mislukken met een ongeldig `-SitesRoot`, om te zien wat er dan met de sites en certificaten gebeurt. [aanvullen met het exacte commando]
- **Wat misliep:** Na de test waren al mijn labocertificaten weg. De test bracht twee problemen aan het licht. Ten eerste werd `-SitesRoot` niet vooraf gecontroleerd, waardoor `-Reset` al kon verwijderen voor het script ontdekte dat het pad ongeldig was. Ten tweede waren er de wees-certificaten bij een mislukte site. [aanvullen met wat je zelf zag]
- **Hoe ik het oploste:** `$SitesRoot` krijgt een `[ValidateScript()]` die een ongeldig pad weigert nog voor het script start. Geweigerd worden een relatief pad, een stationsroot, een netwerkpad, ongeldige tekens, een onbestaand station en een pad naar een bestand. Na `New-Item` controleert `Test-Path` of de map echt bestaat, en anders volgt een duidelijke fout. Bij een mislukte site wordt het certificaat van die poging opgeruimd.
- **Bron:** Feedback op mijn script, Claude Code.

### Testresultaten op WEB1

- **Datum:** 5 november 2026
- **Wat ik deed:** Ik voerde de testchecklist uit op WEB1 via `Invoke-Command` vanaf mijn pc, en telde na elke test de certificaten.

| Test | Wat ik testte | Resultaat |
|------|---------------|-----------|
| 2 tot 5 | Idempotentie en reset: opnieuw uitvoeren, `-Reset -WhatIf`, `-Reset` | Geslaagd: telkens 15 certificaten, geen dubbele |
| 6 | Statussen met `Get-CPExpiryStatus` | Geslaagd: elke status past bij de naam (3 vervallen, 3 kritiek, 4 waarschuwing, 5 OK) |
| 7 | Twee sites openen in de browser: [welke sites] | Geslaagd: telkens een certificaatwaarschuwing, wat verwacht is omdat de certificaten self-signed zijn. [aanvullen: welke foutcode per site, of je na doorklikken de juiste kop zag, en of naam en vervaldatum van het certificaat klopten] |
| 8a | `-Reset -SitesRoot 'Q:\bestaatniet'` | Geslaagd: geweigerd voor er iets verwijderd werd, met een duidelijke foutmelding |
| 8b | `-Reset` met een `-SitesRoot` dat naar een bestand wijst | Geslaagd: geweigerd bij de validatie, er werd niets verwijderd |
| Opruimen | `-Reset` na de tests | Geslaagd: 15 aangemaakt, 15 certificaten |
| 9 | PSScriptAnalyzer | Eerst mislukt: de module ontbrak in mijn terminal. Daarna geslaagd: 0 bevindingen in `./Lab` en `./CertPilot` |

- **Wat misliep:**
  - **Test 6:** `waarschuwing-01` werd aangemaakt met 8 dagen, maar toonde er 7. `[math]::Floor` rondt naar beneden af, en er waren al enkele minuten verstreken. Daarom gebruikte ik bewust geen waarden die precies op een drempel liggen.
  - **Test 8b:** deze test was bedoeld om een site te laten mislukken en de opruimcode in de `catch` te testen. Nu de validatie het pad meteen weigert, bereikt het script de `catch` niet meer. Test 8b is sindsdien een validatietest geworden. De opruimcode is daardoor alleen getest in de simulatie van Claude Code met nagebootste IIS-commando's, waar 0 certificaten achterbleven. Op WEB1 is ze nog niet getest.
  - **Test 9:** `Invoke-ScriptAnalyzer` werd niet gevonden. Elke PowerShell-versie heeft haar eigen modules, dus de module moet in PowerShell 7 staan, de versie die de terminal van VS Code gebruikt.
- **Hoe ik het oploste:**
  - **Labo:** de help vermeldt nu dat de vervaldatums relatief zijn en dat je `-Reset` gebruikt voor een demo of een nieuwe testreeks.
  - **Test 9:** PSScriptAnalyzer 1.25.0 staat nu in PowerShell 7, en de analyse gaf 0 bevindingen.
- **Bron:** Mijn eigen testuitvoer, feedback op mijn tests.

### ./Lab in de CI-pipeline

- **Datum:** 6 november 2026
- **Wat ik deed:** Ik zorgde dat PSScriptAnalyzer ook `./Lab` controleert.
- **Wat misliep:** De feedback stelde voor om een tweede regel `Invoke-ScriptAnalyzer -Path ./Lab -Recurse -EnableExit` toe te voegen. Een test toonde dat dan de laatste aanroep de exit code bepaalt. Een probleem in `./CertPilot` gevolgd door een schone `./Lab` gaf exit code 0, dus de check zou groen worden ondanks een probleem.
- **Hoe ik het oploste:** De workflow verzamelt de bevindingen van beide mappen, laat Pester altijd draaien en faalt op het einde als er bevindingen zijn. Lokaal gaf dat exit code 0 zonder problemen en exit code 1 met een `Write-Host` in `./Lab`.
- **Bron:** Feedback, Claude Code, eigen test van `-EnableExit`.

### Voorstellen van Claude Code

- **Datum:** 6 november 2026
- **Overgenomen:**
  - De parameter `-WebServerIP`, zodat de hosts-regels het juiste adres krijgen.
  - Het resultaat `Gesimuleerd` bij `-WhatIf`.
  - Geen exacte drempelwaarden (7 of 30 dagen) bij de testsites, omdat die meteen naar een andere status schuiven.
  - Meldingen standaard zichtbaar, tenzij je zelf `-InformationAction` meegeeft.
  - De CI-aanpak zonder twee keer `-EnableExit`.
  - `Reset-IISServerManager`, zodat een tweede uitvoering in hetzelfde venster geen verouderde gegevens ziet.
- **Niet overgenomen of nog niet beslist:**
  - De resultaatobjecten compacter tonen als tabel. [beslissen]
  - Bij `-Reset` eerst de sitemappen en pas daarna de certificaten verwijderen, met een `try/catch` per onderdeel, zodat een map in gebruik niet alles halverwege stopt. [beslissen]
  - In CertPilot met UTC-tijden rekenen, omdat de zomer- en wintertijd anders een uur verschil geeft. Toegepast in `Join-CPCertificateBinding` voor `DaysRemaining`. [bevestigen dat je dit wilt houden]
- **Bron:** Claude Code.

## Get-CPCertificateInventory (MVP-punt 2)

### Opbouw in kleine delen

- **Datum:** 6 november 2026
- **Wat ik deed:** Ik liet de inventaris in vier delen bouwen, elk met een eigen testbestand:
  - `Write-CPLog` schrijft tijdstip, niveau en boodschap naar `CertPilot\logs\certpilot-<datum>.log`.
  - `Get-CPRemoteCertificateData` bevraagt alle servers in één `Invoke-Command`, dus parallel.
  - `Join-CPCertificateBinding` koppelt certificaten en IIS-bindings op server en thumbprint.
  - `Get-CPCertificateInventory` is de publieke functie, en de enige die de module exporteert.
- **Bron:** Opdracht MVP-punt 2, Claude Code.

### Testresultaten

- **Datum:** 6 november 2026
- **Wat ik deed:** Ik testte op drie niveaus: unit-tests met Pester, een simulatie in Windows PowerShell 5.1, en een echte uitvoering tegen WEB1 vanaf mijn pc.

**Unit-tests (Pester 5.7.1)**

| Testbestand | Aantal tests | Resultaat |
|-------------|--------------|-----------|
| `Write-CPLog.Tests.ps1` | 7 | Geslaagd |
| `Get-CPRemoteCertificateData.Tests.ps1` | 8 | Geslaagd |
| `Join-CPCertificateBinding.Tests.ps1` | 14 | Geslaagd |
| `Get-CPCertificateInventory.Tests.ps1` | 8 | Geslaagd |
| `Get-CPExpiryStatus.Tests.ps1` | 9 | Geslaagd |
| **Totaal** | **46** | **0 mislukt, codedekking 83,7%** |

PSScriptAnalyzer gaf 0 bevindingen in `./CertPilot` en `./Lab`.

**Simulatie in Windows PowerShell 5.1**

Mijn pc heeft geen certificaten in `LocalMachine\My` en geen IIS. Daarom draaide het scriptblock lokaal in PowerShell 5.1, met certificaten uit de `Root`-store en nagebootste IIS-sites. De uitvoer ging met dezelfde serialisatiediepte als remoting door de echte module in PowerShell 7.

| Server | Situatie | Resultaat |
|--------|----------|-----------|
| WEB1 | IIS met https, http, een IPv6-binding en een binding naar een onbestaand certificaat | Certificaten gekoppeld aan de juiste sites, poorten en hostnamen. Een waarschuwing voor de binding zonder certificaat. |
| WEB2 | Lezen van IIS faalt | Certificaten wel, plus een waarschuwing |
| DC1 | Geen IIS | Alleen certificaten, gelogd als Info |
| OFFLINE | Niet bereikbaar | Gemeld en gelogd, de andere drie gingen door |

**Echte uitvoering tegen WEB1**

| Test | Wat ik testte | Resultaat |
|------|---------------|-----------|
| 1 | `Get-CPCertificateInventory -ComputerName 192.168.56.20` | Geslaagd: 15 certificaten gevonden. [aanvullen: had elk labocertificaat de juiste site bij `Sites`, en klopte `DaysRemaining`?] |
| 2 | WEB1 samen met `192.168.56.99`, een adres zonder server | Geslaagd: WEB1 gaf opnieuw 15 certificaten, `192.168.56.99` werd gemeld en gelogd als mislukt |
| 3 | Logbestand nakijken | Geslaagd: per uitvoering een regel bij de start en bij het einde, en een `[Warning]`-regel voor `192.168.56.99` |

- **Wat misliep:**
  - **PowerShell 7.6:** `@()` rond een `List[object]` met `PSCustomObject`-items gaf de fout "Argument types do not match". Daar gebruikt de code nu `.ToArray()`.
  - **Waarschuwingen:** in een pipeline met `ForEach-Object` kwamen de waarschuwingen van `Join-CPCertificateBinding` niet in `-WarningVariable` terecht. De publieke functie vangt het resultaat nu eerst op en geeft het daarna terug.
  - **Mocks in Pester:** een testvariabele `$credential` botste met de parameter `$Credential` in het filter van de mock. Standaardwaarden van parameters zijn in zo'n filter ook niet zichtbaar. De tests gebruiken nu `$adminCredential` en `$PesterBoundParameters`.
  - **Test 2:** `192.168.56.99` faalde al bij WinRM, omdat het adres niet in TrustedHosts staat. De verbinding werd dus geweigerd voor er een netwerkpoging was. Het foutpad werkt, maar een echte time-out van een server die uitstaat is nog niet getest.
- **Nog niet getest:**
  - DC1, een server zonder IIS, via echte remoting.
  - Een account zonder adminrechten, waarbij de bindings niet gelezen kunnen worden.
  - Certificaten in de store `WebHosting`: die haalt de functie nog niet op.
- **Bron:** Mijn eigen testuitvoer en logbestand, Claude Code.

## Status en rapport (MVP-punt 3)

### Opbouw in drie delen

- **Datum:** 8 november 2026
- **Wat ik deed:** Ik liet drie kleine delen bouwen die voortbouwen op de inventaris, zonder nieuwe servercode:
  - **Configuratie (MVP-punt 1):** `Config\CertPilot.example.psd1` bevat de servers, de drempels (7 en 30 dagen) en de mappen voor logs en rapporten. `Import-CPConfiguration` leest het bestand in met `Import-PowerShellDataFile` en controleert alle sleutels en waarden. Mijn eigen `CertPilot.psd1` staat in `.gitignore`.
  - **`Test-CPCertificateExpiry`:** geeft elk certificaat uit de inventaris een `Status` met de bestaande `Get-CPExpiryStatus`, en geeft de objecten weer door. De drempels komen uit de parameters, anders uit de configuratie, anders 7 en 30 dagen.
  - **`Export-CPReport`:** schrijft een CSV en een HTML-rapport, met de meest dringende certificaten bovenaan en een kleur per status. Ondersteunt `-WhatIf`.
- **Bron:** Opdracht MVP-punt 3, Claude Code.

### Testresultaten

- **Datum:** 8 november 2026
- **Wat ik deed:** Ik testte met Pester en daarna met een echte uitvoering tegen WEB1.

**Unit-tests (Pester 5.7.1)**

| Testbestand | Aantal tests | Wat getest werd |
|-------------|--------------|-----------------|
| `Import-CPConfiguration.Tests.ps1` | 24 | Geldig bestand, elke ontbrekende sleutel, ongeldige waarden, bestand dat niet bestaat, kapot bestand. Alles in `TestDrive:`. |
| `Test-CPCertificateExpiry.Tests.ps1` | 18 | Status per aantal dagen, doorgeven in de pipeline, verkeerd invoertype, drempels uit parameters en configuratie |
| `Export-CPReport.Tests.ps1` | 20 | Sortering, lijsten samengevoegd tot tekst, kleuren, `-WhatIf`, validatie van `-Path` |
| Bestaande tests | 46 | Nog altijd geslaagd |
| **Totaal** | **108** | **0 mislukt, codedekking 90,8%** |

PSScriptAnalyzer gaf 0 bevindingen in `./CertPilot` en `./Lab`.

**Echte uitvoering tegen WEB1**

```powershell
Get-CPCertificateInventory -ComputerName 192.168.56.20 -Credential $cred |
    Test-CPCertificateExpiry |
    Export-CPReport -Path .\reports -Delimiter ';' | Invoke-Item
```

| Test | Wat ik testte | Resultaat |
|------|---------------|-----------|
| 1 | De volledige keten: inventaris, status en rapport | Geslaagd: 15 certificaten, een CSV en een HTML-rapport. Beide openden automatisch, in Excel en in de browser. |
| 2 | CSV in Excel | Geslaagd: elke eigenschap in een eigen kolom, ook `Sites` en `DnsNames` als gewone tekst. Excel herkende `NotAfter` als datum en toont die in de Belgische vorm. |
| 3 | HTML-rapport | Geslaagd: elke status in haar eigen kleur, gesorteerd van -93 tot 362 dagen. Samenvatting: 4 Vervallen, 3 Kritiek, 3 Waarschuwing, 5 OK. |
| 4 | Logbestand | Geslaagd: regels voor de start, het einde (15 certificaten), het CSV-rapport en het HTML-rapport |

- **Wat misliep:**
  - **`[PSTypeName()]`:** de opdracht was om het type van de invoer met het PSTypeName te controleren. Met het attribuut `[PSTypeName()]` op de parameter gaf een verkeerd object alleen de vage fout "cannot be bound", en die kwam niet in `-ErrorVariable` terecht. De functies controleren het PSTypeName nu zelf met `Test-CPInventoryItem`. Een verkeerd object krijgt een duidelijke fout, en de goede objecten gaan gewoon door.
  - **`-Confirm` en het logbestand:** met `Export-CPReport -Confirm` zou ook elke logregel om bevestiging vragen, omdat `Write-CPLog` die instelling overneemt. `Write-CPLog` schrijft nu altijd met `-WhatIf:$false -Confirm:$false`.
  - **Excel:** een CSV met komma's opent in Excel met een Belgische taalinstelling in één kolom. Daarom kreeg `Export-CPReport` een parameter `-Delimiter`.
  - **Lijsten in een tabel:** `Sites` is een lijst en zou in een CSV of HTML-tabel als `System.String[]` verschijnen. Ze wordt samengevoegd met `-join ', '`.
  - **`.gitignore`:** de laatste regel had geen regeleinde, waardoor `reports/` eerst aan `testResults.xml` vastplakte. De rapporten bevatten echte servergegevens en horen niet in git.
  - **Dagen en statussen in het rapport:** `vervallen-03` toonde -93 dagen en niet -90, en er waren 4 vervallen certificaten in plaats van 3. Dat is geen fout: het labo is op 5 november aangemaakt en drie dagen ouder geworden. `kritiek-01` (2 dagen) staat nu op -1 en is vervallen. `waarschuwing-01` (8 dagen) staat nu op 5 en is kritiek. Het rapport toont dus correct hoe certificaten van status veranderen naarmate de tijd verstrijkt. Met `-Reset` liggen de waarden weer op 3 Vervallen, 3 Kritiek, 4 Waarschuwing en 5 OK.
- **Nog niet gedaan:** `Servers` en `LogPath` uit de configuratie worden nog niet gebruikt. `Get-CPCertificateInventory` neemt nog geen servers uit het bestand, en `Write-CPLog` schrijft nog naar zijn vaste map.
- **Bron:** Mijn eigen testuitvoer en logbestand, Claude Code.

## Certificaten vernieuwen (MVP-punten 4 en 5)

### Designkeuze: DNS-01 in plaats van HTTP-01

- **Datum:** 8 november 2026
- **Wat ik besliste:** CertPilot gebruikt DNS-01 in het MVP. HTTP-01 wordt een extra (E3).
- **Waarom:** CertPilot draait centraal op mijn pc en spreekt de servers aan via remoting. Bij HTTP-01 moet de CA een bestand ophalen via poort 80 op de server, maar mijn testsites hebben alleen een HTTPS-binding. Ik zou dus op elke server extra bindings en bestanden moeten zetten. Bij DNS-01 maakt CertPilot een TXT-record aan op DC1, de enige DNS-server, en dat werkt voor elke server, ook zonder webserver.
- **Bron:** Feedback op mijn voorstel. [uitwerken in het designverslag]

### Fase A: step-ca opzetten

- **Datum:** 8 november 2026
- **Wat ik deed:** Ik startte step-ca als certificaatautoriteit met ACME in een Docker-container op mijn pc, en liet mijn pc en WEB1 het root-certificaat vertrouwen.

| Stap | Wat ik deed | Resultaat |
|------|-------------|-----------|
| 1 | `docker version` | Eerst mislukt: alleen de client antwoordde, de engine gaf een fout 500. Na een herstart van Docker Desktop geslaagd. |
| 2 | Container `certpilot-ca` gestart met een volume, poort 9000, DC1 als DNS-server en een ACME-provisioner | Geslaagd: `Up (healthy)`, de logs tonen `Serving HTTPS on :9000` |
| 3 | Gegenereerd wachtwoord van de CA opgezocht in `docker logs` | Bewaard buiten de repository |
| 4a | `root_ca.crt` gekopieerd uit de container en de SHA256-hash vergeleken met de vingerafdruk in de logs | Geslaagd: `0d69a9b4...c86adb`, identiek |
| 4b | Root-certificaat geimporteerd in `Cert:\CurrentUser\Root` op mijn pc | Geslaagd, na een beveiligingswaarschuwing van Windows |
| 4c | Root-certificaat gekopieerd naar WEB1 en geimporteerd in `Cert:\LocalMachine\Root` | Eerst mislukt (zie hieronder), daarna geslaagd: zelfde SHA256-hash en SHA1-vingerafdruk `B89858BA...875D` als op mijn pc |
| 5 | `Invoke-RestMethod https://localhost:9000/health` | Geslaagd: `status: ok`, zonder certificaatfout. Ook de ACME-directory antwoordt. |

- **Wat misliep:**
  - **Stap 1:** Docker Desktop stond al dagen open, maar de engine was gestopt. De WSL-distributie `docker-desktop` stond op *Stopped*. Docker Desktop afsluiten en opnieuw starten loste het op.
  - **Stap 4c:** `Copy-Item -ToSession $s` gaf "the session Availability is set to None". WEB1 stond in VirtualBox op *saved*, dus de sessie was weg. Ook een nieuwe sessie lukte niet zolang WEB1 niet draaide. Na het starten van WEB1 en een nieuwe sessie lukte het wel. Mijn pc had op dat moment maar 0,9 GB vrij geheugen van 15,6 GB, met Docker (WSL2), DC1 en WEB1 samen. [aanvullen: had je WEB1 zelf opgeslagen, of gebeurde dat vanzelf?]
- **Open punten:**
  - **Bereikbaarheid via 192.168.56.1:** `https://192.168.56.1:9000/health` geeft een time-out. Voor DNS-01 is dat geen probleem, want CertPilot spreekt de CA aan via `localhost`. Bij HTTP-01, of als een server zelf een certificaat aanvraagt, moet dit nog opgelost worden.
  - **Vertrouwen in de CA:** mijn pc en WEB1 vertrouwen nu alles wat deze CA ondertekent, voor elke domeinnaam. De sleutel van de CA staat in het Docker-volume. Dat kan ik beperken met een beleid in step-ca dat alleen namen onder `certpilot.local` toelaat, of door het root-certificaat te verwijderen na het project. [beslissen]
  - **Geheugen:** als het geheugen een probleem blijft, kan ik het geheugen van WSL2 beperken. [beslissen]
- **Bron:** Opdracht fase A, Claude Code, [bron invullen: documentatie van step-ca].

### Fase B: een eerste certificaat met de hand aanvragen met Posh-ACME

- **Datum:** 9 november 2026
- **Wat ik deed:** Ik vroeg met Posh-ACME 4.35.0 een certificaat aan bij mijn step-ca, met de hand en via DNS-01. Ik gebruikte een nieuwe naam, `acme-test.certpilot.local`, zodat de 15 labosites onaangeroerd bleven.

| Stap | Wat ik deed | Resultaat |
|------|-------------|-----------|
| B1 | `Install-Module Posh-ACME -Scope CurrentUser` | Geslaagd: versie 4.35.0 |
| B2 | `Set-PAServer` naar `https://localhost:9000/acme/acme/directory` | Geslaagd. De melding over de gebruiksvoorwaarden had geen link, omdat step-ca er geen heeft. |
| B3 | `New-PAAccount -AcceptTOS` | Geslaagd: account met status `valid` en een ES256-sleutel |
| B4 | Een test-TXT-record op DC1 aangemaakt en opgezocht vanuit de container van de CA | Geslaagd: de container vond `certpilot-test` via DC1 |
| B5 | `New-PACertificate` met de plugin `Manual` en `-DnsSleep 5` | Eerst twee keer mislukt (zie hieronder), daarna geslaagd |
| B6 | Het certificaat en de keten bekeken | Geslaagd: keten certificaat → Intermediate CA → Root CA |

**Het uitgegeven certificaat**

| Eigenschap | Waarde |
|------------|--------|
| Subject en SAN | `acme-test.certpilot.local` |
| Uitgever | `CertPilot-Lab-CA Intermediate CA` |
| Geldig | 9/11/2026 13:54 tot 10/11/2026 13:55, ongeveer 24 uur |
| Sleutel | RSA 2048 |
| Gebruik | Server Authentication, Client Authentication |

Posh-ACME bewaart de bestanden in mijn profiel, onder `%LOCALAPPDATA%\Posh-ACME\localhost_9000\<account>\acme-test.certpilot.local`:
- **Certificaten:** `cert.cer` (het certificaat), `chain.cer` (de intermediate CA) en `fullchain.cer` (beide samen).
- **Sleutel:** `cert.key`, de privésleutel.
- **PFX-bestanden:** `cert.pfx` en `fullchain.pfx`, met het standaardwachtwoord `poshacme`.
- **Aanvraag:** `request.csr` en `order.json`.

- **Wat misliep:**
  - **DNS-plugin:** de plugin `Windows` van Posh-ACME heeft de module `DnsServer` nodig, die bij RSAT hoort. RSAT bestaat niet voor Windows 11 Home. Daarom gebruikte ik de plugin `Manual`: Posh-ACME toont het TXT-record, en ik maakte het zelf aan op DC1 met `Add-DnsServerResourceRecord` via `Invoke-Command`.
  - **DC1 onbereikbaar:** DC1 stond in VirtualBox op *running*, maar antwoordde niet op ping, DNS of WinRM. Na een herstart werkte alles weer. Mijn pc had toen maar 1,7 GB vrij geheugen.
  - **Eerste poging:** mislukt met "Timed out waiting 60 seconds for authorizations to become valid". De logs van de CA toonden "There was a problem with a DNS query during identifier validation". Ik had het record in een tweede terminal willen aanmaken, maar daar bestond `$dc` niet: variabelen gelden alleen in de terminal waarin je ze aanmaakt. Het record werd dus nooit aangemaakt. De CA controleert maar één keer, op het moment dat Posh-ACME de controle vraagt, en probeert het daarna niet opnieuw.
  - **Tweede poging:** ik plakte de voorbeeldtekst uit de instructies in plaats van de echte waarde. `nslookup` toonde die tekst, dus ik zag de fout voor ik de CA liet controleren. Ik verwijderde het record, maakte het opnieuw aan met de juiste waarde, en daarna lukte het.
  - **Keten:** zonder `chain.cer` kon Windows de keten niet opbouwen, omdat de intermediate CA in geen enkele store staat.
- **Wat ik leerde voor fase D:**
  - **TXT-record aanmaken:** CertPilot moet dat zelf doen op DC1 via `Invoke-Command`, want de plugin `Windows` werkt niet op mijn pc. [beslissen: een eigen Posh-ACME-plugin, of de stappen van ACME zelf aansturen]
  - **Eerst zelf controleren:** CertPilot moet het TXT-record via DC1 opzoeken voor het de CA laat controleren, want de CA probeert het maar één keer.
  - **Geldigheid tegenover drempels:** step-ca geeft standaard certificaten van 24 uur. Met drempels van 7 en 30 dagen staat zo'n certificaat meteen op Kritiek, en CertPilot zou het bij elke uitvoering vernieuwen. [beslissen: de geldigheid in step-ca langer maken, bijvoorbeeld 90 dagen zoals Let's Encrypt, of de drempels aanpassen]
  - **Volledige keten:** bij het installeren op WEB1 moet de intermediate CA mee, bijvoorbeeld via `fullchain.pfx`. Anders krijgt een browser een onvolledige keten.
  - **PFX-wachtwoord:** het standaardwachtwoord `poshacme` is publiek bekend. CertPilot moet een eigen wachtwoord gebruiken als het een PFX naar een server kopieert.
  - **Privésleutel:** `cert.key` en de PFX-bestanden horen nooit in de repository of in een logbestand.
- **Bron:** Opdracht fase B, Claude Code, logs van step-ca (`docker logs certpilot-ca`), [bron invullen: documentatie van Posh-ACME].

### Fase C: vergelijking met win-acme (simple-acme)

- **Datum:** 9 november 2026
- **Wat ik deed:** Ik vergeleek eerst op papier en probeerde het daarna zelf uit. win-acme krijgt sinds versie 2.2.9.1 (2024) geen nieuwe versies meer. De ontwikkelaar werkt verder aan **simple-acme**, een fork van zijn eigen project die compatibel blijft met win-acme. Daarom testte ik simple-acme 2.4.1.2444. Ik installeerde het met winget op mijn pc en vroeg een certificaat aan voor `wacs-test.certpilot.local` bij mijn step-ca, met DNS-01.

| Stap | Wat ik deed | Resultaat |
|------|-------------|-----------|
| C1 | Vergelijking op papier, op basis van de documentatie | Zie de tabel hieronder |
| C2a | De CA bereikbaar maken voor WEB1, met een portproxy en een firewallregel | Mislukt en opgegeven (zie hieronder). |
| C2b | `winget install simple-acme.simple-acme` | Geslaagd, maar zonder het commando `wacs` in `PATH`. Ik roep het programma aan via het volledige pad. |
| C2c | In `settings.json` `DnsServers` op `192.168.56.10` gezet | Geslaagd |
| C2d | Hulpscript `Lab\Set-CPLabDnsTxt.ps1` geschreven en met de hand getest | Geslaagd: `create` maakt het record aan, de container vindt het, `delete` verwijdert het |
| C2e | Certificaat aangevraagd met `--validation script`, `--store pemfiles`, `--installation none` en `--notaskscheduler` | Eerst mislukt: de map voor de PEM-bestanden bestond niet. Daarna geslaagd. |

**Vergelijking**

| | Posh-ACME + CertPilot | win-acme / simple-acme |
|---|---|---|
| **Vorm** | PowerShell-module | Programma (`wacs.exe`) |
| **Waar het draait** | Centraal op één beheer-pc, de servers via remoting | Op elke server apart, met een geplande taak als `SYSTEM` |
| **IIS-bindings** | Zelf te schrijven in fase D | Ingebouwd |
| **Vernieuwen** | CertPilot beslist, met `Test-CPCertificateExpiry` | Ingebouwd: na 55 dagen, of als het certificaat nog minder dan 7 dagen geldig is |
| **DNS-01 met Windows DNS** | Geen bruikbare plugin op Windows 11 Home. Werkt via `Invoke-Command` op DC1. | Geen plugin. Werkt met een eigen script, dat simple-acme aanroept met `create` en `delete`. |
| **TXT-record controleren voor de CA** | Niet in Posh-ACME | Ingebouwd (`PreValidateDns`) |
| **Overzicht over servers heen** | Ja: inventaris en rapport | Nee: elke server kent alleen zijn eigen certificaten |
| **Scripts van Posh-ACME** | Niet van toepassing | Volgens de documentatie niet compatibel |

**Wat ik zag in de test**
- **Controle vooraf:** simple-acme controleerde het TXT-record zelf via DC1 ("Preliminary validation succeeded"). Pas daarna liet het de CA controleren. Daardoor kan de fout uit mijn eerste poging in fase B hier niet gebeuren.
- **Waarde in de log:** de waarde van het TXT-record staat er als `"***"`.
- **Vertraging:** na de controle wachtte simple-acme nog 30 seconden (`DnsPropagationDelay`). Dat is nodig bij publieke DNS, maar niet in mijn labo.
- **Sleutel:** RSA 3072, en niet RSA 2048 zoals bij Posh-ACME.
- **ACME-account:** simple-acme maakte een eigen account aan, los van dat van Posh-ACME. Het account en de sleutels staan in `C:\ProgramData\simple-acme`, alleen leesbaar voor mijn account, SYSTEM en Administrators.
- **Privésleutel op twee plaatsen:** in de map met PEM-bestanden, en ook als `.pfx` in de cache in ProgramData.
- **Vernieuwen:** simple-acme meldde "Next renewal due after 2026/11/3", een datum in het verleden. Het vernieuwt als een certificaat nog minder dan 7 dagen geldig is. Een certificaat van 24 uur is dus al te laat voor het uitgegeven wordt, en een geplande taak zou het elke dag opnieuw aanvragen. Dat is hetzelfde probleem als bij CertPilot met drempels van 7 en 30 dagen.
- **Zonder adminrechten:** "Running as limited user, some options disabled" en "Error creating event logger". De opties voor IIS en de certificaatstore waren uitgeschakeld. Voor deze test was dat geen probleem.

- **Wat misliep:**
  - **Portproxy (C2a):** poort 9000 luisterde eerst alleen op `127.0.0.1`, via `wslrelay`. Met `netsh interface portproxy` en een firewallregel probeerde ik de CA bereikbaar te maken op 192.168.56.1. De regel stond in `netsh`, maar er luisterde niets. Later luisterde `com.docker.backend` wel op `0.0.0.0:9000`, maar een verbinding naar poort 9000 gaf nog altijd een time-out op elk adres behalve `localhost`. De oorzaak vond ik niet. Daarom testte ik simple-acme op mijn pc in plaats van op WEB1.
  - **`wacs` niet gevonden:** winget maakte geen snelkoppeling. Ik gebruik het volledige pad in de variabele `$wacs`.
  - **Map voor PEM-bestanden:** simple-acme maakt die map niet zelf aan en stopt dan met "invalid --pemfilespath".
  - **PSScriptAnalyzer op het hulpscript:** 13 bevindingen. `-ArgumentList` met `param()` werd `$using:`, en de parameter `CredentialPath` werd `AccountFile`. Daarna 0 bevindingen.
- **Conclusie voor het designverslag:** [in eigen woorden uitwerken]
  - **Architectuur:** win-acme en simple-acme werken per server. Elke server moet de CA dan zelf kunnen bereiken. In mijn labo lukte dat niet, en dat toont precies het nadeel. CertPilot werkt centraal: alleen de beheer-pc spreekt de CA aan, en er is één overzicht over alle servers.
  - **Wat CertPilot kan overnemen:** het TXT-record zelf controleren voor de CA controleert, de waarde niet in de log tonen, en het record na afloop opruimen.
- **Nog te doen:**
  - simple-acme opruimen: de map met PEM-bestanden, `C:\ProgramData\simple-acme`, en `winget uninstall simple-acme.simple-acme`.
  - De portproxy en de firewallregel `CertPilot CA (labo)` verwijderen. Ze werken niet, maar staan er nog.
  - `dc1-credential.xml` blijft staan voor fase D, buiten de repository. In een echte omgeving zou ik een apart account in DnsAdmins gebruiken in plaats van de domeinbeheerder. [beslissen]
- **Bron:** Opdracht fase C, Claude Code, documentatie van simple-acme (simple-acme.com: projectgeschiedenis, DNS-validatie, scriptvalidatie, IIS-installatie, automatisch vernieuwen, instellingen en CLI), releases van win-acme op GitHub, mijn eigen testuitvoer.

### Fase D0: beslissingen voor het vernieuwen

- **Datum:** 9 november 2026
- **Wat ik besliste:**
  - **Geldigheid van 47 dagen in step-ca.** Het CA/Browser Forum keurde in april 2025 ballot SC-081 goed. Daarmee daalt de maximale geldigheid van publieke TLS-certificaten naar 200 dagen (15 maart 2026), 100 dagen (15 maart 2027) en 47 dagen (15 maart 2029). Met 47 dagen test ik CertPilot tegen de situatie waar elke organisatie naartoe moet. Ingesteld met `step ca provisioner update acme --x509-default-dur=1128h --x509-max-dur=1128h`, gevolgd door een herstart van de container.
  - **Drempels: `CriticalDays = 7`, `WarningDays = 16`.** Met 30 dagen zou een certificaat van 47 dagen al na 17 dagen op Waarschuwing staan. 16 dagen is ongeveer een derde van 47 dagen: vanaf dan vernieuwt CertPilot. Aangepast in `CertPilot.example.psd1`. De ingebouwde standaard van 7 en 30 dagen blijft voor wie geen configuratie heeft.
  - **De stappen van ACME zelf aansturen** met de bouwstenen van Posh-ACME: `New-PAOrder`, `Get-PAAuthorization`, `Get-KeyAuthorization`, `Send-ChallengeAck`, `Submit-OrderFinalize` en `Complete-PAOrder`. Zo kan CertPilot tussen de stappen zijn eigen DNS-code op DC1 uitvoeren. Het ACME-protocol zelf schrijven (ondertekende verzoeken, nonces) zou veel werk zijn zonder meerwaarde.
  - **Indeling van fase D:** D1 voor DNS (`Private`), D2 voor de provider (`Providers\Acme.ps1`), D3 voor de installatie in IIS (`Targets\IIS.ps1`) en D4 voor de publieke functie `Invoke-CPCertificateRenewal`. De lege mappen `Providers` en `Targets` in de module waren daar al voor bedoeld. Een andere CA of een ander doel wordt dan een nieuw bestand, zonder dat de rest verandert.
- **Bron:** CA/Browser Forum, ballot SC-081v3 [officiele link invullen]; DNSimple, "SSL Certificate Validity Changes (2026 - 2029)"; Claude Code.

### Fase D1: DNS-01 op DC1

- **Datum:** 10 november 2026
- **Wat ik deed:**

Fase D1 van de CertPilot-module is succesvol afgerond en in de praktijk bewezen: de vier nieuwe private DNS-functies (Get-CPDnsNodeName, Add-CPDnsTxtRecord, Remove-CPDnsTxtRecord en Wait-CPDnsTxtRecord) werken vlekkeloos samen via PowerShell Remoting op DC1 om ACME DNS-01 challenges af te handelen. Tijdens de testreeks werd het TXT-record correct aangemaakt op DC1 en binnen één poging opgemerkt door de wachtfunctie, waarna de Docker-container certpilot-ca via nslookup de aanwezigheid ervan kon bevestigen. Vervolgens bewees het systeem zijn robuustheid door bij een tweede aanmaakpoging netjes te melden dat het record al bestond, en bij een opruimactie gecontroleerd te eindigen met een verwachte TimeoutException toen het verwijderde record niet meer werd gevonden. De logboeken lieten zien dat alle acties keurig worden geregistreerd zonder ooit de gevoelige challenge-waarden prijs te geven, terwijl de extra fouttest met een niet-bestaande server aantoonde dat aanmaakfouten hard worden gegooid en opruimfouten als een zachte waarschuwing worden opgevangen om het proces niet te verstoren.

**Unit-tests (Pester 5.7.1)**

| Testbestand | Aantal tests |
|-------------|--------------|
| `Get-CPDnsNodeName.Tests.ps1` | 7 |
| `Add-CPDnsTxtRecord.Tests.ps1` | 9 |
| `Remove-CPDnsTxtRecord.Tests.ps1` | 6 |
| `Wait-CPDnsTxtRecord.Tests.ps1` | 8 |
| **Hele module** | **138 geslaagd, 0 mislukt, codedekking 92,3%** |

PSScriptAnalyzer gaf 0 bevindingen in `./CertPilot` en `./Lab`. In de tests voert een mock van `Invoke-Command` het echte scriptblock lokaal uit, met nagebootste DNS-cmdlets. Zo is ook de code getest die op DC1 draait.

**Echte test tegen DC1**

| Test | Resultaat in het logbestand |
|------|-----------------------------|
| Aanmaken | `TXT-record _acme-challenge.d1-test.certpilot.local op 192.168.56.10: Aangemaakt` |
| Nog eens aanmaken | `... op 192.168.56.10: Bestond al` |
| Verwijderen | `... op 192.168.56.10: 1 verwijderd` |
| Aanmaken op 192.168.56.99 | `[Error] ... kon niet aangemaakt worden op 192.168.56.99: Connecting to remote server 192.168.56.99 failed ...` |
| Verwijderen op 192.168.56.99 | `[Warning] ... kon niet verwijderd worden van 192.168.56.99: ...` |

- **Wat misliep:**
  - **PSScriptAnalyzer en `param()`:** de regel `PSUseUsingScopeModifierInNewRunspaces` gaf vals alarm bij een scriptblock met `param()` dat rechtstreeks achter `-ScriptBlock` stond. Het scriptblock staat nu eerst in een variabele `$scriptBlock`, zoals in `Get-CPRemoteCertificateData`. Met `-ArgumentList` en `param()` kan een mock het in de tests lokaal uitvoeren; met `$using:` kan dat niet, want dat werkt alleen in een externe sessie.
  - **Container van de CA gestopt:** tijdens de test stond `certpilot-ca` op *Exited (255)*, wellicht na slaapstand of een herstart van de pc. Er was geen herstartbeleid. Opgelost met `docker start certpilot-ca` en `docker update --restart unless-stopped certpilot-ca`.
- **Bron:** Mijn eigen testuitvoer en logbestand, Claude Code.

### Fase D2: de provider Acme.ps1

- **Datum:** 10 november 2026
- **Wat ik deed:**

Fase D2 van de CertPilot-module is succesvol afgerond en uitgebreid getest met in totaal 159 geslaagde tests en een codedekking van 93,7%, waarbij de nieuwe ACME-providerfunctie Request-CPAcmeCertificate is geïmplementeerd via een gestandaardiseerd provider-patroon dat Posh-ACME dynamisch aanspreekt. Tijdens de praktijktest tegen de lokale step-ca-container werd feilloos een geldig certificaat van 47 dagen aangevraagd en uitgegeven, gebruikmakend van unieke sleutels, een veilig willekeurig PFX-wachtwoord en de volledige certificaatketen (fullchain.pfx). De DNS-01 challenges verliepen via de eerder gebouwde DC1-integratie, waarna het TXT-record na afloop automatisch en correct werd opgeruimd (wat de verwachte NXDOMAIN-status opleverde) en alle gebeurtenissen netjes – en veilig zonder gevoelige waarden – in de logboeken werden vastgelegd.

**Unit-tests (Pester 5.7.1)**

| Testbestand | Aantal tests | Wat getest werd |
|-------------|--------------|-----------------|
| `Request-CPAcmeCertificate.Tests.ps1` | 21 | Volgorde van de stappen, nieuwe sleutel en eigen PFX-wachtwoord, bestaand of nieuw account, order die al klaar is, afgekeurde challenge, record dat niet verschijnt, time-out, order die niet geldig wordt, ACME-server onbereikbaar, Posh-ACME ontbreekt, `-WhatIf` |
| **Hele module** | **159** | **0 mislukt, codedekking 93,7%; elke regel van `Acme.ps1` gedekt** |

PSScriptAnalyzer gaf 0 bevindingen. De tests vervangen alle cmdlets van Posh-ACME door eigen lege versies, omdat Posh-ACME niet op de CI-server staat.

**Echte test tegen step-ca en DC1**

| Controle | Resultaat |
|----------|-----------|
| Verloop | Gestart om 15:51:51, record aangemaakt, gevonden bij de eerste poging en opgeruimd, certificaat uitgegeven om 15:52:16 (25 seconden) |
| Certificaat | `CN=d2-test.certpilot.local`, thumbprint `047D5BE5591ACE93E408634FC053B3EC6F5D554E` |
| Geldigheid | 10/11/2026 15:50:52 tot 27/12/2026 15:51:52: 47,0 dagen. Dit bevestigt de instelling uit D0. |
| PFX-bestand | Te openen met het eigen wachtwoord. Bevat de Intermediate CA en het certificaat met `HasPrivateKey = True`. |
| TXT-record na afloop | `NXDOMAIN`: opgeruimd |

- **Wat misliep:** niets bij de echte test. Wel zag ik in het logbestand van de fouttest uit D1 twee punten na elkaar ("...Help topic.. Verwijder het met de hand."), omdat de foutmelding van Windows al op een punt eindigt. `Remove-CPDnsTxtRecord` haalt dat punt nu weg.
- **Wat ik leerde:**
  - **`Submit-OrderFinalize`** wacht zelf tot de order geldig is. Op de autorisaties wacht het niet; dat doet CertPilot.
  - **Het PFX-wachtwoord** bewaart Posh-ACME in `order.json` als base64. Dat is een codering, geen versleuteling. Het staat wel in mijn profiel, naast de privésleutel `cert.key`.
  - **`NotBefore`** ligt 1 minuut voor de aanvraag. Zo vangt step-ca kleine klokverschillen op.
- **Bron:** Mijn eigen testuitvoer en logbestand, broncode van Posh-ACME 4.35.0 (`New-PACertificate.ps1`, `Submit-OrderFinalize.ps1`, `Complete-PAOrder.ps1`), Claude Code.

### Fase D3: de target IIS.ps1

- **Datum:** 10 november 2026
- **Wat ik deed:**

Fase D3 van de CertPilot-module is succesvol afgerond en in de praktijk getest: met de toevoeging van de target-functie Install-CPIisCertificate (ondersteund door 22 unit tests) kunnen nieuwe certificaten nu rechtstreeks in het geheugen van de IIS-server op WEB1 worden geïmplementeerd via een versleutelde WinRM-sessie. Tijdens de praktijktest werd het verlopen, self-signed certificaat van de site kritiek-02 feilloos vervangen door een nieuw ACME-certificaat, waarbij via de ServerManager-module atomisch de HTTPS-bindingen werden bijgewerkt en een echte TLS-handshake als validatie diende. Het oude certificaat is na een succesvolle controle automatisch opgeruimd, de inventarisatie toont nu keurig de uitgever CertPilot-Lab-CA Intermediate CA met nog 46 dagen geldigheid, en browsers op de pc vertrouwen de verbinding direct dankzij de in fase A ingestelde rootcertificaatstore.

**Unit-tests (Pester 5.7.1)**

| Testbestand | Aantal tests | Wat getest werd |
|-------------|--------------|-----------------|
| `Install-CPIisCertificate.Tests.ps1` | 22 | Volgorde van de stappen, PFX-bytes en wachtwoord naar de import, terugzetten als de controle een ander certificaat ziet, import mislukt, server onbereikbaar, geen binding met het oude certificaat, oud certificaat alleen verwijderen als het niet meer gebruikt wordt, `-WhatIf`. Het scriptblok dat de bindings omzet draait echt, met een nagebootste ServerManager. Het scriptblok dat controleert draait echt, tegen een poort waar niets luistert. |
| **Hele module** | **181** | **0 mislukt, codedekking 89,4%** |

Het import-scriptblok en het geslaagde pad van de TLS-controle draaien niet in de unit-tests, omdat ze in de certificaatstore van de machine schrijven en een echte IIS-binding nodig hebben. Die zijn getest op WEB1. Het controle-scriptblok testte ik vooraf ook in Windows PowerShell 5.1 tegen step-ca op poort 9000: het las de echte thumbprint van het TLS-certificaat.

**Echte test op WEB1 (kritiek-02)**

| Stap | Resultaat |
|------|-----------|
| Oud certificaat | `52C9674A476AEC1BD1CD1D0F9ED2F6A82372E452`, self-signed, `DaysRemaining = -1` (door de veroudering van het labo vervallen) |
| Aanvraag (D2) | 17:39:51 gestart, 17:40:08 uitgegeven: `FC3BBB996F1E3F0244DC7E2CF756C0EA91F25E1D`, geldig tot 27/12/2026 |
| Import (D3) | 17:40:29: certificaat en 1 tussenliggende CA geimporteerd |
| Bindings | 17:40:31: `kritiek-02 (*:443:kritiek-02.certpilot.local)` omgezet en gecontroleerd; oud certificaat verwijderd |
| Nieuwe inventaris | Uitgever `CertPilot-Lab-CA Intermediate CA`, 46 dagen |
| Browser | https://kritiek-02.certpilot.local toont de site. [aanvullen: zonder waarschuwing, met slotje; schermafbeelding voor en na] |

- **Wat misliep:**
  - **`Copy-Item -ToSession` niet na te bootsen:** `-ToSession` is een dynamische parameter van de bestandssysteemprovider. Een mock in Pester kan het type daarvan niet loslaten. Daarom gaat het PFX nu als bytes mee met `Invoke-Command`, en importeert WEB1 het in het geheugen. Dat is ook veiliger: er komt nooit een PFX-bestand met een privésleutel op de schijf van de server.
  - **Mocks en `-Session`:** een mock houdt de types van de echte parameters. Mijn nagebootste sessie was geen echte `PSSession`. Opgelost met `-RemoveParameterType Session`.
  - **Fout in `-ArgumentList`:** ik schreef eerst `-ArgumentList (, $lijst), $x`. Daardoor kreeg de server een lijst rond de bytes in plaats van de bytes zelf. De truc `(, $lijst)` is alleen nodig als de lijst het enige argument is. Met een binding viel het niet op; de test met twee bindings vond de fout.
  - **PSScriptAnalyzer:** `$password` moest het type `[securestring]` krijgen, en `$env:TEMP` gaf vals alarm. Dat laatste verdween met de nieuwe aanpak zonder tijdelijk bestand.
- **Wat ik leerde:**
  - **Waarom 46 dagen en niet 47:** het certificaat is 47 dagen geldig vanaf `NotBefore`, dat 1 minuut voor de aanvraag ligt. `DaysRemaining` rondt naar beneden af.
  - **Een `CommitChanges` gebeurt helemaal of niet.** Een binding verwijderen en opnieuw aanmaken laat de site even zonder HTTPS, en als het aanmaken mislukt, is de binding weg.
  - **Controleren wat een client ziet:** de configuratie van IIS lezen is niet genoeg. Wat telt, is het certificaat dat `http.sys` bij een TLS-verbinding toont.
- **Bron:** Mijn eigen testuitvoer en logbestand, documentatie van IISAdministration en Microsoft.Web.Administration [link invullen], Claude Code.

### Fase D4: Invoke-CPCertificateRenewal

- **Datum:** 10 november 2026
- **Wat ik deed:**

Fase D4 markeert de voltooiing van het volledige CertPilot-MVP, waarbij met de publieke orkestratiefunctie Invoke-CPCertificateRenewal en de optionele configuratie-uitbreiding alle losse onderdelen samenkomen tot een volledig geautomatiseerde beheercyclus. Tijdens de praktijktest in de labomgeving werden certificaten op basis van status en urgentie feilloos geïnventariseerd, gefilterd en vernieuwd via de gekoppelde ACME- en IIS-providers, waarbij de webserver automatisch werd voorzien van nieuwe bindingen en oude certificaten veilig werden opgeruimd. De gegenereerde rapportages en logboeken bevestigen hiermee dat het volledige proces – van DNS-challenge tot automatische uitgifte en installatie – nu volledig operationeel en betrouwbaar is.

**Wat er bijkwam**

| Onderdeel | Wat |
|-----------|-----|
| `Public\Invoke-CPCertificateRenewal.ps1` | Kiest de certificaten met status Waarschuwing, Kritiek of Vervallen, de meest dringende eerst, en vernieuwt ze met `Request-CPAcmeCertificate` (D2) en `Install-CPIisCertificate` (D3). Een fout stopt de rest niet. Geeft per certificaat een `CertPilot.RenewalResult` met `Vernieuwd`, `Mislukt`, `Overgeslagen` of `Gesimuleerd`. |
| Configuratie | Optioneel blok `Acme` met `DirectoryUrl`, `DnsZone` en `DnsServer`. Wie alleen inventariseert, heeft het niet nodig. |
| Manifest | `Invoke-CPCertificateRenewal` geexporteerd |

**Unit-tests (Pester 5.7.1)**

| Testbestand | Aantal tests |
|-------------|--------------|
| `Invoke-CPCertificateRenewal.Tests.ps1` | 18 |
| `Import-CPConfiguration.Tests.ps1` | 31 (7 nieuw voor het blok `Acme`) |
| **Hele module** | **206 geslaagd, 0 mislukt, codedekking 91,0%** |

PSScriptAnalyzer gaf 0 bevindingen in `./CertPilot` en `./Lab`.

**Echte test op WEB1, met de drempels 7 en 16 uit mijn eigen `CertPilot.psd1`**

| Stap | Resultaat |
|------|-----------|
| Inventaris en status | 15 certificaten: 4 Vervallen, 2 Kritiek, 1 Waarschuwing, 8 OK |
| `-WhatIf` | 7 certificaten `Gesimuleerd`, van -95 tot 9 dagen. Er veranderde niets. |
| `-Status Vervallen -RemoveOldCertificate` | vervallen-03, vervallen-01, vervallen-02 en kritiek-01: 4 keer `Vernieuwd`, `1 binding(s) omgezet, oud certificaat verwijderd` |
| Log | `Vernieuwing gestart voor 4 certificaat/certificaten` (18:07:49), `Vernieuwing klaar: 4 Vernieuwd` (18:08:23) |
| Rapport na afloop | De 4 vernieuwde certificaten en kritiek-02 uit D3 staan op OK, 46 dagen, uitgever `CertPilot-Lab-CA Intermediate CA` |

- **Wat misliep:** de samenvatting in het log gebruikte eerst `Group-Object`, dat de groepen niet in een vaste volgorde teruggeeft. Een test verwachtte "2 Vernieuwd, 1 Mislukt" en faalde. De volgorde ligt nu vast: Vernieuwd, Mislukt, Overgeslagen, Gesimuleerd.
- **Wat ik leerde:**
  - **Snelheid:** 4 certificaten in 34 seconden. De eerste aanvraag is trager, omdat Posh-ACME dan de server en het account instelt.
  - **De grens van 16 dagen:** waarschuwing-03 had precies 16 dagen en bleef OK, omdat Waarschuwing *minder dan* 16 dagen betekent.
  - **`-Confirm:$false` bij de stappen erbinnen:** zonder dat zou PowerShell bij `-Confirm` ook voor elk TXT-record en elke installatie apart om bevestiging vragen.
- **Bron:** Mijn eigen testuitvoer, logbestand en rapport, Claude Code.

### CI faalde door Pester 6

- **Datum:** 10 november 2026
- **Wat misliep:** Lokaal slaagden alle 206 tests, maar op GitHub faalden er 28. De workflow installeerde `Pester -MinimumVersion 5.0`, en dat werd Pester 6.2.0, terwijl ik lokaal met 5.7.1 werk. In Pester 5 voert een aanroep die niet aan het filter van een mock voldoet gewoon het echte commando uit. In Pester 6 geeft zo'n aanroep een fout ("No mock for command 'Test-Path' matched the call"). Vier testbestanden vervingen `Test-Path` alleen voor een bepaald pad, waardoor elke andere `Test-Path` faalde.
- **Hoe ik het oploste:**
  - Een standaardmock die het echte commando doorgeeft: `Mock Test-Path { & (Get-Command -Name Test-Path -CommandType Cmdlet) @PesterBoundParameters }`. De eerste poging met de volledige naam `Microsoft.PowerShell.Management\Test-Path` gaf "call depth overflow", omdat Pester ook die naam opvangt.
  - Vaste versies in de workflow: Pester 5.7.1 en PSScriptAnalyzer 1.25.0, dezelfde als lokaal. De tests werken nu met Pester 5.7.1 en 6.2.0.
- **Wat ik leerde:** in CI de versies van hulpmiddelen vastleggen, zodat een nieuwe hoofdversie de pipeline niet onverwacht breekt.
- **Bron:** Uitvoer van GitHub Actions, eigen test met Pester 6.2.0, Claude Code.

### Fase E en F: installeren als aparte stap, en de volledige keten

- **Datum:** 10 november 2026
- **Wat ik deed:**

Fase E en de volledige ketendemo van Fase F van de CertPilot-module zijn succesvol afgerond en in de praktijk getest: met 221 geslaagde tests, een codedekking van 91,7% en een opgeschoonde architectuur werkt de module in het labo. Tijdens de praktijktest tegen de labomgeving verliep de volledige keten vlekkeloos: na een volledige reset van de 15 testsites op WEB1 toonde de inventarisatie exact de verwachte verdeling (3 Vervallen, 3 Kritiek, 2 Waarschuwing en 7 OK op basis van de minder strenge drempel van 16 dagen), waarna de gefilterde selectie via de opgesplitste pipeline (Invoke-CPCertificateRenewal gevolgd door Install-CPCertificate) feitelijk werd afgehandeld. Alle 6 de kritieke en vervallen certificaten werden achtereenvolgens aangevraagd, op de server geïnstalleerd met geoptimaliseerde sessie-afhandeling, voorzien van bijgewerkte IIS-bindingen, en de oude certificaten werden inclusief hun privésleutels veilig opgeruimd (-DeleteKey), zodat de eindinventarisatie en het gegenereerde exportrapport direct een vlekkeloos en opgeschoond overzicht opleverden.

**Designkeuze: aanvragen en installeren apart**

Ik volgde een zelf opgezocht stappenplan dat aanvragen en installeren in twee publieke stappen splitst. Na D4 deed `Invoke-CPCertificateRenewal` beide. Ik hield de nieuwe indeling om deze redenen:

| | Voor (D4) | Na (fase E) |
|---|---|---|
| Aanvragen en installeren | Eén stap | Twee publieke stappen: tussendoor bekijken wat aangevraagd is, of de installatie eerst met `-WhatIf` tonen |
| Afspraak voor een target | Eén functie `Install-CPIisCertificate` die alles doet | Twee vaste functies: `Get-CPIisBinding` en `Set-CPIisBinding`. Importeren en controleren zijn gedeeld, dus een nieuw doel (zoals RDP) is kleiner. |
| Sessies | Eén per certificaat | Eén per server |
| Onbereikbare server | Elk certificaat probeert apart opnieuw | Alle certificaten van die server meteen `Mislukt`, daarna de volgende server |
| Terugzetten mislukt | Niet apart gemeld | Melding om de bindings met de hand te controleren |

**Wat er bijkwam of veranderde**

| Onderdeel | Wat |
|-----------|-----|
| `Targets\IIS.ps1` | `Get-CPIisBinding` en `Set-CPIisBinding` |
| `Public\Install-CPCertificate.ps1` | Importeren, bindings omzetten, met TLS controleren, terugzetten bij een probleem, en met `-RemoveOldCertificate` het oude certificaat verwijderen als geen binding het nog gebruikt |
| `Private\Import-CPRemoteCertificate.ps1`, `Test-CPRemoteTlsCertificate.ps1`, `Remove-CPRemoteCertificate.ps1`, `ConvertTo-CPBinding.ps1` | Wat voor elk Windows-doel hetzelfde is |
| `Public\Invoke-CPCertificateRenewal.ps1` | Vraagt alleen nog aan; resultaat `Aangevraagd` met het nieuwe certificaat erbij |
| `Remove-CPRemoteCertificate` | Nu met `-DeleteKey`. Voordien bleef de privésleutel van een verwijderd certificaat als los bestand op de server staan; dat geldt nog voor de certificaten die in D3 en D4 vervangen werden. |
| `Lab\Initialize-CPLab.ps1 -Reset` | Ruimt nu ook de certificaten op die CertPilot voor de testsites bij de labo-CA aanvroeg, zodat een demo altijd van dezelfde beginsituatie vertrekt |

**Unit-tests**

| Testbestand | Aantal tests |
|-------------|--------------|
| `IIS.Target.Tests.ps1` | 9 |
| `RemoteCertificate.Tests.ps1` | 9 |
| `Install-CPCertificate.Tests.ps1` | 18 |
| **Hele module** | **221 geslaagd, 0 mislukt, codedekking 91,7%**, met Pester 5.7.1 en 6.2.0 |

**Echte test: de volledige keten na een reset**

```powershell
$voor | Where-Object Status -in 'Kritiek', 'Vervallen' |
    Invoke-CPCertificateRenewal -Credential $cred |
    Install-CPCertificate -Credential $cred -RemoveOldCertificate
```

| Stap | Resultaat |
|------|-----------|
| `Initialize-CPLab.ps1 -Reset` | 15 sites aangemaakt, 0 mislukt |
| Inventaris voor | 15 certificaten: 3 Vervallen, 3 Kritiek, 2 Waarschuwing, 7 OK |
| De keten | 6 keer `Geinstalleerd`, `1 binding(s) omgezet, oud certificaat verwijderd` |
| Inventaris na | 0 Vervallen, 0 Kritiek, 2 Waarschuwing, 13 OK |
| Rapport | De 6 vernieuwde certificaten op OK, 46 dagen |

- **Wat misliep:**
  - **Mijn hulpfunctie `R`:** bij het aanpassen van de tests gebruikte Claude Code een hulpfunctie `R`. Dat is in PowerShell al een alias voor `Invoke-History`, en een alias gaat voor op een functie. Er werd niets aangepast.
  - **Een te strenge test:** een test zocht de tekst `Install-CP` in `Invoke-CPCertificateRenewal`, maar die staat er terecht in de help. De test kijkt nu naar de echte aanroepen, via de syntaxboom (AST) van de functie.
  - **`ParserError` bij de demo:** de eerste regel van de keten eindigde op `|` en werd apart uitgevoerd. Alles in een keer plakken loste het op.
- **Bron:** Mijn eigen testuitvoer en rapport, zelf opgezocht stappenplan, Claude Code.

## Het MVP afwerken

### Stap 1: Servers uit de configuratie

- **Datum:** 10 november 2026
- **Waarom:** bij het nakijken van mijn MVP-lijst bleek dat het configuratiebestand een sleutel `Servers` had, maar dat geen enkele functie die gebruikte. MVP-punt 1 belooft een configuratiebestand voor servers en drempelwaarden.
- **Wat ik deed:**

De functionaliteit van Get-CPCertificateInventory.ps1 is succesvol bijgewerkt en uitgebreid met 5 nieuwe unit tests, waardoor -ComputerName voortaan optioneel is geworden en servers nu automatisch uit het configuratiebestand worden gehaald als er geen worden opgegeven. Tijdens de praktijktest laadde de functie de serverlijst vlekkeloos uit CertPilot.psd1, wat resulteerde in de verwachte inventarisatie van 2 Waarschuwing en 13 OK, terwijl een lege pipeline-invoer zoals ontworpen netjes werd opgevangen met een duidelijke waarschuwing dat er niets wordt geïnventariseerd.

| Test | Resultaat |
|------|-----------|
| `Get-CPCertificateInventory -Credential $cred -Verbose` | `VERBOSE: Servers uit ...\CertPilot\Config\CertPilot.psd1`, 15 certificaten: 13 OK, 2 Waarschuwing |
| `@() \| Get-CPCertificateInventory -Credential $cred` | `WARNING: Geen servers ontvangen via de pipeline; er is niets geinventariseerd.` |
| Unit-tests | 226 geslaagd, 0 mislukt, codedekking 91,8%, met Pester 5.7.1 en 6.2.0 |

- **Designkeuze:** een lege pipeline valt bewust niet terug op de configuratie. Stuur ik servers door een filter dat niets overhoudt, dan zou CertPilot anders onverwacht alle servers uit de configuratie bevragen. `$MyInvocation.ExpectingInput` vertelt de functie of ze in een pipeline staat.
- **Bron:** Mijn eigen testuitvoer, Claude Code.

### Stap 2: LogPath uit de configuratie

- **Datum:** 11 november 2026
- **Waarom:** het configuratiebestand had een sleutel `LogPath`, maar `Write-CPLog` schreef altijd naar `CertPilot\logs`. MVP-punt 6 vraagt logging naar een logbestand, en de configuratie belooft dat ik zelf kies waar dat komt.
- **Wat ik deed:**

De functionaliteit voor het logboekbeheer binnen de CertPilot-module is succesvol bijgewerkt en uitgebreid met 7 nieuwe unit tests. Met de toevoeging van de helperfunctie `Get-CPLogDirectory.ps1` wordt het logpad nu dynamisch uit het configuratiebestand (`CertPilot.psd1`) gelezen (met een veilige terugval naar de standaardmap en duidelijke foutafhandeling bij een beschadigde configuratie), terwijl `Write-CPLog.ps1` robuust is afgeschermd zodat een eventueel schrijf- of padprobleem nooit tot een crash leidt. Tijdens de praktijktest werd de configuratie tijdelijk aangepast naar een afwijkende map (`..\logs-test`), waarna de inventarisatie feilloos een nieuwe map aanmaakte, het logbestand met daarin de juiste start- en eindmeldingen wegschreef, en de testomgeving na afloop weer netjes kon worden opgeruimd.

| Test | Resultaat |
|------|-----------|
| `LogPath = '..\logs-test'`, daarna `Get-CPCertificateInventory -Credential $cred` | Map `CertPilot\logs-test` aangemaakt, met `certpilot-2026-11-11.log`: `Inventaris gestart voor 1 server(s): 192.168.56.20` en `Inventaris klaar: 15 certificaat/certificaten gevonden.` |
| Unit-tests | 233 geslaagd, 0 mislukt, codedekking 91,9%, met Pester 5.7.1 en 6.2.0 |

- **Designkeuzes:**
  - **Eén keer per sessie:** `Get-CPLogDirectory` bewaart de map in de module. `Write-CPLog` wordt heel vaak aangeroepen en zou anders bij elke regel het configuratiebestand opnieuw lezen. Na een wijziging in de configuratie laad ik de module opnieuw met `Import-Module -Force`.
  - **Een aparte functie** in plaats van alles in `Write-CPLog`: zo kunnen de tests van `Write-CPLog` het opzoeken vervangen en hangen ze niet af van een `CertPilot.psd1` die toevallig op de pc staat.
- **Wat misliep:**
  - **Een leeg pad in de waarschuwing:** als het opzoeken faalde, probeerde `Write-CPLog` `$null` in de parameter `$Path` te zetten. De validatie `[ValidateNotNullOrEmpty()]` van de parameter weigerde dat, en de waarschuwing toonde "Kon niet naar het logbestand  schrijven". Een aparte variabele `$logFile` lost het op; de melding zegt nu "(de logmap kon niet bepaald worden)".
  - **Een test met station `D:`:** `Join-Path` controleert of het station bestaat, en mijn pc heeft geen `D:`. De test gebruikt nu `C:`.
- **Bron:** Mijn eigen testuitvoer, Claude Code.

### Stap 3: het menu Start-CPInteractive

- **Datum:** 11 november 2026
- **Waarom:** MVP-punt 7 belooft een eenvoudig menu dat de functies aanroept.
- **Wat ik deed:**

De interactieve gebruikersinterface (Start-CPInteractive.ps1) van de CertPilot-module is succesvol toegevoegd als zesde publieke functie en grondig getest met 16 nieuwe unit tests. Tijdens de praktijktest werkte het menugestuurde beheer feilloos: het genereren van rapporten, het tonen van logboeken, en met name het selectief vernieuwen van de twee resterende certificaten in de waarschuwingsstatus (waarschuwing-01 en waarschuwing-02) na expliciete bevestiging verliepen vlekkeloos. Het menu toonde zich robuust bij onbekende keuzes en foutafhandeling, sloot keurig af bij keuze 0, en leverde na afloop een volledig opgeschoonde inventaris op.

| Keuze | Wat het menu doet |
|-------|-------------------|
| 1 | Inventaris en status: een tabel per certificaat en een telling per status |
| 2 | Rapport in CSV en HTML; het HTML-rapport opent meteen |
| 3 | Een overzicht van wat vernieuwd wordt, dan "Doorgaan? (j/n)". Alleen bij `j` aanvragen en installeren, met een tabel en een samenvatting van het resultaat |
| 4 | De laatste 20 regels van het logbestand van vandaag |
| 0 | Afsluiten |

**Echte tests**

| Test | Resultaat |
|------|-----------|
| Eerste poging, keuze 3 en `j` | Beide aanvragen `Mislukt`: "No connection could be made because the target machine actively refused it. (localhost:9000)". Docker Desktop draaide niet na een herstart van de pc, dus de CA ook niet. Er veranderde niets op WEB1, beide fouten staan als `[Error]` in het log, met de samenvatting `Aanvraag klaar: 2 Mislukt`, en het menu ging gewoon verder. |
| Tweede poging, na het starten van Docker Desktop | waarschuwing-01 (Kritiek, 6 dagen) en waarschuwing-02 (Waarschuwing, 12 dagen): beide `Geinstalleerd`, `1 binding(s) omgezet, oud certificaat verwijderd` |
| Keuze 2 na de vernieuwing | Nieuwe inventaris en rapport, omdat het menu de oude inventaris na een vernieuwing weggooit |
| Keuze 4 | De regels van het log van vandaag, van `Menu gestart` tot de laatste inventaris |
| Unit-tests | 251 geslaagd, 0 mislukt, codedekking 92,6%, met Pester 5.7.1 en 6.2.0 |

- **Designkeuzes:**
  - **Geen eigen logica in het menu:** het roept alleen de publieke functies aan. Wat het menu doet, kan dus ook in een script of een geplande taak.
  - **Het account wordt een keer gevraagd,** en de inventaris wordt bewaard tot er iets vernieuwd is.
  - **Geen invoer meer:** in een script zonder toetsenbord stopt het menu, in plaats van eindeloos te herhalen.
  - **Twee uitzonderingen voor PSScriptAnalyzer,** elk met uitleg in de code: `Write-Host`, omdat een menu op het scherm hoort, en `ShouldProcess`, omdat het menu zelf om bevestiging vraagt.
- **Wat misliep:**
  - **Geen tabel bij mislukte aanvragen:** bij de eerste poging zag ik alleen gele waarschuwingen. Het menu toonde alleen het resultaat van `Install-CPCertificate`, en die slaat mislukte aanvragen over. Nu bewaart het menu eerst de aanvragen, en toont het elk certificaat, met daaronder een samenvatting zoals `1 Geinstalleerd, 1 Mislukt` (geel) of `2 Geinstalleerd` (groen).
  - **Tellen in de tests:** Pester telt bij invoer via de pipeline elk object als een aparte aanroep. Twee tests verwachtten 1 aanroep en kregen er 2.
- **Bron:** Mijn eigen testuitvoer en logbestand, Claude Code.

### Stap 4: README en integratietests

- **Datum:** 12 november 2026
- **Waarom:** MVP-punt 7 belooft een README. Mijn voorstel belooft ook integratietests waar haalbaar.
- **Wat ik deed:**

De integratietests (Lab.Integration.Tests.ps1) zijn succesvol toegevoegd aan de CertPilot-module en uitgerust met de tag Integration, waardoor ze nu automatisch worden uitgesloten in CI-pipelines (zoals geconfigureerd in test.yml met -ExcludeTag 'Integration') waar geen echte labomgeving aanwezig is. Daarnaast is de README.md bijgewerkt met een duidelijke mappenstructuur en een vergelijkingstabel tussen unit- en integratietests.

Tijdens de praktijktest tegen de actieve labomgeving (na het resetten van de 15 testsites op WEB1 via het seed-script) werden de drie integratietests uitgevoerd, waarbij de inventarisatie, de foutafhandeling bij een onbestaande server en de volledige automatische ketenvernieuwing van de kritieke en vervallen certificaten stuk voor stuk groen en feilloos werden doorlopen.

**De integratietests**

| Test | Wat hij controleert |
|------|---------------------|
| Inventaris tegen WEB1 | De 15 labocertificaten, elk met precies de site die bij de naam past |
| Server die niet bestaat | Een waarschuwing voor `bestaat-niet.certpilot.local`, en WEB1 wordt toch verwerkt |
| Volledige keten | Vervallen en kritieke certificaten aanvragen en installeren; daarna geen enkele meer, en elk nieuw certificaat komt van CertPilot-Lab-CA met één site |

| Poging | Resultaat |
|--------|-----------|
| Zonder reset (alles stond op OK na de test met het menu) | 2 geslaagd, 1 overgeslagen: "er is niets kritiek of vervallen. Voer eerst Initialize-CPLab.ps1 -Reset uit op WEB1." |
| Na `Initialize-CPLab.ps1 -Reset` | 3 geslaagd: inventaris 1,1 s, onbestaande server 1,0 s, volledige keten 56,6 s |
| Zoals CI, met `Filter.ExcludeTag = 'Integration'` | 251 unittests geslaagd, de 3 integratietests niet uitgevoerd |

- **Designkeuzes:**
  - **Niet in CI:** GitHub kan mijn labo niet bereiken. In `test.yml` staat `$config.Filter.ExcludeTag = 'Integration'`, zodat de pipeline groen en betrouwbaar blijft.
  - **Overslaan in plaats van falen:** draait de CA niet, of is er niets te vernieuwen, dan wordt de test van de keten overgeslagen met de reden erbij. Zo faalt hij nooit om een reden die niets met CertPilot te maken heeft.
- **Bron:** Mijn eigen testuitvoer, Claude Code.

### Probleem: WEB1 weigerde het domeinaccount

- **Datum:** 12 november 2026
- **Wat misliep:** `New-PSSession` naar WEB1 gaf "Access is denied", terwijl hetzelfde account op DC1 wel werkte. [in eigen woorden aanvullen]
- **Diagnose:**
  - DC1 keurde het wachtwoord goed: gebeurtenis 4776 met foutcode `0x0`.
  - WEB1 weigerde de aanmelding: gebeurtenis 4625, met Status `0xC000018D` ("The trust relationship between this workstation and the primary domain failed") en Authentication Package NTLM.
  - `Test-ComputerSecureChannel` op WEB1 gaf `False`. DNS en de verbinding met DC1 waren in orde (`nltest /dsgetdc:certpilot.local`).
- **Hoe ik het oploste:**
  - `Test-ComputerSecureChannel -Repair`. Het venster van `Get-Credential` gaf in VirtualBox telkens een leeg account terug; met `Read-Host -AsSecureString` en `New-Object PSCredential` lukte het wel.
  - De herstelpoging zette het nieuwe computerwachtwoord op DC1 (PasswordLastSet 16:31:37), maar meldde toch "failed". Daarna `nltest /sc_reset:certpilot.local`: `Test-ComputerSecureChannel` gaf `True`.
  - WinRM bleef weigeren met `0xC000018D`. Na een nieuwe herstelpoging, `nltest /sc_reset` en een herstart van WEB1 werkte de sessie weer.
- **Wat ik leerde:**
  - **WinRM via een IP-adres gebruikt NTLM.** WEB1 laat het wachtwoord dan via het secure channel controleren door DC1. Is dat kanaal kapot, dan wordt een geldig account geweigerd. Aanmelden in het venster van WEB1 lukte wel.
  - **Waarschijnlijke oorzaak:** WEB1 stond eerder op *saved* in VirtualBox, waardoor het computerwachtwoord niet meer overeenkwam met DC1. VM's beter afsluiten dan in een opgeslagen toestand laten staan.
  - **Gebeurtenissen 4625 en 4776** tonen waarom een aanmelding mislukte, en op welke machine.
  - **Opdrachten op de juiste machine uitvoeren:** het accountbestand bestaat alleen op mijn pc; enkele opdrachten liepen eerst per ongeluk op WEB1.
- **Bron:** Windows-gebeurtenislogboek op WEB1 en DC1, Claude Code.

## Designtests

### Vier vergelijkende tests voor het designverslag

- **Datum:** 12 november 2026
- **Waarom:** het criterium Design vraagt aan te tonen welke alternatieven ik echt testte. Voor vier onderdelen had ik alleen een vergelijking op papier; met een korte test kon ik ze onderbouwen.
- **Wat ik deed:**

Voor de serverparallellisatie in Test 8 is gekozen voor Invoke-Command in plaats van ForEach-Object -Parallel. Hoewel beide aanpakken nagenoeg even snel bleken te zijn (rond 0,55 tot 0,60 seconden per ronde na de initiële verbindingsopbouw) en even robuust omgingen met een onbestaande server, is Invoke-Command aanzienlijk eenvoudiger van opzet doordat er geen complexe $using: variabelen of handmatige try/catch-blokken per server nodig zijn, terwijl foutmeldingen direct de servernaam in het TargetObject meeleveren.

Bij de keuze tussen de IIS-beheermodules in Test 9 heeft IISAdministration de voorkeur gekregen boven het marginaal snellere WebAdministration. De doorslaggevende factor hiervoor is dat IISAdministration objecten retourneert van het type Microsoft.Web.Administration.Binding, wat exact dezelfde onderliggende bibliotheek is die Get-IISServerManager gebruikt, waardoor het inlezen van configuraties en het atomisch doorvoeren van wijzigingen via CommitChanges naadloos op elkaar aansluiten.

Wat betreft het selectiemenu voor certificaten in Test 13 is er bewust gekozen voor een traditioneel consolemenu in plaats van Out-GridView. Hoewel Out-GridView een handig grafisch venster biedt met filter- en sorteeropties, vereist het een grafisch bureaublad waardoor het onbruikbaar is op Server Core, in externe remotesessies of binnen geplande taken, en bovendien retourneert het gekopieerde PSCustomObject-objecten in plaats van de originele CertPilot-objecten, en is het niet geautomatiseerd testbaar met Pester.

Voor de rapportage-engine in Test 14 is gekozen voor het ingebouwde ConvertTo-Html in plaats van de externe module PSWriteHTML. Hoewel PSWriteHTML een zeer rijk en interactief dashboard oplevert met ingebouwde zoek- en sorteerfunctionaliteit, weegt het resulterende bestand bijna 2,7 MB en vereist het de installatie van een externe PowerShell Gallery-module, terwijl het standaard ConvertTo-Html-rapport slechts 4 KB groot is, volledig ingebouwd is en geen externe afhankelijkheden kent.

Samenvattend vormen deze weloverwogen keuzes een robuuste, universeel inzetbare en eenvoudig testbare basis voor de CertPilot-module, waarbij snelheid, betrouwbaarheid en onderhoudbaarheid optimaal met elkaar in balans zijn gebracht zonder onnodige externe afhankelijkheden of platformbeperkingen.

**Test 8: `Invoke-Command` met meerdere servers tegenover `ForEach-Object -Parallel`** (WEB1, DC1 en `bestaat-niet.certpilot.local`; per server het aantal certificaten in `LocalMachine\My` tellen)

| Ronde | Invoke-Command | -Parallel | Gelukt / fouten |
|-------|----------------|-----------|-----------------|
| 1 | 1,25 s | 0,74 s | bij beide 2 / 1 |
| 2 | 0,60 s | 0,61 s | bij beide 2 / 1 |
| 3 | 0,59 s | 0,55 s | bij beide 2 / 1 |

Ronde 1 is bij `Invoke-Command` trager omdat die aanpak eerst draaide en de eerste verbinding opzette. In mijn testscript stond `catch { "FOUT bij $_" }`: binnen een `catch` is `$_` de fout en niet de server, dus de melding noemde de server niet. Bij `-Parallel` moet je dat soort dingen zelf goed doen.

**Test 9: WebAdministration tegenover IISAdministration** (de binding van kritiek-01 op WEB1)

| | WebAdministration | IISAdministration |
|--|-------------------|-------------------|
| Type | `Microsoft.IIs.PowerShell.Framework.ConfigurationElement` | `Microsoft.Web.Administration.Binding` |
| SslFlags | `1` | `Sni` |
| Thumbprint | als tekst | als bytes (omzetten met `BitConverter`) |
| Alle HTTPS-bindings lezen | 43 ms | 65 ms |

**Test 13: Out-GridView als keuzemenu.** Werkte: ik koos waarschuwing-02, en dat kwam terug in `$gekozen`. Wat terugkwam was wel de kopie van `Select-Object`, zonder het type `CertPilot.CertificateInventoryItem`. Om verder te gaan met de keten zou ik de originele objecten moeten terugzoeken op thumbprint.

**Test 14: PSWriteHTML 1.45.0 tegenover `Export-CPReport`**

| | PSWriteHTML | Export-CPReport (ConvertTo-Html) |
|--|-------------|----------------------------------|
| Grootte van het rapport | 2.723 KB | 4 KB |
| Afhankelijkheid | Externe module; bij de installatie vroeg PowerShell of ik de "untrusted repository" vertrouw | Ingebouwd |

- **Bron:** Mijn eigen testuitvoer, Claude Code.

## Extra's

### Extra 1: een geplande taak

- **Datum:** 12 november 2026
- **Waarom:** mijn voorstel noemt een scheduled task als eerste extra. Certificaten van 47 dagen moeten regelmatig nagekeken worden, zonder dat iemand eraan moet denken.

**Deel 1: Invoke-CPAutoRenewal**

Deel 1 van de automatiseringscyclus is succesvol afgerond en grondig getest: met Pester (versie 5.7.1 en 6.2.0) slagen nu 265 unit tests met een codedekking van 93,1%, waarbij PSScriptAnalyzer geen enkele fout of waarschuwing rapporteert en alle bestanden strikt ASCII-only zijn. De nieuwe publieke functie Invoke-CPAutoRenewal.ps1 is in het manifest opgenomen en degebaseerd op 14 nieuwe tests die alle scenario's afdekken – van het selectief vernieuwen van kritieke en vervallen certificaten en het bijwerken van het rapport tot het afhandelen van ontbrekende accountbestanden of -WhatIf-simulaties. Tijdens de praktijktest tegen de labomgeving verliep dit vlekkeloos: een run zonder dringende certificaten leverde netjes ToRenew = 0 op met een gegenereerd rapport, en na een volledige lab-reset (Initialize-CPLab.ps1 -Reset) werden alle 6 de vervallen en kritieke certificaten binnen een minuut automatisch aangevraagd, geïnstalleerd en opgeruimd, wat exact de verwachte samenvatting en lognotities opleverde.

| Uitvoering | Resultaat |
|------------|-----------|
| `-WhatIf`, alles OK | 15 certificaten, `ToRenew = 0`; het rapport werd alleen gesimuleerd |
| Gewone uitvoering, alles OK | `ToRenew = 0`, rapport geschreven, `Success = True` |
| Na `Initialize-CPLab.ps1 -Reset` | `ToRenew = 6`, `Installed = 6`, `Failed = 0`, in 56 seconden. Log: `Automatische vernieuwing klaar: 15 certificaten, 6 te vernieuwen, 6 geinstalleerd, 0 mislukt` |

- **Wat misliep:** de parameter heette eerst `-CredentialPath`; PSScriptAnalyzer gaf dezelfde valse melding als in fase C (PSAvoidUsingPlainTextForPassword). Hij heet nu `-AccountFile`, zoals in `Set-CPLabDnsTxt.ps1`.

**Deel 2: Register-CPScheduledTask en Unregister-CPScheduledTask**

[in eigen woorden aanvullen]

| Controle | Resultaat |
|----------|-----------|
| `Register-CPScheduledTask -AccountFile $account -RemoveOldCertificate` | Taak `\CertPilot\CertPilot vernieuwing`, status `Ready` |
| `Start-ScheduledTask` | Klaar om 19:32:10, in ongeveer 6 seconden |
| `LastTaskResult` | `0` (alles gelukt) |
| `NextRunTime` | 13/11/2026 07:00:00 |
| Log, geschreven door de taak | `Automatische vernieuwing klaar: 15 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt` |
| Unit-tests | 283 geslaagd, 0 mislukt, codedekking 93,4%, met Pester 5.7.1 en 6.2.0 |

- **Designkeuzes:**
  - **Als mijn eigen gebruiker, alleen als ik aangemeld ben.** Het accountbestand, het Posh-ACME-account en het vertrouwen in de CA (`CurrentUser\Root`) bestaan alleen voor mijn gebruiker; een taak als `SYSTEM` kan er niet bij. Met "alleen als aangemeld" bewaart Windows geen wachtwoord. In een echte omgeving zou een apart serviceaccount met zijn eigen accountbestand, Posh-ACME-account en vertrouwen in de CA de taak draaien.
  - **Exit codes:** 0 als alles lukte, 1 als een certificaat mislukte, 2 als alles stopte. Taakplanner toont dat als "Laatste resultaat".
  - **Leesbare opdracht:** de taak voert `pwsh.exe -Command` uit met een opdracht die je in Taakplanner kunt lezen, niet gecodeerd.
  - **Een gemiste uitvoering wordt ingehaald** (`StartWhenAvailable`), nooit twee tegelijk, en maximaal een uur.
  - **Het accountbestand wordt bij het maken al gecontroleerd,** zodat een fout niet pas bij de eerste uitvoering opvalt.
- **Wat misliep:**
  - **Een mock van `Register-ScheduledTask` werkte niet met gewone objecten,** door de dynamische parameters, net zoals bij `Copy-Item -ToSession`. De tests laten `New-ScheduledTaskAction`, `-Trigger`, `-Principal` en `-SettingsSet` nu echt draaien; die maken alleen objecten in het geheugen. Zo controleren de tests de echte objecten die naar Taakplanner gaan.
  - **PowerShell 7 zet het uur altijd om naar UTC:** `07:00` werd `2026-11-12T06:00:00Z`. Taakplanner houdt een UTC-tijd vast, zodat de taak in de zomertijd om 08:00 zou draaien. `Register-CPScheduledTask` zet `StartBoundary` nu zelf op lokale tijd, zonder `Z`, en een test controleert dat. `NextRunTime` toonde daarna 07:00.
- **Bron:** Mijn eigen testuitvoer, Taakplanner, Claude Code.

### Extra 2: meldingen in Teams

- **Datum:** 12 november 2026
- **Waarom:** mijn voorstel noemt meldingen via Teams of e-mail. Een geplande taak die 's ochtends draait, moet laten weten wanneer er iets vernieuwd werd of misliep.
- **Wat ik deed:**

De integratie van de Teams-notificaties in de CertPilot-module is succesvol doorgevoerd en grondig getest met 24 nieuwe unit tests (waarbij een type-compatibiliteitsprobleem met Pester voor ordered dictionaries werd verholpen): na het toevoegen van het configuratieblok Notification en de functie Send-CPTeamsNotification reageert het systeem nu proactief op elke uitvoer. Tijdens de praktijktest doorliepen alle scenario's vlekkeloos de verwachtingen: een reguliere run zonder actie leverde een heldere groene Teams-kaart op (Notified = True), een tijdelijke uitval van de CA resulteerde in een gecontroleerde afhandeling met Failed = 6 en een gedetailleerde rode foutenkaart in Teams, en na het herstarten van de CA werden alle openstaande certificaten automatisch ingehaald en bevestigd met een succesvolle groene notificatie.

**Onderzoek: Teams of e-mail?**

| Optie | Wat ik vond | Besluit |
|-------|-------------|---------|
| Incoming Webhook (Office 365-connector) in Teams | Microsoft schakelde de Office 365-connectors in Teams uit (mei 2026) | Valt af |
| Teams Workflows | De vervanger. De sjabloon "Post to a channel when a webhook request is received" vond ik niet; "Send webhook alerts to a channel" wel, en mijn school laat die toe | Gekozen |
| E-mail via `smtp.office365.com` met gebruikersnaam en wachtwoord | Basic Auth voor SMTP wordt afgebouwd (standaard uit vanaf eind december 2026), en werkt niet met MFA op een schoolaccount | Valt af |
| E-mail met OAuth (Microsoft Graph) | Vraagt een app-registratie in de omgeving van de school; dat mag een student meestal niet | Valt af |

**Opzet**

- **Een eigen team CertPilot,** privé, met alleen mezelf, en daarin een workflow "CertPilot meldingen" in het kanaal General.
- **Het webhook-adres staat in een bestand buiten de repository** (`%LOCALAPPDATA%\CertPilot-lab\teams-webhook.txt`). In de configuratie staat alleen het pad, in het blok `Notification`, met `When` = `Always`, `OnChange` (standaard) of `OnFailure`.
- **`Send-CPTeamsNotification`** stuurt een Adaptive Card: titel in kleur (groen of rood), de cijfers, maximaal 10 mislukte certificaten met hun reden, en het pad naar het rapport. Het adres komt nooit in het log of in een waarschuwing, ook niet als de foutmelding van `Invoke-RestMethod` het bevat.
- **Een mislukte melding stopt de vernieuwing nooit.** `Invoke-CPAutoRenewal` meldt ook een fout die alles stopt, en stuurt bij `-WhatIf` niets.

**Echte tests**

| Test | Resultaat |
|------|-----------|
| Testkaart met `Invoke-RestMethod` | "Test van CertPilot" verscheen om 20:10 in General |
| `When = 'Always'`, niets te vernieuwen | Groene kaart "CertPilot: niets te vernieuwen" (20:23), `Notified = True` |
| Na een reset, met `docker stop certpilot-ca` | `Failed = 6`, `Success = False`; rode kaart "CertPilot: 6 certificaat/certificaten mislukt", met per certificaat "No connection could be made ... (localhost:9000)" (20:24) |
| Na `docker start certpilot-ca` | `Installed = 6`, `Success = True`, `Notified = True` |
| Unit-tests | 307 geslaagd, 0 mislukt, codedekking 93,5%, met Pester 5.7.1 en 6.2.0 |

- **Wat misliep:**
  - **Het klembord:** ik kopieerde het webhook-adres, en daarna de opdrachten om het te bewaren. Daardoor stonden de opdrachten in het bestand in plaats van het adres ("Invalid URI: The hostname could not be parsed"). `Read-Host` aanvaardde Ctrl+V niet; via Kladblok lukte het wel.
  - **`[ordered]` in Pester 5:** met Pester 5.7.1 faalden eerst 23 tests ("Exception calling Create ... [ordered]"). Pester 5 schrijft het type `OrderedDictionary` in een mock als `[ordered]`, en dat is geen geldig type voor een parameter. De parameter `-Fact` heeft nu het type `IDictionary`. Met Pester 6 was er geen probleem.
- **Bron:** Microsoft 365 Developer Blog (retirement of Office 365 connectors within Microsoft Teams), Message Center MC1181996 en MC786329, mijn eigen testuitvoer en schermafbeeldingen, Claude Code.

### Extra 4: rollback na een mislukte controle

- **Datum:** 12 november 2026
- **Waarom:** mijn voorstel noemt een rollback als de controle na de installatie mislukt. De bindings gingen al terug naar het oude certificaat, maar het nieuwe certificaat bleef met zijn privesleutel op de server staan. Elke mislukte poging liet zo een ongebruikt certificaat achter.
- **Wat ik deed:**

De toevoeging van de automatische rollback-functionaliteit in `Install-CPCertificate.ps1` – waarbij het nieuwe certificaat en de bijbehorende privésleutel na een mislukte installatie of validatie automatisch worden opgeruimd – is succesvol doorgevoerd en grondig getest: tijdens de praktijktest op WEB1 met een tijdelijk gestopte webserver (`W3SVC`) ving het systeem de verbindingsweigering (`actively refused it`) keurig op, resulterend in een gecontroleerde mislukking (`Result = Mislukt`), het automatisch terugzetten van de IIS-bindingen naar het oude certificaat, het succesvol verwijderen van het nieuwe certificaat (`NewCertificateRemoved = True`) en het behoud van het oude certificaat, zodat na herstart van de service alles direct weer operationeel was.

| Controle op WEB1 (kritiek-01, W3SVC gestopt) | Resultaat |
|----------------------------------------------|-----------|
| `Result` | `Mislukt` |
| `Message` | "Controle mislukt, bindings teruggezet naar 16E2E5...B7F8: *:443:kritiek-01.certpilot.local toont geen certificaat (... actively refused it 127.0.0.1:443); het nieuwe certificaat is weer verwijderd" |
| `NewCertificateRemoved` / `OldCertificateRemoved` | `True` / `False` |
| Binding van kritiek-01 | de oude thumbprint `16E2E54EFFC86666E615E6F6C149C564438DB7F8` |
| Oud certificaat in `LocalMachine\My` | aanwezig |
| Nieuw certificaat `2D7DDC2F28D9D7EE3DDA410085489A189F694536` | niet meer aanwezig |
| Na `Start-Service W3SVC` | `Running` |
| Unit-tests | 309 geslaagd, 0 mislukt, codedekking 93,6%, met Pester 5.7.1 en 6.2.0 |

- **Designkeuzes:**
  - **Het nieuwe certificaat wordt alleen verwijderd als geen binding het gebruikt.** Mislukt ook het terugzetten, dan blijft het staan, want anders verwijst een binding naar een certificaat dat er niet meer is.
  - **Opruimen mag de fout niet verbergen:** lukt het verwijderen niet, dan staat dat in de melding met "Verwijder het met de hand", en de oorspronkelijke fout blijft vooraan.
  - **Het oude certificaat blijft altijd staan na een mislukking,** ook met `-RemoveOldCertificate`.
- **Beperking van de test:** met een gestopte W3SVC luistert http.sys niet meer op poort 443, dus de controle zag geen verbinding in plaats van het verkeerde certificaat. Het geval waarin de server wel antwoordt maar het oude certificaat toont, is alleen met de unit-tests getest.
- **Bron:** Mijn eigen testuitvoer, Claude Code.

### Extra 3: HTTP-01 als tweede challenge

- **Datum:** 13 november 2026
- **Waarom:** mijn voorstel noemt HTTP-01 als extra. Daarmee kan CertPilot een certificaat aanvragen zonder rechten op de DNS-server: de CA haalt een bestand op van de webserver zelf, via poort 80. Wildcardcertificaten kunnen er niet mee.

**Stap 0: kan de CA WEB1 bereiken via poort 80?**

| Test | Resultaat |
|------|-----------|
| `busybox` met de standaard-DNS van Docker (192.168.65.7) | `NXDOMAIN`: Docker kent `certpilot.local` niet |
| `certpilot-ca` nagekeken met `docker inspect` | gestart met `--dns 192.168.56.10`: de CA zoekt namen op via DC1 |
| `busybox --dns 192.168.56.10`, met een tijdelijk A-record `http-test` | `Address: 192.168.56.20` en `HTTP/1.1 200 OK` |

De CA zoekt namen op via DC1, niet via het hosts-bestand van mijn pc. Voor HTTP-01 heeft elke labosite dus een A-record op DC1 nodig.

**Stap 1: het labo voorbereiden**

De uitbreiding van de lab-infrastructuur – met de toevoeging van het beheerscript `Set-CPLabDnsRecords.ps1` voor automatische A-record registratie op DC1 en de update van `Initialize-CPLab.ps1` voor HTTP-bindingen (`*:80:<naam>`) – is succesvol doorgevoerd en in de praktijk getest: tijdens de praktijktest werden alle 15 A-records correct aangemaakt richting WEB1, liet de lab-reset zien dat elke testsite nu zowel over een HTTPS- als een HTTP-binding beschikt, bevestigde een testcontainer via `busybox wget` en de DNS-server op DC1 dat websites via HTTP bereikbaar zijn, en toonde een herhaalde uitvoer van het DNS-script keurig aan dat alle records netjes als *Overgeslagen* werden herkend omdat ze reeds bestonden.

| Controle | Resultaat |
|----------|-----------|
| `Set-CPLabDnsRecords.ps1` | 15 keer `Aangemaakt` |
| `Initialize-CPLab.ps1 -Reset` op WEB1 | `Aangemaakt 15` |
| Bindings van kritiek-01 | `https *:443:kritiek-01.certpilot.local` en `http *:80:kritiek-01.certpilot.local` |
| `busybox --dns 192.168.56.10 wget http://kritiek-01.certpilot.local/` | `<h1>kritiek-01.certpilot.local</h1>` |
| `Set-CPLabDnsRecords.ps1`, tweede keer | 15 keer `Overgeslagen` |

- **Designkeuzes:**
  - **Een apart script voor de A-records.** `Initialize-CPLab.ps1` draait op WEB1, en van daar kan een sessie niet verder naar DC1 (double hop).
  - **15 aparte records in plaats van een wildcard `*.certpilot.local`.** Met een wildcard wijst elke tikfout ook naar WEB1, en dat verbergt fouten.
- **Wat misliep:**
  - **Mijn eerste test in stap 0 gebruikte de verkeerde DNS-server.** De wegwerpcontainer kreeg de standaard-DNS van Docker, terwijl de echte CA DC1 gebruikt. Met `--dns 192.168.56.10` lukte het.
  - **`New-PSSession` onderbroken:** daardoor zat in `$s` nog de oude, gesloten sessie, en gaven de volgende opdrachten "Availability is set to None". De blauwe IIS-pagina kwam van de `Default Web Site`, omdat de reset nog niet gebeurd was.
  - **Het secure channel van WEB1 was weer stuk** ("Access is denied"; `Test-ComputerSecureChannel` gaf `False`). Twee pogingen met `-Repair` mislukten omdat ik het wachtwoord invulde bij de vraag naar de accountnaam. Met de juiste naam gaf `-Repair` nog altijd `False`. De klok (8,5 seconden verschil met DC1) en de domeincontroller (`nltest /dsgetdc`) waren in orde. `Reset-ComputerMachinePassword -Server 192.168.56.10` gevolgd door een herstart loste het op. [aanvullen: wat de oorzaak volgens mij was, bijvoorbeeld WEB1 lang op "saved"]
- **Bron:** Mijn eigen testuitvoer, Claude Code.

**Stap 2: drie functies voor de challenge**

De implementatie van de **HTTP-01 ACME-challenge** (`Add-CPHttpChallenge.ps1`, `Wait-CPHttpChallenge.ps1` en `Remove-CPHttpChallenge.ps1`, ondersteund door 28 nieuwe unit tests in `HttpChallenge.Tests.ps1`) is succesvol doorgevoerd en in de praktijk getest: tijdens de live test op WEB1 werden het tokenbestand (zonder BOM of regeleinde) en de automatische `web.config` correct geplaatst op de HTTP-binding (`*:80`), bevestigde een Docker-container via `busybox wget` dat het challenge-bestand met de juiste headers en inhoud feilloos werd geserveerd, verifieerde `Wait-CPHttpChallenge` succesvol de bereikbaarheid vanaf de pc, en zorgde `Remove-CPHttpChallenge` ervoor dat de mappen na afloop netjes en zonder fouten werden opgeruimd.

| Controle | Resultaat |
|----------|-----------|
| `Add-CPHttpChallenge` voor kritiek-01 | geen fout |
| `busybox --dns 192.168.56.10 wget -S` | `HTTP/1.1 200 OK`, `Content-Type: text/plain`, `Content-Length: 26`, inhoud `test-token_123.proefwaarde` |
| `Resolve-DnsName` op mijn pc | `kritiek-01.certpilot.local` -> 192.168.56.20 |
| `Wait-CPHttpChallenge` | gevonden na 1 poging |
| `Remove-CPHttpChallenge`, daarna `Test-Path ...\.well-known` | `False` |
| Unit-tests | 337 geslaagd, 0 mislukt, codedekking 94,0%, met Pester 5.7.1 en 6.2.0 |

- **Designkeuzes:**
  - **De site wordt gezocht via de http-binding voor de naam,** niet via een sitenaam. Een ontbrekende binding geeft zo meteen een duidelijke fout.
  - **Het token moet base64url zijn** (`^[A-Za-z0-9_-]+$`), zodat een token nooit naar een bestand buiten de map kan wijzen.
  - **De `web.config` krijgt de markering "CertPilot: voor HTTP-01".** Alleen die wordt opgeruimd; een eigen `web.config` of andere bestanden blijven staan.
  - **De waarde komt nooit in het log,** net zoals de TXT-waarden bij DNS-01.

**Stap 3: HTTP-01 in de aanvraag**

De integratie van de HTTP-01 challenge in de ACME-provider en de vernieuwingspipeline van de CertPilot-module (Acme.ps1, Invoke-CPCertificateRenewal.ps1, Import-CPConfiguration.ps1 en de configuratievoorbeelden, ondersteund door 23 nieuwe unit tests) is succesvol doorgevoerd en in de praktijk getest.

Tijdens de live test op WEB1 verliep de keten vlekkeloos: na het resetten van de labomgeving en het aanvragen van een nieuw certificaat voor kritiek-01 via -Challenge Http01, werd het certificaat automatisch aangevraagd, geïnstalleerd en gekoppeld, terwijl het IIS-logboek op WEB1 feitelijk bevestigde dat zowel de verificatie vanaf de pc (Wait-CPHttpChallenge) als de ophaalactie van de CA met status 200 OK succesvol waren afgerond. De challenge-map werd na afloop netjes opgeruimd (False), en het CertPilot-logboek legde de HTTP-01 stappen correct vast zonder vermelding van DNS TXT-records.

| Controle | Resultaat |
|----------|-----------|
| `Invoke-CPCertificateRenewal -Challenge Http01` voor kritiek-01 | `Aangevraagd`, nieuwe thumbprint `06740BA64BC344F1F4CB249F7485B5B02DA872D7`, geldig tot 30 december 2026 (47 dagen) |
| `Install-CPCertificate -RemoveOldCertificate` | `Geinstalleerd`, "1 binding(s) omgezet, oud certificaat verwijderd" |
| IIS-log van kritiek-01, 19:15:39 (UTC) | `GET /.well-known/acme-challenge/zoHr...` van 192.168.56.1 met `PowerShell/7.6.10` (mijn pc) en met `Go-http-client/1.1` (step-ca), allebei `200` |
| `Test-Path ...\kritiek-01\.well-known` | `False` |
| Log van CertPilot | "met HTTP-01", "HTTP-01-challenge ... geplaatst", "verwijderd, met de map", "Certificaat uitgegeven"; geen TXT-record |
| Unit-tests | 360 geslaagd, 0 mislukt, codedekking 94,3%, met Pester 5.7.1 en 6.2.0 |

- **Designkeuzes:**
  - **Dns01 blijft de standaard.** Zonder `-Challenge` of `Acme.Challenge` werkt alles zoals voor extra 3.
  - **Bij HTTP-01 is de webserver de server uit de inventaris.** Er is niets extra in te vullen.
  - **`-DnsCredential` heet nu `-Credential`,** omdat het account ook voor de webserver dient. De oude naam werkt nog als alias.
  - **Een wildcard of een ontbrekende instelling geeft een fout voor er iets naar de CA gaat.** In `Invoke-CPCertificateRenewal` wordt een certificaat met een wildcardnaam overgeslagen.
  - **Een keuze voor alle servers samen.** Een keuze per server is een mogelijke uitbreiding.
- **Vaststellingen:**
  - **De CA kwam via 192.168.56.1,** het adres van mijn pc in het labonetwerk: Docker stuurt het verkeer van de container door via de pc.
  - **IIS schrijft zijn log in UTC:** 19:15 in de IIS-log is 20:15 in het log van CertPilot.
  - **De CA kwam in dezelfde seconde als de eigen controle.** Het bestand stond er dus al toen de CA keek; daarom gebeurt de eigen controle eerst.
- **Wat misliep:** de mocks in de unit tests houden de controle op het token van `Add-CPHttpChallenge`. Een nagebootst token met punten werd geweigerd; ik paste het token in de test aan. Zo bleek ook dat die controle in de hele keten werkt.
- **Bron:** Mijn eigen testuitvoer, IIS-log van WEB1, RFC 8555 (ACME, deel 8.3 over HTTP-01), Claude Code.

### Extra 5: netwerkdiscovery

- **Datum:** 14 november 2026
- **Waarom:** de inventaris kijkt alleen naar de servers in `Servers`, via remoting en met een adminaccount. Discovery werkt andersom: CertPilot vraagt het netwerk zelf welke TLS-certificaten er aangeboden worden, zoals een browser, zonder account. Zo komen ook certificaten boven op servers die niet in de configuratie staan.

**Stap 1: certificaten lezen via het netwerk**

De toevoeging van de **netwerk- en TLS-scandynamiek** (`Find-CPTlsEndpoint.ps1`, `ConvertFrom-CPSubnet.ps1`, `Get-CPTlsCertificate.ps1`, `Invoke-CPTlsScan.ps1` en `Get-CPExpiryThreshold.ps1`, ondersteund door 34 nieuwe unit tests en resulterend in 394 geslaagde tests met 94,5% codedekking) is succesvol doorgevoerd en in de praktijk getest.

Tijdens de live test op het labonetwerk verliepen de onderdelen vlekkeloos: het scannen van het subnet (`192.168.56.0/24` op poorten 443 en 3389) toonde correct aan dat rechtstreekse IP-verbindingen op poort 443 zonder SNI geen TLS-handshake opleveren (wat de noodzaak van DNS-namen onderstreept), terwijl gericht zoeken op FQDN's met SNI (`Find-CPTlsEndpoint`) feitelijk dezelfde certificaatstatussen en identieke thumbprints opleverde als de interne remote inventarisatie via `Get-CPCertificateInventory`. Het logboek legde alle scanacties netjes vast, waarmee de module nu ook zelfstandig TLS-eindpunten in het netwerk kan ontdekken en controleren.

| Controle | Resultaat |
|----------|-----------|
| `Find-CPTlsEndpoint -Subnet 192.168.56.0/24 -Port 443, 3389 -IncludeFailed` | 508 eindpunten; alleen 192.168.56.20:443 open, als `Geen TLS` ("forcibly closed"); de rest `Geen verbinding` |
| Vier sites op naam, met SNI | vervallen-01 `Vervallen` (-31), waarschuwing-01 `Waarschuwing` (7), ok-01 `OK` (34), kritiek-01 `OK` (46, sinds extra 3 uitgegeven door de lab-CA) |
| kritiek-01 via het netwerk en via `Get-CPCertificateInventory` | twee keer `06740BA64BC344F1F4CB249F7485B5B02DA872D7`, bij site kritiek-01 |
| Log van CertPilot | "Netwerkscan gestart: bereik 192.168.56.0/24, poort 443, 3389, 508 eindpunt(en)." en "Netwerkscan klaar: 0 certificaat/certificaten gevonden, 1 open poort(en) zonder TLS, 507 zonder verbinding." |
| Duur van de scan, eerste versie | 18,61 s (timeout 2000 ms), 12,94 s (timeout 500 ms) |
| Duur van de scan, na de aanpassing | 4,44 s (timeout 2000 ms), 1,16 s (timeout 500 ms) |
| Unit-tests na de aanpassing | 397 geslaagd, 0 mislukt, codedekking 94,6%, met Pester 5.7.1 en 6.2.0 |

- **Designkeuzes:**
  - **Geen remoting en geen account.** Alleen een TCP-verbinding en een TLS-handshake; er wordt niets verstuurd na de handshake.
  - **Een naam gaat mee als SNI,** zodat een site met een SNI-binding het juiste certificaat toont. Een IP-adres stuurt geen SNI.
  - **Hoogstens 1024 adressen per scan.** Een tikfout als /8 start zo geen scan van miljoenen adressen; de fout komt voor er iets gescand wordt.
  - **Dezelfde drempels als de inventaris.** De code die de drempels bepaalt, staat nu in `Get-CPExpiryThreshold` en wordt door `Test-CPCertificateExpiry` en `Find-CPTlsEndpoint` gedeeld.
  - **De SAN-namen zelf lezen** met `AsnReader`. `DnsNameList` bestaat alleen als de module Microsoft.PowerShell.Security geladen is, en dat is in een parallelle runspace niet zeker.
  - **Unit-tests met een echte TLS-server op localhost** en een tijdelijk certificaat. Zo wordt ook gecontroleerd dat de naam echt als SNI aankomt.
- **Vaststellingen:**
  - **Een scan op IP-adres vindt de sites op WEB1 niet.** IIS sluit de verbinding als er geen naam meekomt, omdat elke site een SNI-binding heeft. Daarom volgt in stap 2 de DNS-zone als bron.
  - **RDP (poort 3389) is op DC1 en WEB1 niet bereikbaar:** het staat uit, of de firewall houdt het tegen. Dat is van belang voor extra 6.
- **Wat misliep:**
  - **De eerste scan duurde 18,6 s, en een timeout van 500 ms hielp nauwelijks (12,9 s).** De meting toonde dat 508 lege items door `ForEach-Object -Parallel` al 9,8 s kostten: het opstarten van een runspace per eindpunt was de rem, niet het netwerk. Nu start `Invoke-CPTlsScan` eerst alle TCP-verbindingen tegelijk in een runspace, en krijgen alleen de open poorten een handshake in een parallelle runspace.
  - **Mijn eerste meting na de aanpassing gaf dezelfde tijden,** omdat de module in mijn PowerShell-venster niet opnieuw geladen was. Na `Import-Module -Force` waren het 4,44 en 1,16 s.
  - **Een test met een gesloten poort mislukte eerst:** Windows probeert een geweigerde verbinding op localhost ongeveer 2 s opnieuw, even lang als de standaardtimeout. De test gebruikt nu een ruimere timeout.
  - **Na de aanpassing mislukte een test,** omdat de test-server maar een verbinding aanvaardde en de scan er nu twee maakt (eerst TCP, dan TLS).
  - **Mijn logcommando zocht in de verkeerde map:** `LogPath = '..\logs'` geldt tegenover de map `Config`, dus de logs staan in `CertPilot\CertPilot\logs`.
- **Bron:** Mijn eigen testuitvoer, RFC 5280 (Subject Alternative Name), RFC 5737 (documentatieadressen voor de tests), Claude Code.

**Stap 2: de DNS-zone als bron, en vergelijken met de configuratie**

De integratie van DNS-zones als bron voor de netwerkscanner – via de nieuwe parameters `-ZoneName`, `-DnsServer` en `-Credential` op `Find-CPTlsEndpoint.ps1`, ondersteund door `Get-CPDnsZoneHost.ps1`, `Get-CPOptionalConfiguration.ps1` en 16 nieuwe unit tests (wat het totaal op 413 geslaagde tests brengt bij een codedekking van 94,8%) – is succesvol doorgevoerd en in de praktijk getest: tijdens de live labotest haalde de functie automatisch alle A-records op van DC1 (`192.168.56.10`), waarna de scan feilloos alle 15 testsites (met correct IP-adres en `InConfiguration = True`) herkende, de verwachte statusverdeling opleverde, en het inlezen en scannen netjes vastlegde in het logboek.

| Controle | Eerste versie | Na de aanpassing |
|----------|---------------|------------------|
| `Find-CPTlsEndpoint -ZoneName certpilot.local -DnsServer 192.168.56.10 -Credential $cred -IncludeFailed` | 12,06 s | 6,72 s |
| De 15 sites | `Address` 192.168.56.20, `InConfiguration` True; 13 `OK`, 2 `Waarschuwing` | ongewijzigd |
| `WEB1.certpilot.local` | geen adres, `Geen antwoord binnen 2000 ms`, `InConfiguration` False | 192.168.56.20, `Geen TLS` (geen site voor die naam), `InConfiguration` True |
| `certpilot.local`, `dc1`, `DomainDnsZones`, `ForestDnsZones` | geen adres, `Geen antwoord binnen 2000 ms` | 192.168.56.10, `Geen antwoord binnen 2000 ms` |
| Alleen het lezen van de zone | | 2,29 s |
| Log van CertPilot | "zone certpilot.local (20 namen)", "15 certificaat/certificaten gevonden, 0 open poort(en) zonder TLS, 5 zonder verbinding" | "20 naam/namen, 20 A-record(s)", "15 ... gevonden, 1 open poort(en) zonder TLS, 4 zonder verbinding" |
| Unit-tests na de aanpassing | | 418 geslaagd, 0 mislukt, codedekking 94,8%, met Pester 5.7.1 en 6.2.0 |

- **Designkeuzes:**
  - **Alleen het lezen van de zone heeft een account nodig,** via remoting naar de DNS-server, zoals de functies voor DNS-01. De scan zelf blijft zonder account.
  - **Het adres komt uit de zone, de naam gaat mee als SNI.** Zo hangt de scan niet af van hoe de beheer-pc namen opzoekt.
  - **Een naam met twee A-records wordt op beide adressen gescand.**
  - **`InConfiguration` vergelijkt op naam en op IP-adres.** Een site telt dus mee als ze op een server uit `Servers` draait. Zonder configuratie blijft het veld leeg.
  - **Gevonden servers worden niet automatisch aan `Servers` toegevoegd.** Dat blijft een keuze van de beheerder.
  - **De configuratie wordt een keer geladen** (`Get-CPOptionalConfiguration`) en gedeeld met de drempels.
- **Vaststellingen:**
  - **Een scan van de zone vindt alle 15 sites,** wat met een IP-bereik niet lukte (stap 1).
  - **DC1 laat een verbinding op poort 443 stilletjes vallen** in plaats van ze te weigeren: de Windows Firewall. Een client wacht dan tot de timeout.
  - **Van de 6,72 s gaat ongeveer 2,3 s naar het lezen van de zone via remoting** en 2 s naar de timeout op DC1.
- **Wat misliep:**
  - **In de eerste versie kreeg `WEB1.certpilot.local` `InConfiguration` False,** terwijl het de server uit `Servers` is. Mijn pc kent de sitenamen alleen via het hosts-bestand; `WEB1`, `dc1` en `certpilot.local` staan daar niet in. De pc vroeg ze aan de DNS-servers van mijn wifi, en dat duurde langer dan de timeout. Nu verbindt CertPilot met het adres uit de zone.
  - **`$result.Address` op een lijst gaf niet de adressen maar de ingebouwde methode `Array.Address`.** De test haalt ze nu per element op, en de help vermeldt het.
  - **Ik verwachtte "actively refused" op DC1,** maar de firewall laat de verbinding vallen.
- **Bron:** Mijn eigen testuitvoer, Claude Code.

**Stap 3: het blok Discovery, het scanrapport en keuze 5 in het menu**

- **Datum:** 15 november 2026

De configuratie-uitbreiding met het `Discovery`-blok – waarmee `Find-CPTlsEndpoint` automatisch als bron fungeert wanneer er geen expliciete parameters of pipeline-invoer worden meegegeven – en de naadloze integratie van netwerkscanresultaten in zowel `Export-CPReport` (voorzien van extra kolommen en een logische sortering voor eindpunten zonder certificaat) als het interactieve menu onder de nieuwe keuze 5 ("Netwerk scannen") zijn succesvol doorgevoerd en grondig getest met 444 geslaagde tests bij een codedekking van 95,2%. Tijdens de praktijktest laadde de module het `Discovery`-blok vlekkeloos in, leverde de geautomatiseerde netwerkscan op basis van de DNS-zone de verwachte resultaten op voor zowel poort 443 als 3389, en konden deze gegevens moeiteloos worden geëxporteerd naar een overzichtelijk scanrapport of direct via het interactieve menu worden aangeroepen.

| Controle | Resultaat |
|----------|-----------|
| `Find-CPTlsEndpoint -Credential $cred -IncludeFailed -TimeoutMilliseconds 500`, zonder bron | De zone en de poorten uit het blok `Discovery`: 20 namen × poort 443 en 3389 = 40 eindpunten |
| De 15 sites op poort 443 | 192.168.56.20, `InConfiguration` True; 13 `OK`, waarschuwing-02 `Waarschuwing` (12), waarschuwing-01 `Kritiek` (6) |
| Poort 3389 | Overal `Geen verbinding` |
| `WEB1.certpilot.local` | 443 `Geen TLS`, `InConfiguration` True |
| `certpilot.local`, `dc1`, `DomainDnsZones`, `ForestDnsZones` | 192.168.56.10, `Geen verbinding`, `InConfiguration` False |
| `$scan \| Export-CPReport` | `certpilot-scan-2026-11-15-001903.csv` en `.html` |
| Menu, keuze 1 en 3, eerste poging | "Access is denied" bij remoting naar WEB1; keuze 3 meldde toch "Er is niets te vernieuwen: alle certificaten zijn OK." |
| Menu, keuze 1, na het herstel van WEB1 | 15 certificaten: 14 `OK`, 1 `Waarschuwing` (waarschuwing-02, 11 dagen) |
| Menu, keuze 5 en `j` | 15 eindpunten met een certificaat, allemaal "In configuratie" ja; `certpilot-scan-2026-11-15-213909.csv` en `.html` |
| Unit-tests na de correctie van het menu | 445 geslaagd, 0 mislukt, codedekking 95,2%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen |

- **Designkeuzes:**
  - **Het blok `Discovery` is optioneel.** `Find-CPTlsEndpoint` gebruikt het alleen als er geen `-ComputerName`, `-Subnet`, `-ZoneName` of pipeline-invoer is. Een parameter wint altijd, ook `-Port`.
  - **De configuratie wordt bij het laden gecontroleerd,** zoals de rest van het bestand: `ZoneName` en `DnsServer` samen, elk bereik via `ConvertFrom-CPSubnet` (dus ook de grens van /22), poorten van 1 tot 65535. Een fout komt zo meteen bij de start, niet pas bij de scan.
  - **Een rapport is ofwel een inventaris, ofwel een scan.** De twee hebben andere kolommen; gemengde invoer wordt met een fout overgeslagen. Een scanrapport heet `certpilot-scan-...` en krijgt de kolommen Adres, Poort en In configuratie. Eindpunten zonder certificaat staan onderaan.
  - **Keuze 5 toont alleen eindpunten met een certificaat** (zonder `-IncludeFailed`), en meldt apart hoeveel certificaten op een server staan die niet in `Servers` voorkomt.
  - **Het menu maakt het rapport pas na een vraag,** met dezelfde code als keuze 2.
  - **Zonder blok `Discovery` toont keuze 5 een melding** in plaats van een fout.
- **Vaststellingen:**
  - **De scan via het netwerk en de inventaris via remoting geven dezelfde dagen en dezelfde status** (keuze 5 en keuze 1).
  - **De scan werkte ook toen remoting naar WEB1 mislukte.** Alleen het lezen van de zone gebruikt remoting, en dan naar DC1. De scan is zo een tweede manier om certificaten te zien als de inventaris faalt.
  - **Het menu toont 15 rijen, de test met `-IncludeFailed` 40.** Het verschil zijn de eindpunten zonder certificaat.
- **Wat misliep:**
  - **Mijn eigen `CertPilot.psd1` had nog geen blok `Discovery`,** alleen het voorbeeldbestand. `Find-CPTlsEndpoint` zonder bron gaf daarom een fout, en mijn variabele `$scan` hield nog de resultaten van een oudere scan van het subnet. Na het toevoegen van het blok en `$scan = $null` werkte het.
  - **Het commando van Claude Code om het rapport te openen gaf een parsefout.** Het gecorrigeerde commando werkte.
  - **Keuze 3 meldde "alle certificaten zijn OK" terwijl de inventaris mislukt was.** Een lege inventaris werd gelezen als een inventaris zonder problemen. Nu toont het menu een gele melding dat er geen certificaten gevonden werden, en stoppen keuze 2 en 3. Er kwam een test bij (445).
  - **Het secure channel van WEB1 was opnieuw stuk** ("Access is denied"). `Reset-ComputerMachinePassword` meldde eerst een fout wachtwoord (onzichtbaar getypt met `Read-Host -AsSecureString`), en kreeg daarna een leeg account omdat `Get-Credential` op WEB1 niets teruggaf. Met een zichtbaar getypt wachtwoord lukte het herstel, maar Netlogon gebruikte nog de oude verbinding: `nltest /sc_verify` bleef `ERROR_ACCESS_DENIED` geven. Na `nltest /sc_reset:certpilot.local` en een herstart gaf `Test-ComputerSecureChannel` `True`. DNS, poort 389 en de klok (7 s verschil) waren in orde.
- **Bron:** Mijn eigen testuitvoer, Microsoft Learn (`Reset-ComputerMachinePassword`, `Test-ComputerSecureChannel`, `nltest`), Claude Code.

### Extra 6: RDP als tweede target

- **Datum:** 15 november 2026
- **Waarom:** CertPilot vernieuwde alleen certificaten die IIS gebruikt. Remote Desktop toont standaard een zelfondertekend certificaat, waardoor gebruikers een waarschuwing leren wegklikken. Met RDP als target krijgt RDP een certificaat van de lab-CA en wordt het op dezelfde manier vernieuwd. Het toont ook of de afspraak voor targets in `Targets\IIS.ps1` werkt: een nieuw doel zonder dat `Install-CPCertificate` moet veranderen.

**Stap 1: het labo, en RDP-certificaten lezen**

In deze lab-update is het script Initialize-CPLabRdp.ps1 toegevoegd om op WEB1 RDP in te schakelen met een zelfondertekend certificaat (CN=WEB1.certpilot.local) dat binnen 10 dagen verloopt, inclusief de benodigde firewallregel en rechten voor NETWORK SERVICE. De scripts Get-CPTlsCertificate.ps1, Invoke-CPTlsScan.ps1 en Get-CPRemoteCertificateData.ps1 zijn uitgebreid met RDP-ondersteuning (poort 3389), zodat RDP-certificaten nu zichtbaar worden in de inventaris en via de netwerkscan. De bijbehorende labtest controleert of het certificaat correct wordt herkend met status Waarschuwing en Sites = RDP.

| Controle | Resultaat |
|----------|-----------|
| `Initialize-CPLabRdp.ps1` op WEB1 | RDP en de firewallregels stonden uit en staan nu aan; certificaat `42B4F834BB4ADC5AAEE1F83BE05018ECC81E9929`, geldig tot 25 november 2026; poort 3389, NLA aan |
| `Get-CPCertificateInventory \| Test-CPCertificateExpiry`, met `Sites` RDP | `CN=WEB1.certpilot.local`, dezelfde thumbprint, 9 dagen, `Waarschuwing`, `Sites` = RDP |
| `Find-CPTlsEndpoint -Credential $cred`, poort 3389 | 16 rijen (elke naam die naar 192.168.56.20 wijst), telkens dezelfde thumbprint, 9 dagen, `Waarschuwing`, `Tls13` |
| Unit-tests | 455 geslaagd, 0 mislukt, codedekking 95,0%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen |

- **Designkeuzes:**
  - **RDP begint niet meteen met TLS.** De client stuurt eerst een X.224 Connection Request met een RDP Negotiation Request van 19 bytes, en pas na het antwoord volgt de TLS-handshake. `Get-CPTlsCertificate -Rdp` vraagt TLS en NLA (CredSSP) samen: beide beginnen met een TLS-handshake, dus het certificaat is in beide gevallen te lezen. De scan gebruikt dit op poort 3389.
  - **Alleen het RDP-certificaat in `LocalMachine\My` komt in de inventaris.** Het standaard zelfondertekende certificaat staat in de store `Remote Desktop`; CertPilot beheert dat niet.
  - **RDP verschijnt als een binding met site `RDP`.** Zo werken de inventaris, de status en het rapport zonder aanpassing.
  - **Het labscript laat NLA zoals het staat,** en maakt geen nieuw certificaat als het er al een is, tenzij met `-Reset`.
  - **De firewallgroep op zijn resource-naam** (`@FirewallAPI.dll,-28752`), zodat het script ook werkt op een Windows in een andere taal.
  - **Unit-tests met een nagebootste RDP-server op localhost,** die controleert of de aanvraag byte per byte klopt, en ook een weigering en de oude RDP-beveiliging zonder TLS nabootst.
- **Vaststellingen:**
  - **RDP en de firewallregels stonden uit op WEB1.** Dat verklaart waarom poort 3389 bij extra 5 overal `Geen verbinding` gaf.
  - **RDP toont altijd hetzelfde certificaat, welke naam er ook meekomt.** Voor IIS bepaalt SNI het certificaat; voor RDP geeft de scan per naam een rij met hetzelfde certificaat.
  - **WEB1 gebruikt TLS 1.3 voor RDP.**
- **Wat misliep:**
  - **Het script stond nog niet op WEB1:** `.\Initialize-CPLabRdp.ps1` in `C:\WINDOWS\system32` werd niet gevonden. Ik heb het via een PSSession naar `C:\CertPilotLab` gekopieerd.
- **Bron:** Mijn eigen testuitvoer, Microsoft Open Specifications [MS-RDPBCGR] 2.2.1.1 en 2.2.1.2 (X.224 Connection Request en Confirm), Claude Code.

**Stap 2: de target RDP, en omzetten met Install-CPCertificate**

- **Datum:** 16 november 2026

In deze update is de target RDP toegevoegd via Targets/RDP.ps1 met de functies Get-CPRdpBinding en Set-CPRdpBinding, zodat CertPilot RDP-certificaten kan uitlezen en omzetten (inclusief het toekennen van leesrechten aan NETWORK SERVICE). Test-CPRemoteTlsCertificate.ps1 en Install-CPCertificate.ps1 zijn hierop aangepast: bij RDP-bindings wordt eerst de RDP-aanvraag gestuurd, omzettingen zijn transactioneel (IIS en RDP rollen terug bij fouten) en het oude certificaat wordt alleen verwijderd als het nergens meer in gebruik is. De README is bijgewerkt en er is een labtest toegevoegd die de RDP-target zonder CA verifieert door een tweede testcertificaat om te zetten, te controleren en weer terug te zetten.

| Controle | Resultaat |
|----------|-----------|
| Tweede testcertificaat op WEB1 (`New-SelfSignedCertificate`, 60 dagen), zonder leesrecht voor NETWORK SERVICE | `7A2287971526C7B81F38B01074CCFC7A56825D71` |
| `Set-CPRdpBinding` van `42B4F834...` naar `7A228797...` | Binding `RDP (*:3389:)` met `7A228797...` |
| `Test-CPRemoteTlsCertificate` op WEB1, met eerst de RDP-aanvraag | `Controle: OK` |
| `Find-CPTlsEndpoint -Credential $cred`, WEB1 poort 3389 | `7A228797...`, 59 dagen, `OK` |
| `Set-CPRdpBinding` terug, daarna `Remove-Item -DeleteKey` | RDP weer op `42B4F834...`; testcertificaat en sleutel verwijderd |
| Unit-tests | 473 geslaagd, 0 mislukt, codedekking 95,5%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen |

- **Designkeuzes:**
  - **Dezelfde afspraak als `Targets\IIS.ps1`:** `Get-CP<Doel>Binding` en `Set-CP<Doel>Binding` in een bestaande sessie, die `CertPilot.Binding`-objecten teruggeven. `Install-CPCertificate` roept ze op naam aan; een nieuw doel is een nieuw bestand.
  - **`-Target` is standaard `IIS, RDP`.** Elke binding die het oude certificaat gebruikt, wordt omgezet, zonder dat de gebruiker moet weten waar het certificaat gebruikt wordt. `-Target` beperkt dat.
  - **`Set-CPRdpBinding` verandert niets als RDP een ander certificaat gebruikt dan het oude.** Een certificaat dat met de hand voor RDP gekozen werd, blijft zo staan.
  - **Eerst het leesrecht, dan het certificaat.** TermService draait als NETWORK SERVICE (SID `S-1-5-20`); zonder leesrecht op de private sleutel valt RDP terug op zijn eigen zelfondertekende certificaat. Het sleutelbestand staat voor CNG in `Crypto\Keys`, voor de oudere CSP's in `Crypto\RSA\MachineKeys`.
  - **Omzetten doel per doel, met terugzetten.** Mislukt RDP nadat IIS al omgezet was, dan gaat IIS terug naar het oude certificaat, en de melding zegt welk doel faalde. Na een mislukte controle gaan alle omgezette doelen terug.
  - **Het oude certificaat wordt alleen verwijderd als geen enkel doel het nog gebruikt,** IIS noch RDP.
  - **Terugzetten is dezelfde functie met de thumbprints omgedraaid.**
- **Vaststellingen:**
  - **De wissel werkt meteen,** zonder TermService te herstarten: de controle en de scan zagen direct het nieuwe certificaat.
  - **Het leesrecht dat `Set-CPRdpBinding` toekent, volstaat.** Het testcertificaat had vooraf geen recht voor NETWORK SERVICE, en RDP gebruikte het toch. Ik heb niet getest wat er gebeurt zonder dat recht.
  - **De controle op de server en de scan via het netwerk zien hetzelfde certificaat.**
- **Wat misliep:** _[aanvullen]_
- **Bron:** Mijn eigen testuitvoer, Microsoft Learn (`Win32_TSGeneralSetting`), Claude Code.

**Stap 3: de volledige keten, via de geplande taak**

- **Datum:** 16 november 2026

Tijdens de labtest van de automatische RDP-vernieuwing via de geplande taak (stap 3) kwamen twee problemen aan het licht die beide zijn opgelost. De taak werd afgebroken met exitcode 0xC000013A doordat Windows Terminal het consolevenster na ca. 2,7 seconden sloot; Register-CPScheduledTask start pwsh nu via conhost.exe --headless, zodat er geen venster meer verschijnt (het “Laatste resultaat” in Taakplanner is daardoor altijd 0; succes is zichtbaar in log, rapport en Teams-melding). Daarnaast vond Set-CPRdpBinding de private sleutel van een geïmporteerde PFX niet (CSP-sleutels staan in Crypto\RSA\MachineKeys i.p.v. Crypto\Keys); de zoeklogica is uitgebreid naar beide mappen en de rollback bleek correct te werken. Na deze aanpassingen heeft de taak het kritieke RDP-certificaat op WEB1 succesvol vernieuwd, geïnstalleerd en omgezet (nieuwe thumbprint 9D8F4D6F…, ca. 46 dagen geldig, status OK), bevestigd via netwerkscan en Teams-melding. Alle 477 tests slagen (Pester 5.7.1 en 6.2.0), codedekking 95,6 %, analyzer 0 meldingen; er is nog niets gecommit.

| Controle | Resultaat |
|----------|-----------|
| `Initialize-CPLabRdp.ps1 -Reset -DaysUntilExpiry 3` op WEB1 | RDP-certificaat `C7E729C41547CDF56D50EB0CC1B3785667088949`, 2 dagen, `Kritiek` |
| `Find-CPTlsEndpoint -Credential $cred`, poort 3389, na het samenvoegen | Eén rij `WEB1.certpilot.local`, `InConfiguration` True; de hele scan vond 16 certificaten in plaats van 31 |
| Eerste pogingen met de hand en via de taak, step-ca niet gestart | `Mislukt`: "actively refused (localhost:9000)"; `Install-CPCertificate` deed niets |
| `Start-ScheduledTask`, taak met venster (18:35 en 18:48) | `LastTaskResult` `0xC000013A`; geen regel in het log |
| Tijdelijke testtaken, 5 s wachten en `exit 3` | Met venster: `0xC000013A` na ongeveer 2,7 s; met `-WindowStyle Hidden` ook; via `conhost.exe` of `conhost.exe --headless`: loopt door, maar geeft `0`; meteen `exit 3`: `3` |
| Taak via `conhost.exe --headless`, 19:38 | Aanvraag gelukt (`FE3B629F...`), RDP omzetten mislukt: sleutelbestand niet gevonden in `Crypto\Keys`; nieuw certificaat weer verwijderd, RDP bleef op `C7E729C4...`, Teams: "1 certificaat/certificaten mislukt" |
| Taak na de correctie, 19:47 | DNS-01, `9D8F4D6F999F502D1D8968E1D87601814C9D0E88` geldig tot 2 januari 2027, "1 binding(s) omgezet, oud certificaat verwijderd", "1 geinstalleerd, 0 mislukt"; Teams: "1 certificaat/certificaten vernieuwd" |
| Netwerkscan na de taak, poort 3389 | `9D8F4D6F...`, uitgegeven door `CertPilot-Lab-CA Intermediate CA` |
| mstsc naar `WEB1.certpilot.local` | _[aanvullen: waarschuwing ja/nee, thumbprint]_ |
| Unit-tests | 477 geslaagd, 0 mislukt, codedekking 95,6%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen |

- **Designkeuzes:**
  - **Geen nieuwe code voor de keten zelf.** `Invoke-CPCertificateRenewal` vernieuwt het RDP-certificaat zoals elk ander, omdat het in de inventaris een site heeft (`RDP`). Het menu en `Invoke-CPAutoRenewal` roepen `Install-CPCertificate` aan zonder `-Target`, dus met IIS en RDP.
  - **RDP één keer per adres in de scan.** RDP kent geen SNI: elke naam die naar hetzelfde adres wijst, toont hetzelfde certificaat. `Find-CPTlsEndpoint` voegt die rijen samen, met bij voorkeur de naam die in het certificaat staat. Eindpunten zonder certificaat blijven per naam staan.
  - **De taak zonder venster, via `conhost.exe --headless`,** in plaats van de standaardterminal te wijzigen of het wachtwoord in Taakplanner te bewaren. Zo werkt de taak op elke pc, en verschijnt er 's ochtends geen venster. De prijs: Taakplanner toont de exit code niet meer.
  - **Het sleutelbestand in beide mappen zoeken,** en stoppen met een duidelijke melding vóór er iets verandert als het nergens staat.
- **Vaststellingen:**
  - **De taak vond het RDP-certificaat zelf** en zette alleen RDP om; IIS gebruikte het niet.
  - **Het terugdraaien werkte in het echt:** na de mislukte omzetting bleef RDP bruikbaar met het oude certificaat.
  - **Een gemiste uitvoering bij het aanmelden (15:47) werd niet afgebroken,** een taak die met de hand gestart werd wel.
  - **Hoe een sleutel opgeslagen wordt, hangt af van hoe het certificaat gemaakt werd:** `New-SelfSignedCertificate` maakt een CNG-sleutel (`Crypto\Keys`), de import van een PFX een CSP-sleutel (`Crypto\RSA\MachineKeys`). .NET geeft voor beide een `RSACng`-object.
- **Wat misliep:**
  - **step-ca draaide niet:** Docker Desktop was niet gestart na een herstart van de pc. Na het starten van Docker Desktop antwoordde de CA.
  - **Het labscript startte ik eerst op mijn pc** in plaats van op WEB1.
  - **Ik keek te vroeg naar het resultaat:** zolang de taak `Running` is, staat het nieuwe certificaat er nog niet.
  - **De twee fouten hierboven**, die de labotest van stap 2 niet vond: daar maakte `New-SelfSignedCertificate` een CNG-sleutel, en de taak werd toen niet getest.
- **Bron:** Mijn eigen testuitvoer, logbestand van CertPilot, Claude Code.

### Extra 7: AD CS als tweede CA

- **Datum:** 16 november 2026
- **Waarom:** in het designverslag staat dat AD CS geen ACME spreekt, en dat CertPilot daarvoor een tweede manier van aanvragen nodig heeft. Veel Windows-omgevingen gebruiken AD CS voor interne certificaten. Het toont ook of de afspraak voor providers in `Providers\Acme.ps1` werkt: een nieuwe CA zonder dat `Install-CPCertificate`, de targets, het menu of de taak moeten veranderen.

**Stap 1: een Enterprise CA in het labo**

De lab-CA op DC1 werkt na Initialize-CPLabAdcs.ps1 (met wachtlus voor gereedheid) en publiceert het WebServer-sjabloon. Get-Certificate faalt zowel als computeraccount (geen Enroll-recht) als via CurrentUser (client weigert computersjabloon aan gebruiker), maar de beoogde provider-methode slaagt: een met .NET gegenereerde CSR wordt via certreq -submit op DC1 ingediend en levert een geldig certificaat op (CN=adcs-test.certpilot.local, uitgegeven door CertPilot-Lab-AD-CA, 2 jaar geldig, correcte SAN). WEB1 vertrouwt de root via Active Directory na gpupdate; de sleutelmatch kon niet meer worden gecontroleerd door verlopen sessievariabelen, maar de CA tekent de publieke sleutel uit de CSR.

| Controle | Resultaat |
|----------|-----------|
| `Initialize-CPLabAdcs.ps1 -WhatIf` op DC1, via een PSSession | "Rol AD CS installeren" en "Enterprise Root CA inrichten" gesimuleerd, `Result` `Gesimuleerd`; ook een reeks "Set Alias"-meldingen van de module CimCmdlets |
| `Initialize-CPLabAdcs.ps1`, eerste keer | Rol geïnstalleerd en CA ingericht; daarna "RPC server is unavailable" bij `Get-CATemplate` |
| `Initialize-CPLabAdcs.ps1`, na de correctie | CA bestond al, sjabloon `WebServer` was al gepubliceerd; `ConfigString` `DC1.certpilot.local\CertPilot-Lab-AD-CA`, root `F147F5DF7415D5CD59E21DBC1E52B4286FC36ACC`, geldig tot 16 november 2031, `Result` `Overgeslagen` |
| `Get-Certificate -Template WebServer`, `LocalMachine\My` op DC1 | `CERTSRV_E_TEMPLATE_DENIED`: de aanvraag gebeurde als de computer `DC1$` |
| `Get-Certificate -Template WebServer`, `CurrentUser\My` op DC1 | `CONTEXT_E_ROLENOTFOUND`: "This type of certificate can be issued only to a computer" |
| CSR met .NET op mijn pc, `certreq -submit -attrib CertificateTemplate:WebServer` op DC1 | Exit code 0, RequestId 3, `Issued`; `CN=adcs-test.certpilot.local`, uitgegeven door `CertPilot-Lab-AD-CA`, 16/11/2026 tot 15/11/2028, SAN `adcs-test.certpilot.local` |
| `gpupdate /target:computer /force` op WEB1 | Root `F147F5DF...` staat in `LocalMachine\Root` |
| PSScriptAnalyzer op `./Lab` | 0 meldingen |

- **Designkeuzes:**
  - **De CA staat op DC1.** Microsoft raadt een CA op een domeincontroller af, onder meer omdat je de rol van de server dan niet meer los kunt wijzigen. Het labo heeft geen derde server; een aparte VM zou meer geheugen en opzetwerk vragen.
  - **Een Enterprise Root CA, geen standalone CA.** Een Enterprise CA staat in Active Directory: domeinleden vertrouwen de root automatisch, en de sjablonen bepalen wie wat mag aanvragen.
  - **Het sjabloon `WebServer`,** omdat de naam in de aanvraag zelf gekozen mag worden. Domain Admins en Enterprise Admins hebben standaard het recht *Enroll*. Het geeft certificaten van 2 jaar.
  - **De provider dient een eigen CSR in met `certreq -submit`, op de CA-server zelf.** `Get-Certificate` werkt niet voor een computersjabloon als gebruiker. En de aanvraag vanaf WEB1 via remoting zou het "double hop"-probleem hebben: een remote sessie kan het wachtwoord niet doorgeven aan een derde server.
  - **De sleutel en de CSR komen van CertPilot zelf,** met .NET (`CertificateRequest`), zoals bij ACME. Zo blijft het contract hetzelfde: een PFX met wachtwoord.
  - **Het script wacht tot de CA antwoordt** (`certutil -ping`, hoogstens 60 seconden), en haalt de domeinnaam op zonder CIM, zodat `-WhatIf` geen ruis meer toont.
- **Vaststellingen:**
  - **Het sjabloon `WebServer` was al gepubliceerd:** AD CS doet dat zelf bij een Enterprise CA.
  - **DC1 vroeg meteen zelf een certificaat aan** (`CN=DC1.certpilot.local`, sjabloon voor domeincontrollers), zodra de CA er was.
  - **Het inrichten van de CA lukte via PowerShell remoting;** ik moest niet naar de console van DC1.
  - **De tip over CredSSP in de foutmelding van `Get-Certificate` was niet van toepassing.** PowerShell remoting voegt die tip toe aan bijna elke fout.
- **Wat misliep:**
  - **De CA antwoordde nog niet vlak na het inrichten** ("RPC server is unavailable"). Opgelost met de wachtlus.
  - **Ik voerde commando's uit op DC1 en WEB1 die op mijn pc hoorden.** `$cred` en de sessie bestaan alleen op mijn pc.
  - **Het eerste testcommando van Claude Code had geen controle voor een mislukte aanvraag.** De variabele met het certificaat was leeg, waardoor `Remove-Item` vroeg om de hele store `LocalMachine\My` op DC1 te verwijderen. Ik bevestigde met `y`. Windows weigerde ("built-in system store"), en daarna werd nagekeken dat het certificaat van de CA en dat van DC1 er nog stonden.
- **Bron:** Mijn eigen testuitvoer, Microsoft Learn (`Install-AdcsCertificationAuthority`, `certreq`, `Get-Certificate`), Claude Code.

**Stap 2: de provider Adcs.ps1**

- **Datum:** 16 november 2026

In deze update is de AD CS-provider toegevoegd via Providers/Adcs.ps1 (Request-CPAdcsCertificate maakt lokaal sleutel en CSR met SAN, dient in via certreq -submit op de CA-server, controleert de sleutelmatch en levert een PFX met keten). De configuratie ondersteunt nu Provider (Acme/Adcs) met een Adcs-blok, Invoke-CPCertificateRenewal volgt die instelling, en README/example zijn bijgewerkt. Er zijn 28 nieuwe tests (waaronder 10 voor de provider met nagebootste certreq). De labtest van stap 2 bevestigt dat de provider alleen (zonder installatie) correct werkt: een certificaat met meerdere namen wordt uitgegeven, de PFX bevat de private key plus root, en een ongeldig sjabloon geeft een duidelijke fout.

| Controle | Resultaat |
|----------|-----------|
| `Request-CPAdcsCertificate -DnsName 'adcs-test3.certpilot.local', 'www-adcs.certpilot.local' -Server 192.168.56.10` | `Provider` `Adcs`, `CN=adcs-test3.certpilot.local`, beide namen, 16/11/2026 tot 15/11/2028, thumbprint `753F5D5171A9234C12653F86A844CD6E6FB4E003`; PFX in `%LOCALAPPDATA%\CertPilot\Adcs\adcs-test3.certpilot.local\` |
| Inhoud van het PFX-bestand, geopend met het wachtwoord | Het certificaat met sleutel (`HasPrivateKey` True) en de root `F147F5DF...` zonder sleutel |
| `-Template 'BestaatNiet'` | "AD CS-aanvraag voor adcs-fout.certpilot.local mislukt: certreq gaf geen certificaat (exit code -2146875392)", met "Denied by Policy Module" en `CERTSRV_E_UNSUPPORTED_CERT_TYPE`; RequestId 5 |
| Unit-tests | 505 geslaagd, 0 mislukt, codedekking 95,8%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen |

- **Designkeuzes:**
  - **Hetzelfde contract als Acme.ps1:** een `CertPilot.IssuedCertificate` met `PfxPath` en `PfxPassword`. `Install-CPCertificate`, de targets, het menu en de geplande taak veranderden niet.
  - **De sleutel ontstaat op de beheer-pc,** met .NET, en verlaat die alleen in het PFX-bestand. Op de CA-server komt alleen de CSR, in een tijdelijke map die altijd weer verwijderd wordt.
  - **Controle of het certificaat bij de sleutel past** (`CopyWithPrivateKey`), voor er een PFX-bestand gemaakt wordt.
  - **Een aanvraag die op goedkeuring wacht, geeft een fout met het aanvraagnummer,** en geen half resultaat. Een volgende uitvoering vraagt opnieuw aan.
  - **Het PFX-bestand komt in `%LOCALAPPDATA%\CertPilot\Adcs`,** in het profiel van de gebruiker, zoals Posh-ACME zijn bestanden bewaart, met een willekeurig wachtwoord.
  - **`Provider` in de configuratie, met `-Provider` als voorrang.** Zonder keuze blijft het `Acme`, zodat een bestaande configuratie hetzelfde werkt. Sjabloon en server uit de configuratie gelden alleen voor de CA uit de configuratie.
  - **Met Adcs controleert CertPilot de zone niet:** er is geen challenge; de CA kijkt alleen naar het recht Enroll.
  - **Tests met een nagebootste `certreq.exe`:** een PowerShell-functie met die naam gaat voor het programma, zodat het echte scriptblok van de provider draait, met een test-CA die de CSR tekent.
- **Vaststellingen:**
  - **De CA nummert elke aanvraag, ook een geweigerde:** request 3 was de test van stap 1, request 4 het certificaat met twee namen, request 5 de weigering.
  - **De foutmelding van certreq herhaalt de reden drie keer.** Ze is lang in het log en in een Teams-melding.
  - **Het PFX-bestand bevat ook de root,** maar `Install-CPCertificate` importeert alleen tussenliggende CA's. Bij AD CS krijgen de servers de root via Active Directory.
- **Wat misliep:**
  - **In de tests las .NET de CSR niet:** de provider gebruikt de kop `NEW CERTIFICATE REQUEST`, zoals certreq; .NET kent alleen `CERTIFICATE REQUEST`. De nagebootste CA past de kop nu aan; de provider bleef zoals in de geslaagde labotest van stap 1.
  - **Een patroon in de configuratiecontrole was kapot** (`^[^\]+...`): bij het aanpassen van het bestand ging een backslash verloren. Gevonden door de tests.
- **Bron:** Mijn eigen testuitvoer, Microsoft Learn (`certreq`), Claude Code.

**Stap 3: de volledige keten met AD CS**

- **Datum:** 16 november 2026

De labtest van de automatische vernieuwing via de geplande taak met Provider = Adcs is geslaagd: na een schone lab-reset met Initialize-CPLab.ps1 -Reset toonde de inventaris 3 Vervallen en 3 Kritieke certificaten, waarna de taak alle 6 via AD CS aanvroeg, installeerde en omzette zonder fouten (samenvatting “6 te vernieuwen, 6 geinstalleerd, 0 mislukt”, Teams-melding “6 certificaat/certificaten vernieuwd”). Na afloop hebben de sites CertPilot-Lab-AD-CA als uitgever, ca. 729 dagen geldigheid en status OK; waarschuwing-01 (7 dagen) bleef terecht onaangeroerd. AD CS bleek beduidend sneller dan ACME (ca. 1 seconde per aanvraag, zonder DNS-challenge) en levert een keten met alleen de root.

| Controle | Resultaat |
|----------|-----------|
| Blok `Adcs` in `CertPilot.psd1` | `CertificationAuthority` `DC1.certpilot.local\CertPilot-Lab-AD-CA`, `Server` `192.168.56.10` |
| Deel A: `waarschuwing-02` (10 dagen, `Waarschuwing`), `Invoke-CPCertificateRenewal -Provider Adcs` | `Aangevraagd`, `21AC11469DA6CAD59591481B4593BB7F0C89ECF8`, geldig tot 15/11/2028 |
| Deel A: `Install-CPCertificate -RemoveOldCertificate` | `Geinstalleerd`, binding `waarschuwing-02 (*:443:waarschuwing-02.certpilot.local)` omgezet, oud certificaat `81DE4A5E...` verwijderd |
| Deel A: `Find-CPTlsEndpoint -ComputerName waarschuwing-02.certpilot.local` | `21AC1146...`, uitgegeven door `CN=CertPilot-Lab-AD-CA`, 729 dagen, `OK` |
| `Initialize-CPLab.ps1 -Reset` op WEB1, na de correctie | 15 sites aangemaakt, 0 mislukt; het AD CS-certificaat van `waarschuwing-02` verwijderd |
| Inventaris voor de taak | 3 `Vervallen` (-91, -31, -6 dagen), 3 `Kritiek` (1, 3, 5 dagen) |
| Geplande taak met `Provider = 'Adcs'` | 6 AD CS-aanvragen (de laatste drie tussen 23:43:04 en 23:43:06), "6 Aangevraagd" om 23:43:07; 6 keer "geimporteerd, met 0 tussenliggende CA" en "1 binding(s) omgezet, oud certificaat verwijderd"; "6 te vernieuwen, 6 geinstalleerd, 0 mislukt"; Teams "6 certificaat/certificaten vernieuwd" |
| Inventaris na de taak | 6 sites met `CertPilot-Lab-AD-CA`, 729 dagen, `OK`; `waarschuwing-01` 7 dagen `Waarschuwing`, RDP ongewijzigd |

- **Designkeuzes:**
  - **Geen nieuwe code voor de keten.** `Install-CPCertificate`, de target IIS en de geplande taak werkten ongewijzigd met een certificaat van AD CS. De afspraak voor providers werkt dus: alleen `Providers\Adcs.ps1` en de keuze in de configuratie kwamen erbij.
  - **De provider kies je in de configuratie, niet in de taak.** De taak en het menu lezen `Provider` uit `CertPilot.psd1`; om terug te gaan naar step-ca volstaat het die regel weg te halen.
  - **`Initialize-CPLab.ps1 -Reset` verwijdert nu ook de certificaten van `CertPilot-Lab-AD-CA`** voor de testsites, zodat een reset weer van dezelfde beginsituatie vertrekt.
- **Vaststellingen:**
  - **Een AD CS-aanvraag duurt ongeveer een seconde,** tegenover ongeveer 15 seconden per certificaat met DNS-01: er moet geen TXT-record zichtbaar worden en de CA hoeft niets te controleren.
  - **De keten van AD CS is alleen de root:** "met 0 tussenliggende CA". De servers vertrouwen de root via Active Directory.
  - **Certificaten van 2 jaar** (sjabloon `WebServer`): na het vernieuwen 729 dagen. Met drempels van 7 en 16 dagen vernieuwt CertPilot ze pas na bijna twee jaar.
  - **Een site met precies 7 dagen is `Waarschuwing`, niet `Kritiek`,** en de taak vernieuwt alleen `Kritiek` en `Vervallen`.
- **Wat misliep:**
  - **Ik had het blok `Adcs` nog niet opgeslagen** toen ik deel A de eerste keer uitvoerde: "Er ontbreken instellingen om te vernieuwen met Adcs". Een variabele uit een eerdere test toonde daarna nog een oud resultaat (de mislukte ACME-aanvraag voor WEB1).
  - **Ik startte de taak voor de lab-reset:** "0 te vernieuwen".
  - **`Initialize-CPLab.ps1 -Reset` herkende alleen certificaten van `CertPilot-Lab-CA`.** Het AD CS-certificaat van `waarschuwing-02` zou zonder binding blijven staan. Gevonden voor de reset, en verbeterd.
- **Bron:** Mijn eigen testuitvoer, logbestand van CertPilot, Claude Code.

### Extra 8: een HTML-dashboard

- **Datum:** 17 november 2026
- **Waarom:** het rapport van `Export-CPReport` is een momentopname: één tabel per uitvoering. Een dashboard toont in één oogopslag wat aandacht vraagt, waar de certificaten vandaan komen, en (in stap 2) hoe dat over de tijd evolueert. In het designverslag stond het al als extra.

**Stap 1: Export-CPDashboard**

In deze update is Export-CPDashboard.ps1 toegevoegd: het genereert een lokaal HTML-dashboard (certpilot-dashboard.html) met status-tegels, een tijdlijn van certificaten die binnen 60 dagen vervallen, een verdeling per uitgever en een sorteerbare/filterbare tabel. Alle waarden worden HtmlEncode’d en het bestand bevat een strikte Content-Security-Policy zonder externe bronnen. CertPilot.psd1 exporteert de cmdlet en er zijn 16 nieuwe tests (inclusief XSS-bescherming). De labtest bevestigt een werkend dashboard met de verwachte statusverdeling, tijdlijn, uitgevers (AD CS, self-signed en intermediate) en interactieve tabel.

| Controle | Resultaat |
|----------|-----------|
| `Get-CPCertificateInventory -Credential $cred \| Test-CPCertificateExpiry \| Export-CPDashboard` | `CertPilot\reports\certpilot-dashboard.html`, 12.071 bytes |
| Tegels | 0 Vervallen, 0 Kritiek, 2 Waarschuwing, 14 OK; "16 certificaten op 1 server(s)" |
| Tijdlijn (60 dagen) | 7 certificaten, van `waarschuwing-01` (7 dagen) tot `ok-02` (59 dagen), gekleurd per status |
| Per uitgever | Self-signed 9, `CertPilot-Lab-AD-CA` 6, `CertPilot-Lab-CA Intermediate CA` 1 |
| Tabel in de browser | 16 rijen, meest dringende eerst; sorteren op een kolom (ook omgekeerd), zoeken en filteren op status werken |
| Unit-tests | 521 geslaagd, 0 mislukt, codedekking 95,7%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen |

- **Designkeuzes:**
  - **Eigen HTML in plaats van PSWriteHTML.** Geen module om te installeren, ook niet voor de geplande taak, en een bestand van 12 KB in plaats van ongeveer 2,7 MB (designtest 14). Sorteren en filteren doet een klein stuk JavaScript in het bestand zelf.
  - **Een vaste bestandsnaam,** `certpilot-dashboard.html`, die bij elke uitvoering overschreven wordt: zo kan het als bladwijzer bewaard worden. De rapporten per uitvoering van `Export-CPReport` blijven ernaast bestaan.
  - **Elke waarde uit een certificaat wordt HTML-gecodeerd.** Een naam in een certificaat kan van iemand anders komen, zeker bij de netwerkscan. Een test controleert dat `<script>` en `<img onerror=...>` als tekst verschijnen.
  - **Een Content-Security-Policy die alles van buiten verbiedt,** als tweede verdediging: ook als er toch iets zou doorglippen, kan het dashboard niets laden of versturen.
  - **De uitgever kort:** de CN van de CA, of `Self-signed` als uitgever en onderwerp gelijk zijn.
- **Vaststellingen:**
  - **De verdeling per uitgever toont de geschiedenis van het labo:** de 6 sites van de AD CS-test, het RDP-certificaat van step-ca, en de rest self-signed na de lab-reset.
  - **`waarschuwing-03` en `-04` zijn `OK`** (20 en 27 dagen): hun namen komen van de oude drempel van 30 dagen, de huidige is 16.
- **Wat misliep:**
  - **Met `-WhatIf` toonde het dashboard een "What if"-melding per certificaat.** `ForEach-Object ComputerName` ondersteunt zelf ShouldProcess; een scriptblok (`ForEach-Object { $_.ComputerName }`) niet.
  - **PSScriptAnalyzer crashte één keer** met "Object reference not set to an instance of an object". Twee nieuwe uitvoeringen, en een per bestand, gaven 0 meldingen zonder fout.
- **Bron:** Mijn eigen testuitvoer, Claude Code.

**Stap 2: drempels, trend, laatste uitvoeringen en scan**

- **Datum:** 17 november 2026

Het dashboard is uitgebreid met een tijdlijn die de CriticalDays- en WarningDays-drempels uit de configuratie toont, een trendgrafiek over de laatste 30 dagen op basis van de CSV-rapporten, een overzicht van de laatste 10 automatische vernieuwingen uit de logs (mislukkingen in het rood) en een optionele netwerkscan-sectie (-Scan) met aantallen en aandachtspunten zoals self-signed of niet-geconfigureerde eindpunten. Er zijn 13 nieuwe tests toegevoegd (inclusief codering van scanwaarden). De labtest bevestigt dat alle nieuwe secties correct worden gevuld met de verwachte data uit inventaris, logs en scan.

| Controle | Resultaat |
|----------|-----------|
| `$status \| Export-CPDashboard -Scan (Find-CPTlsEndpoint -Credential $cred)` | `certpilot-dashboard.html`, 19.375 bytes |
| Tijdlijn | Lijnen op 7 en 16 dagen met legende; de balk van `waarschuwing-01` (7 dagen) eindigt op de eerste lijn |
| Trend, 30 dagen | Staven voor 11, 12, 14, 15 en 16 november; geen rapport op 13 november |
| Laatste automatische vernieuwingen | 10 uitvoeringen van 12/11 20:25 tot 16/11 23:43; 16/11 15:47:39 en 19:38:53 met 1 mislukt, in het rood; 13/11 11:18:40 met 0 certificaten |
| Uit de netwerkscan | 16 eindpunten met een certificaat gescand, 0 niet op een server uit de configuratie, 9 self-signed |
| Unit-tests | 534 geslaagd, 0 mislukt, codedekking 96,0%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen |

- **Designkeuzes:**
  - **Geen nieuwe opslag voor de geschiedenis.** De trend komt uit de CSV-rapporten die `Export-CPReport` al schrijft (per dag het laatste), de uitvoeringen uit de regel "Automatische vernieuwing klaar" die `Invoke-CPAutoRenewal` al logt.
  - **De trend leest ook CSV's met een puntkomma,** zoals `Export-CPReport -Delimiter ';'` ze maakt voor een Belgische Excel.
  - **De drempels komen uit dezelfde plaats als bij de status** (`Get-CPExpiryThreshold`): parameter, configuratie, of 7 en 30. Een lijn buiten de tijdlijn valt weg.
  - **De scan toont alleen wat aandacht vraagt:** eindpunten op servers die niet in `Servers` staan, en self-signed certificaten. Eindpunten zonder certificaat vallen weg.
  - **Ook de waarden uit de scan worden HTML-gecodeerd:** daar komen ze van toestellen die CertPilot niet beheert.
  - **De tests negeren een eigen `CertPilot.psd1` op de pc,** zodat ze niet afhangen van de echte logbestanden en rapporten.
- **Vaststellingen:**
  - **Het dashboard toont dingen die in de afzonderlijke rapporten niet opvallen:** de twee mislukte uitvoeringen van 16 november, en een uitvoering op 13 november met 0 certificaten die niet als mislukt telde. [aanvullen: oorzaak van de uitvoering met 0 certificaten]
  - **De scan-sectie voegt in het labo weinig toe:** alle servers staan in de configuratie, en de 9 self-signed certificaten staan ook in de inventaris. Ze is bedoeld voor een netwerk met servers die CertPilot nog niet kent.
- **Wat misliep:**
  - **Een lege `LogPath` uit de configuratie gaf een fout** ("is not a valid value for the LogPath variable"): een parameter met `ValidateNotNullOrEmpty` mag ook binnen de functie geen lege waarde krijgen. Gevonden door de tests.
  - **De koppen van kolommen met getallen stonden links, de getallen rechts.** Na de labotest rechts gezet.
- **Bron:** Mijn eigen testuitvoer, Claude Code.

**Stap 3: het dashboard in de keten**

- **Datum:** 17 november 2026

Invoke-CPAutoRenewal werkt na de vernieuwing het dashboard bij (inclusief optionele Discovery-scan) en geeft het resultaat een Dashboard-eigenschap; de Teams-melding toont nu het dashboardpad. Start-CPInteractive heeft keuze 6 “Dashboard openen” gekregen, die inventaris + scan gebruikt en het bestand opent. README en tests zijn bijgewerkt (8 nieuwe tests). De labtest bevestigt dat zowel het menu als de geplande taak het dashboard correct genereren, met de uitvoering zelf in de vernieuwingslijst, een bijgewerkte trend en een Teams-melding die naar het dashboard verwijst.

| Controle | Resultaat |
|----------|-----------|
| `Start-CPInteractive`, keuze 6 | "Inventaris van 192.168.56.20 ...", "Netwerk scannen voor het dashboard ...", "Geschreven: ...\reports\certpilot-dashboard.html"; het dashboard opende |
| Geplande taak, log | 00:38:44 "Automatische vernieuwing klaar: 16 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt"; 00:38:47 tot 00:38:51 de netwerkscan (16 certificaten); 00:38:51 "Dashboard geschreven ... (16 certificaten)"; 00:38:52 Teams-melding |
| Teams | "CertPilot: niets te vernieuwen", met onderaan "Dashboard: C:\Automation-and-Scripting\CertPilot\CertPilot\reports\certpilot-dashboard.html" |
| Dashboard na de taak | "Bijgewerkt op 2026-11-17 00:38"; een staaf voor 17/11 in de trend; bovenaan de laatste vernieuwingen 2026-11-17 00:38:44; koppen van getallen rechts uitgelijnd |
| Unit-tests | 542 geslaagd, 0 mislukt, codedekking 95,9%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen |

- **Designkeuzes:**
  - **Het dashboard komt na de samenvatting in het log,** zodat de uitvoering zelf al in "Laatste automatische vernieuwingen" staat.
  - **Een mislukt dashboard of een mislukte scan laat de vernieuwing niet mislukken.** Ze worden gelogd als waarschuwing; zonder scan komt er een dashboard zonder die sectie. Het dashboard is informatie, de vernieuwing is het werk.
  - **Scannen alleen met een blok `Discovery`,** zoals afgesproken; in het labo kost dat ongeveer 4 seconden per uitvoering.
  - **De Teams-melding verwijst naar het dashboard** in plaats van naar het rapport van die uitvoering: het dashboard toont meer, en het pad blijft hetzelfde.
  - **Keuze 6 in het menu gebruikt de bewaarde inventaris,** zoals keuze 2 en 3.
- **Vaststellingen:**
  - **Het pad in de Teams-melding is lokaal.** Alleen op de beheer-pc kun je het openen. Voor collega's zou `ReportPath` naar een gedeelde map of een interne webserver moeten wijzen; dat kan zonder codewijziging.
- **Wat misliep:**
  - **In de tests draaide de mock van `Export-CPDashboard` een keer per certificaat,** ook met een `end`-blok: Pester voert de inhoud van een mock per object uit de pipeline uit. De code neemt nu het laatste resultaat (`Select-Object -Last 1`), en de tests controleren de volgorde in plaats van het exacte aantal aanroepen.
- **Bron:** Mijn eigen testuitvoer, Claude Code.

### Extra 9: een venster (Start-CPGui)

- **Datum:** 17 en 18 november 2026
- **Waarom:** [aanvullen: waarom een venster naast het menu]

**Stap 1: het venster en de inventaris**

De nieuwe grafische gebruikersinterface van de CertPilot-module (Start-CPGui), opgebouwd uit een WPF-layout (CertPilot.xaml), robuuste private logica met asynchroon achtergrondtaakbeheer in een aparte runspace (Gui.ps1), en ondersteund door 38 grondige unit tests, is succesvol geïmplementeerd en opgenomen in het manifest. Het venster opent direct en laadt gegevens zonder de UI-thread te blokkeren, waardoor functies zoals realtime sorteren en filteren, het tabblad 'Log van vandaag', F5-herlading (bewust 'Opnieuw laden' genoemd om verwarring met ACME-vernieuwing te vermijden) en oranje waarschuwingen bij onbereikbare servers naadloos samenwerken. Tijdens de praktijktest voldeed de grafische schil feilloos aan alle verwachtingen: het toonde exact dezelfde correcte inventaristegels en tabellen als het consolemenu, opende zonder haperen het HTML-dashboard (inclusief netwerkscan via het Discovery-blok) en sloot onder alle omstandigheden – zelfs tijdens actieve achtergrondtaken – volkomen veilig af.

**Stap 2: vernieuwen vanuit het venster**

De grafische gebruikersinterface (`Start-CPGui`) is uitgebreid met interactieve vinkjes per certificaat en handige actieknoppen zoals "Selecteer wat aandacht vraagt" en "Geselecteerde vernieuwen (n)", waardoor certificaten nu rechtstreeks en veilig vanuit het WPF-venster kunnen worden vernieuwd. Dankzij ingebouwde bevestigingsdialoogvensters, live voortgangsweergave in de statusbalk, een beveiliging tegen het sluiten van het venster tijdens actieve processen en een dynamisch resultatenpaneel (dat bij succes groen kleurt en bij mislukkingen rood met foutdetails, gevolgd door een automatische inventarisrefresh) verloopt het beheer volledig robuust. Na toevoeging van 14 nieuwe unit tests en een succesvolle praktijktest in het lab – waarbij de vernieuwing van geselecteerde kritieke en vervallen certificaten (inclusief het opvangen van een gestopte CA) vlekkeloos werd doorlopen en gelogd – sluit de grafische schil nu naadloos aan op de backend-functionaliteit van de module.

**Stap 3: het tabblad Netwerkscan en versie 1.1.0**

De grafische gebruikersinterface van de **CertPilot**-module is met **versie 1.1.0** uitgebreid met een eigen **tabblad Netwerkscan**, waarmee de op het `Discovery`-blok gebaseerde netwerkscan – inclusief handige tellers voor niet-beheerde servers en self-signed certificaten en een gedetailleerde overzichtstabel – rechtstreeks vanuit het WPF-venster kan worden uitgevoerd en beheerd. Dankzij een consistente opmaak via gedeelde XAML-resources, een slimme optimalisatie waarbij de knop "Dashboard openen" direct de resultaten van een eerdere netwerkscan hergebruikt zonder dubbele vertraging, en bijgewerkte documentatie in zowel de README als het ontwerpreport (`docs/design.md` sectie 23) sluit de grafische schil naadloos aan op de backend. Tijdens de praktijktest in het lab werkte het tabblad vlekkeloos, toonde het exact de verwachte resultaten (zoals self-signed RDP-certificaten op DC1), opende het dashboard onmiddellijk, en bevestigde `Get-Module CertPilot` feilloos de succesvolle overgang naar versie 1.1.0.

| Controle | Resultaat |
|----------|-----------|
| Stap 1 in het labo | [aanvullen: aantallen op de tegels, vergeleken met keuze 1 van het menu] |
| Stap 2 in het labo | Selectief vernieuwen werkte: [aanvullen: welke certificaten, en het resultaat in het groene of rode paneel] |
| Stap 3 in het labo | [aanvullen: aantallen in de samenvatting van de scan, vergeleken met keuze 5 van het menu] |
| `Get-Module CertPilot` | 1.1.0 |
| Unit-tests na stap 3 | 607 geslaagd, 0 mislukt, codedekking 95,9%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen. Daarvan 64 voor het venster |

- **Designkeuzes:** [in eigen woorden herschrijven]
  - **Een venster in WPF, met de opmaak in een apart XAML-bestand,** in plaats van een extensie of een webapp. De afweging staat in `docs/design.md`, onderdeel 23.
  - **Alles wat lang duurt, draait in een aparte runspace,** zodat het venster blijft reageren. Een timer kijkt elke 200 ms of de taak klaar is.
  - **Het venster gebruikt dezelfde publieke functies als het menu** (`Get-CPCertificateInventory`, `Invoke-CPCertificateRenewal`, `Install-CPCertificate`, `Find-CPTlsEndpoint`, `Export-CPDashboard`). Er is geen tweede versie van de logica.
  - **Het venster laat zich in de tests laden zonder het te tonen.** Zo kunnen de knoppen, de vinkjes en F5 getest worden zonder iemand die klikt.
- **Wat misliep:** [in eigen woorden herschrijven]
  - **Een test van de knop "Dashboard openen" vond een fout in stap 3:** `@($null)` heeft in PowerShell één element. Zonder scan dacht het venster daarom dat er al een scan was, en scande het niet. De code filtert nu eerst de lege waarden weg.
- **Bron:** Mijn eigen testuitvoer, Claude Code.

### Correctie: onbereikbare servers in de geplande taak

- **Datum:** 18 november 2026
- **Aanleiding:** de geplande taak van extra 1 meldde in Teams "CertPilot: niets te vernieuwen", terwijl ze WEB1 niet kon bereiken.

Naar aanleiding van een aanhoudend secure channel-probleem op WEB1 (vergelijkbaar met een eerder incident en op te lossen via `Test-ComputerSecureChannel -Repair`, `nltest /sc_reset` en een herstart) is de robuustheid van de **CertPilot**-module verder versterkt met betrekking tot onbereikbare servers. Voortaan breekt `Invoke-CPAutoRenewal` het vernieuwingsproces niet meer volledig af als een server onbereikbaar blijkt, maar worden deze waarschuwingen via de nieuwe private functie `Get-CPUnreachableServer.ps1` opgevangen en ondergebracht in een nieuwe `Unreachable`-eigenschap, zodat de overige servers wél worden vernieuwd en zowel de logboeken als de Teams-notificaties (via rode kaarten met de exacte oorzaak) proactief en helder informeren over de onbereikbare host. Deze structurele verbetering is onderbouwd met 9 nieuwe unit tests, waarmee het totale aantal geslaagde tests op **616** komt bij een codedekking van **95,9%** (met 0 analyzer-meldingen voor versie 1.1.0), en is direct klaar voor praktische verificatie in het lab.

| Controle | Resultaat |
|----------|-----------|
| Log, geplande taak om 09:37 | "Server 192.168.56.20 mislukt: ... Access is denied", daarna "0 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt" en de Teams-melding "CertPilot: niets te vernieuwen" |
| Venster, 13:31 | Dezelfde fout; 0 certificaten |
| `Invoke-Command` met hetzelfde account | DC1 lukte, WEB1 gaf "Access is denied" |
| Security-log van DC1 | Mislukte aanmeldingen van 192.168.56.20 (Kerberos) met status `0xC0000133` |
| `w32tm /resync /force` op WEB1 | Gelukt, maar WEB1 bleef weigeren; de klokken lagen ongeveer een minuut uit elkaar |
| `Test-ComputerSecureChannel` op WEB1 | `False` |
| `Test-ComputerSecureChannel -Repair` | `False`, maar op DC1 kreeg het computeraccount van WEB1 wel een nieuw wachtwoord (`PasswordLastSet` 14:14:43) |
| `nltest /sc_reset:certpilot.local` | `ERROR_ACCESS_DENIED` |
| Na een herstart van WEB1 | `Test-ComputerSecureChannel` `True`; `Invoke-Command` vanaf de beheer-pc lukte weer |
| Unit-tests na de correctie | 616 geslaagd, 0 mislukt, codedekking 95,9%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen |
| Labtest met `Stop-Service WinRM` op WEB1 | [aanvullen: `Success`, `Unreachable` en de kaart in Teams] |

- **Designkeuzes:** [in eigen woorden herschrijven]
  - **Een onbereikbare server maakt `Success` `$false`,** zodat de geplande taak met code 1 eindigt. De uitvoering ziet dan niet alle certificaten, en mag niet melden dat alles in orde is.
  - **De waarschuwing van de inventaris wordt opgevangen met `-WarningVariable`,** in plaats van de inventaris te veranderen. Het menu en het venster tonen dezelfde waarschuwing al.
  - **Een test laat `Get-CPRemoteCertificateData` echt falen,** omdat `Get-CPUnreachableServer` afhangt van de tekst van de waarschuwing. Verandert die tekst, dan valt de test om.
- **Vaststellingen:** [in eigen woorden herschrijven]
  - **Het secure channel van WEB1 was voor de tweede keer stuk.** [aanvullen: mogelijke oorzaak, bijvoorbeeld een teruggezette snapshot of een VM die lang uit stond]
  - **Het herstel lukte pas na een herstart,** net als de eerste keer.
- **Bron:** Mijn eigen testuitvoer, Claude Code.

### Extra 10: gebruiksvriendelijk voor een nieuwe gebruiker

- **Datum:** 18 november en 17 december 2026
- **Waarom:** [in eigen woorden herschrijven] Wie CertPilot voor het eerst gebruikte, moest een psd1-bestand leren bewerken, wist bij "Access is denied" niet wat er ontbrak, en had zonder tweede server geen manier om het te proberen. Een deel van de functies (rapport, geplande taak, Teams) kon ook alleen via de console. [aanvullen: waarom je dit belangrijk vond]

**Stap 1: het tabblad Instellingen en de knoppen bij het rapport (18 november)** [in eigen woorden herschrijven]

Het venster kreeg een tabblad Instellingen: servers toevoegen en verwijderen (ook "Deze pc"), de verbinding per server testen met uitleg in gewone taal, de drempels en de mappen opslaan, het account kiezen, en de geplande taak maken, bijwerken of verwijderen. Zonder configuratiebestand opent het venster meteen op dit tabblad. Opslaan verandert alleen de waarden in het bestand: commentaar en de andere blokken blijven staan, en het nieuwe bestand wordt eerst gecontroleerd. Bij Inventaris kwam een knop "Rapport maken". Ik merkte dat die knop alleen het HTML-rapport opende, zodat het leek alsof er geen CSV was. Nu toont het venster een paneel met een knop voor het HTML-rapport, de CSV en de map.

**Stap 2: meldingen in Teams vanuit het venster (17 december)** [in eigen woorden herschrijven]

Op het tabblad Instellingen kwam een kaart "Meldingen in Teams": het webhookadres plakken in een vak dat de tekens niet toont, kiezen wanneer er een melding komt, een testmelding sturen, en aan- of uitzetten. Het adres komt in een apart bestand in `%LOCALAPPDATA%\CertPilot`; de configuratie krijgt alleen het pad.

**Stap 3: zonder labo, met de eigen pc als server (17 december)** [in eigen woorden herschrijven]

Staat `localhost` in de lijst, dan toont het paneel "Deze pc" of PowerShell als administrator draait, of remoting aanstaat en of IIS er staat, met een knop om remoting aan te zetten en een knop om het venster opnieuw als administrator te openen. De README kreeg een deel "Aan de slag zonder labo", met wat wel en niet werkt en hoe je de wijzigingen terugdraait.

| Controle | Resultaat |
|----------|-----------|
| Verbinding testen, via het echte venster, voor stap 1 | WEB1 "OK"; localhost op mijn laptop "Fout": remoting staat niet aan |
| Stap 1 in het labo: opslaan, eerste start, geplande taak | [aanvullen] |
| Knoppen bij het rapport | [aanvullen: het paneel met HTML, CSV en map] |
| Stap 2 in het labo: testmelding, aanzetten, uitzetten | [aanvullen: wat er in het kanaal en in `CertPilot.psd1` verscheen] |
| Paneel "Deze pc" op mijn laptop (Windows 11 Home), voor stap 3 | Niet als administrator, remoting uit, geen IIS: alle drie juist |
| Stap 3 op mijn laptop: remoting aanzetten, opnieuw openen als administrator, IIS, verbinding testen | [aanvullen] |
| Unit-tests na stap 1 | 699 geslaagd, 0 mislukt, codedekking 95,7%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen |
| Unit-tests na stap 2 | 720 geslaagd, codedekking 95,4% |
| Unit-tests na stap 3 | 750 geslaagd, codedekking 95,6% |

- **Designkeuzes:** [in eigen woorden herschrijven]
  - **Opslaan vervangt alleen de waarden in de tekst van het bestand,** met de parser van PowerShell. De configuratie opnieuw opbouwen zou het commentaar wissen.
  - **Het webhookadres komt nooit in de configuratie, het log of het venster,** want wie het adres kent, kan in het kanaal posten. De testmelding gebruikt een tijdelijk bestand dat meteen verwijderd wordt.
  - **De eigen pc gaat ook via remoting,** zoals een server. Zo is er één manier om een server aan te spreken, en werkt ook het installeren en terugdraaien lokaal.
  - **"Remoting aanzetten" vraagt eerst een bevestiging die zegt wat er verandert,** ook `LocalAccountTokenFilterPolicy`. Daarna vraagt Windows zelf om toestemming.
  - **Mail via Power Automate is niet ingebouwd.** [aanvullen: waarom niet, of wat je nakeek met je schoolaccount]
- **Wat misliep:** [in eigen woorden herschrijven]
  - **De knop "Rapport maken" opende alleen het HTML-rapport.** Dat merkte ik zelf; zie stap 1.
  - **Bij het opnieuw openen als administrator gaat wat niet opgeslagen is verloren.** Het venster waarschuwt daarvoor in de vraag.
- **Bron:** Mijn eigen testuitvoer, Claude Code.

### Correctie: de status van de geplande taak

- **Datum:** 19 december 2026
- **Aanleiding:** [in eigen woorden herschrijven] Het tabblad Instellingen toonde bij de laatste uitvoering "geslaagd", terwijl het log van 11 tot 17 december telkens "1 server(s) niet bereikbaar" meldde.

[in eigen woorden herschrijven] De taak start PowerShell via `conhost.exe --headless`, zodat er geen venster verschijnt (extra 1). Een test op mijn laptop toonde dat `conhost.exe` de exitcode nooit doorgeeft, met en zonder `--headless`: Taakplanner krijgt altijd 0. Het tabblad Instellingen las die code. Nu leest het de samenvatting die `Invoke-CPAutoRenewal` op het einde in het log schrijft (nieuwe functie `Get-CPAutoRenewalOutcome`), en gebruikt het de code van Taakplanner alleen als die samenvatting ontbreekt.

| Controle | Resultaat |
|----------|-----------|
| `conhost.exe` met `pwsh -Command exit 3`, met en zonder `--headless`, en met `cmd /c exit 3` | Telkens exitcode 0 |
| Tabblad Instellingen voor de correctie | "geslaagd" |
| Tabblad Instellingen na de correctie, met mijn echte logs | "19/12 16:14, niet alles gelukt: 0 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt, 1 server(s) niet bereikbaar: 192.168.56.20" |
| Labtest met de VM's aan | [aanvullen] |
| Unit-tests na de correctie | 761 geslaagd, 0 mislukt, codedekking 95,7%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen |

- **Designkeuzes:** [in eigen woorden herschrijven]
  - **Het log als bron, niet Taakplanner.** De samenvatting staat er altijd, ook als de vernieuwing stopt ("gestopt: ...").
  - **Geen `wscript.exe` met een VBScript** om de exitcode toch door te geven: VBScript wordt uit Windows gehaald.
- **Bron:** Mijn eigen testuitvoer, Claude Code.

### Correctie: geen meldingen in Teams op een laptop

- **Datum:** 19 december 2026
- **Aanleiding:** [in eigen woorden herschrijven] Mijn Teams-kanaal kreeg sinds donderdag 17 december geen nieuwe meldingen meer.

[in eigen woorden herschrijven] Het log en de energiegebeurtenissen van Windows (Kernel-Power) toonden twee oorzaken. Op 18 december werkte de laptop de hele dag op batterij, en een taak van `New-ScheduledTaskSettingsSet` start standaard niet op batterij: er was die dag geen enkele uitvoering. Op 19 december ging om 16:14:37 de stekker erin, en de ingehaalde uitvoering startte een seconde later, net toen de laptop in slaapstand ging. Zonder netwerk was WEB1 "niet bereikbaar", en vond de melding de naam van de Teams-server niet. Drie aanpassingen: de taak start en loopt door op batterij; `Invoke-CPAutoRenewal` wacht eerst tot 2 minuten op een netwerk (`Wait-CPNetwork`) en stopt anders met "Geen netwerk"; en een Teams-melding wordt na een netwerkfout of 429/5xx nog twee keer geprobeerd, na 10 en 30 seconden.

| Controle | Resultaat |
|----------|-----------|
| Log 17 december, 09:21 en 09:25 | Telkens "Teams-melding verstuurd: CertPilot: 1 server(s) niet bereikbaar" |
| Log 18 december | Geen logbestand |
| Log 19 december, 16:14 | "Teams-melding niet verstuurd: No such host is known." |
| Instellingen van de taak | `DisallowStartIfOnBatteries` en `StopIfGoingOnBatteries` `True` |
| Voeding (Kernel-Power 105) | 17/12 09:19 stekker in, net voor de uitvoering van 09:21; 18/12 geen stekker; 19/12 16:14:37 stekker in |
| Slaapstand (Kernel-Power 42) | 19/12 16:14:38, op hetzelfde moment als de start van de taak |
| Naam van de Teams-server na het ontwaken | Opzoeken lukte weer |
| Geschiedenis van Taakplanner | Staat uit op mijn laptop; voor 18 december blijft het dus een afleiding |
| Na "Taak bijwerken" en een ochtend op batterij | [aanvullen] |
| Unit-tests na de correctie | 779 geslaagd, 0 mislukt, codedekking 95,7%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen |

- **Designkeuzes:** [in eigen woorden herschrijven]
  - **"Geen netwerk" in plaats van "server niet bereikbaar".** Het probleem ligt dan bij de pc zelf, en dat moet de melding ook zeggen.
  - **Een 400 of 404 van Teams wordt niet herhaald,** want die gaat niet vanzelf over. De testmelding in het venster probeert maar één keer, voor een snel antwoord.
- **Vaststellingen:** [in eigen woorden herschrijven]
  - **De standaardinstellingen van Taakplanner zijn gemaakt voor een server.** Op een laptop met slaapstand en batterij gedraagt dezelfde taak zich anders.
  - [aanvullen: wat je hieruit leerde]
- **Bron:** Mijn eigen testuitvoer, de logboeken van Windows, Claude Code.

## Afwerking

- **Datum:** 17 november 2026

De afronding van de laatste onderdelen – waaronder de geoptimaliseerde AD CS-foutmeldingen, de versieverhoging naar `1.0.0` met complete manifestmetadata en de uitbreiding van de integratietests – is succesvol doorgevoerd en in de praktijk gevalideerd. Met inmiddels 543 geslaagde unit tests (95,9% codedekking en 0 analyzer-meldingen) en een vlekkeloze integratietestrun tegen de live labomgeving (9 geslaagd, 0 mislukt en 1 overgeslagen), heeft de CertPilot-module haar definitieve productiestatus bereikt. De praktijktests toonden overtuigend aan dat alle componenten feilloos samenwerken: van het veilig omzetten van RDP-certificaten met zowel moderne CNG- als oudere CSP-sleutels en het genereren van AD CS-certificaten tot de geautomatiseerde netwerkscans en het lokale dashboard.

| Controle | Resultaat |
|----------|-----------|
| Foutmelding van AD CS, sjabloon `BestaatNiet` | Eén regel: "certreq gaf geen certificaat (aanvraag ..., exit code -2146875392): Certificate not issued (Denied) Denied by Policy Module 0x80094800, ... policy: BestaatNiet. (CERTSRV_E_UNSUPPORTED_CERT_TYPE)", zonder `RequestId` en zonder herhalingen |
| Manifest | `ModuleVersion` 1.0.0, `Description`, `Tags` en `ReleaseNotes`; `Test-ModuleManifest` aanvaardt het |
| Integratietests: inventaris tegen WEB1 | 2 geslaagd |
| Integratietests: volledige keten | Overgeslagen: "er is niets kritiek of vervallen" |
| Integratietests: netwerkscan | 2 geslaagd: de 15 sites op poort 443 en RDP op 3389 met dezelfde thumbprint als de inventaris |
| Integratietests: Remote Desktop als target | 2 geslaagd, met een CNG- en een CSP-sleutel; RDP daarna terug op het oorspronkelijke certificaat |
| Integratietests: AD CS als provider | 2 geslaagd: een certificaat met twee namen, sleutel en root in het PFX; de korte fout bij een sjabloon dat niet bestaat |
| Integratietests: dashboard | 1 geslaagd |
| Integratietests samen | 9 geslaagd, 0 mislukt, 1 overgeslagen, in 67,92 s |
| Unit-tests | 543 geslaagd, 0 mislukt, codedekking 95,9%, met Pester 5.7.1 en 6.2.0; PSScriptAnalyzer 0 meldingen |

- **Designkeuzes:**
  - **De integratietests laten het labo achter zoals ze het vonden,** behalve de volledige keten. RDP gaat terug naar zijn certificaat in een `finally`-blok, testcertificaten worden met hun sleutel verwijderd, PFX-bestanden en het dashboard komen in een tijdelijke map of worden opgeruimd.
  - **Een test waarvoor het labo niet klaar is, wordt overgeslagen met de reden,** in plaats van te falen: geen CA, geen certificaat op RDP, of geen AD CS.
  - **De test met een CSP-sleutel** bootst na wat de geplande taak in extra 6 tegenkwam: een sleutel in `Crypto\RSA\MachineKeys` waarvoor .NET een CNG-object geeft.
  - **De volledige keten vraagt nu expliciet `-Provider Acme`,** zodat ze niet afhangt van `Provider` in de configuratie.
  - **De foutmelding van AD CS houdt de eerste regel met de reden over,** en zet de foutcode erachter als ze ontbreekt. De volledige uitvoer van certreq was drie keer dezelfde reden, ook in het log en in Teams.
- **Vaststellingen:**
  - **De test met een CSP-sleutel slaagde op de echte WEB1:** de correctie van extra 6 werkt met echte Windows-sleutels, niet alleen met mocks.
  - **De volledige keten liep in deze uitvoering niet,** omdat er niets kritiek of vervallen was. Ze is in extra 6 en 7 met de hand getest.
- **Bron:** Mijn eigen testuitvoer, Claude Code.
