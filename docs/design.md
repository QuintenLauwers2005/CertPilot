# Designverslag CertPilot

## Inleiding

CertPilot moet TLS-certificaten op Windows-servers met IIS opsporen, opvolgen en vernieuwen, vanaf één centrale beheer-pc. Voor bijna elk onderdeel bestonden meerdere tools of aanpakken. Dit verslag toont per onderdeel welke alternatieven ik bekeek, welke ik echt testte, wat ik koos en waarom de andere afvielen.

Ook wat mislukte staat erin. Verschillende keuzes kwamen er pas nadat een eerste aanpak in de praktijk faalde.

Elk onderdeel verwijst naar de sectie in het [leerlogboek](leerlogboek.md) waar de test en het resultaat staan.

## Criteria

Ik vergeleek elk onderdeel met dezelfde vijf criteria:

| | Criterium | Waarom |
|--|-----------|--------|
| K1 | **Native in PowerShell:** objecten in plaats van tekst | CertPilot is een PowerShell-module; tekst moet je eerst ontleden, objecten kan je meteen doorgeven in een pipeline |
| K2 | **Testbaar met Pester** | Het project moet testbaar zijn met unittests en CI |
| K3 | **Werkt met Windows PowerShell 5.1 op de servers** | De servers hebben geen PowerShell 7; code die daar draait, moet 5.1 aankunnen |
| K4 | **Externe afhankelijkheden** | Elke extra module, taal of dienst moet geïnstalleerd en onderhouden worden |
| K5 | **Werk om op te zetten** | Wat het labo en de code complexer maakt, kost tijd en geeft meer kans op fouten |

## Overzicht

| # | Onderdeel | Gekozen | Alternatieven | Getest |
|---|-----------|---------|---------------|--------|
| 1 | Virtualisatie | VirtualBox | Hyper-V, Azure | Hyper-V: niet beschikbaar |
| 2 | Certificaatautoriteit | step-ca, en AD CS als tweede CA (onderdeel 21) | Pebble, Let's Encrypt | step-ca en AD CS getest; de andere niet, met reden |
| 3 | Geldigheid van certificaten | 47 dagen | 24 uur, 90 dagen | 24 uur en 47 dagen |
| 4 | ACME-client | Posh-ACME | simple-acme (win-acme), Certbot | Posh-ACME en simple-acme getest; Certbot niet, met reden |
| 5 | Validatiemethode | DNS-01 als standaard, HTTP-01 als keuze | | Beide |
| 6 | TXT-record op Windows DNS | Eigen code via `Invoke-Command` | Plugin `Windows` en plugin `Manual` van Posh-ACME | Alle drie |
| 7 | ACME-stappen aansturen | Bouwstenen van Posh-ACME | `New-PACertificate`, het protocol zelf schrijven | Bouwstenen en `New-PACertificate` |
| 8 | Parallelle uitvoering | `Invoke-Command` met meerdere servers | `ForEach-Object -Parallel` | Beide |
| 9 | IIS aansturen | IISAdministration | WebAdministration | Beide |
| 10 | Certificaat installeren | `CommitChanges`, PFX als bytes | Binding opnieuw maken, PFX kopiëren met `Copy-Item -ToSession` | Gekozen opties; `Copy-Item -ToSession` mislukte in de tests |
| 11 | Architectuur | Aanvragen en installeren apart, met providers (ACME, AD CS) en targets (IIS, RDP) | Alles in één functie | Beide gebouwd en getest |
| 12 | Configuratie | `.psd1` met `Import-PowerShellDataFile` | JSON, alleen parameters | `.psd1` getest |
| 13 | Interactie | Consolemenu, en later een venster (onderdeel 23) | Out-GridView, WinForms | Menu en Out-GridView; WinForms niet, met reden |
| 14 | Rapport | ConvertTo-Html | PSWriteHTML | Beide |
| 15 | Testen en CI | Vaste versies, unittests in CI, integratietests lokaal | Nieuwste versies, alles in CI | Beide pogingen |
| 16 | Bestaande tools | Een eigen centrale tool | simple-acme, Certify The Web, Keyfactor/Venafi/Sectigo | simple-acme getest |
| 17 | Geplande taak | Als de gebruiker, alleen als aangemeld, zonder venster (`conhost --headless`) | `SYSTEM`, een bewaard wachtwoord, een venster in de standaardterminal | Venster, `-WindowStyle Hidden`, `conhost` en `conhost --headless` |
| 18 | Meldingen | Teams Workflows met een webhook | Office 365-connector, e-mail via SMTP of Graph | Teams Workflows; de rest onderzocht |
| 19 | Netwerkdiscovery | De DNS-zone als bron, eerst TCP en dan TLS | Een IP-bereik, een runspace per eindpunt | Alle |
| 20 | Tweede target | Remote Desktop via `Win32_TSGeneralSetting` | | Gebouwd en getest |
| 21 | Tweede CA | AD CS op DC1, eigen CSR met `certreq -submit` | `Get-Certificate`, aanvragen vanaf WEB1, een aparte CA-server | `Get-Certificate` en `certreq -submit` |
| 22 | Dashboard | Eigen HTML, zonder externe bestanden | PSWriteHTML | Beide (onderdeel 14) |
| 23 | Venster | WPF met XAML, dunne laag boven de publieke functies | WinForms, een mooiere console (PwshSpectreConsole), een extensie voor VS Code, een lokale webapp | WPF gebouwd en getest |

De onderdelen 2, 4, 5, 6, 10 en 11 zijn uitgebreid beschreven: daar zat het meeste ontwerpwerk voor het MVP. De onderdelen 17 tot 23 horen bij de extra's. [in eigen woorden herschrijven]

---

## Omgeving

### 1. Virtualisatie

**Probleem:** een labo met een domeincontroller (DC1) en een IIS-server (WEB1), op mijn eigen pc.

**Alternatieven:** VirtualBox, Hyper-V, Azure.

**Test en keuze:** mijn pc draait Windows 11 Home, en daarin bestaat Hyper-V niet. VirtualBox werkt op Windows 11 Home, met een NAT-adapter voor internet en een host-only-adapter voor het labo (192.168.56.0/24). Azure: [aanvullen: waarom niet gekozen].

Een gevolg dat ik later tegenkwam: een VM die in VirtualBox op *saved* bleef staan, kon nadien de vertrouwensrelatie met het domein verliezen (zie onderdeel 15 en het logboek).

**Logboek:** "Keuze voor VirtualBox", "Netwerkopzet", "Probleem: WEB1 weigerde het domeinaccount".

[in eigen woorden herschrijven]

---

## Certificaten aanvragen

### 2. Certificaatautoriteit

**Probleem:** CertPilot moet nieuwe certificaten automatisch kunnen aanvragen. Daarvoor is een CA nodig die een automatiseerbaar protocol spreekt, en die certificaten kan uitgeven voor de interne namen van het labo (`*.certpilot.local`).

**Alternatieven:**

| | step-ca | Pebble | AD CS | Let's Encrypt |
|--|---------|--------|-------|---------------|
| Spreekt ACME | ja | ja | nee, niet zonder extra software | ja |
| Interne namen zoals `.local` | ja | ja | ja | nee: alleen publieke domeinen |
| Bedoeld voor | echte interne CA | alleen testen van ACME-clients | Windows-domein | publieke websites |
| Opzet (K5) | één Docker-container | één Docker-container | een rol op een Windows-server (in het labo op DC1) | geen, maar een publiek domein en publieke DNS nodig |
| Getest | ja (fase A) | nee | ja, later, als tweede CA (extra 7) | nee |

**Waarom ik de andere niet testte voor het MVP:**
- **Let's Encrypt** geeft geen certificaten uit voor `.local`, en de CA moet de DNS-records op het internet kunnen opzoeken. Mijn labo is niet publiek.
- **AD CS** spreekt geen ACME. CertPilot zou dan een tweede, eigen manier van aanvragen nodig hebben. Die bouwde ik later als extra 7: zie onderdeel 21.
- **Pebble** is gemaakt om ACME-clients te testen, niet als echte CA. Ik wilde een CA die zich gedraagt zoals in een echte omgeving.

**Test:** step-ca draait in een Docker-container op de beheer-pc, met een ACME-provisioner. Het root-certificaat is vertrouwd op de pc en op WEB1, gecontroleerd met de SHA-256-vingerafdruk uit de logs. `/health` antwoordt met `ok`.

**Wat ik onderweg tegenkwam:**
- **De CA was alleen bereikbaar via `localhost`.** WEB1 kon de CA niet bereiken op 192.168.56.1:9000; een portproxy en een firewallregel hielpen niet, en de oorzaak in het netwerk van Docker Desktop vond ik niet. Voor CertPilot is dat geen probleem, want alleen de beheer-pc spreekt de CA aan. Voor een client die op elke server draait (onderdeel 16) is het wel een probleem.
- **De container stopte** na een herstart van de pc; sindsdien heeft hij het herstartbeleid `unless-stopped`.
- **Standaard geeft step-ca certificaten van 24 uur uit** (onderdeel 3).
- **Vertrouwen:** de pc en WEB1 vertrouwen alles wat deze CA ondertekent, voor elke naam. Een beleid in step-ca dat alleen `certpilot.local` toelaat, zou dat beperken. [beslissen]

**Keuze:** step-ca. Het is de enige optie die ACME spreekt, interne namen aanvaardt en zich als een echte CA gedraagt, met één container om op te zetten. AD CS kwam er later bij als tweede CA (onderdeel 21); step-ca blijft de standaard. [in eigen woorden herschrijven]

**Logboek:** "Fase A: step-ca opzetten", "Fase C" (bereikbaarheid via 192.168.56.1), "Fase D1" (gestopte container), "Extra 7".

### 3. Geldigheid van certificaten

**Probleem:** de drempels van CertPilot (Kritiek en Waarschuwing) moeten passen bij hoe lang de certificaten geldig zijn.

**Test:** met de standaard van step-ca (24 uur) stond elk nieuw certificaat meteen op Kritiek. simple-acme meldde zelfs een vernieuwingsdatum in het verleden. Ik zette step-ca op 47 dagen (`--x509-default-dur=1128h`), en het eerste certificaat daarna was 47,0 dagen geldig.

**Keuze:** 47 dagen, met drempels 7 en 16 dagen. Het CA/Browser Forum besliste in ballot SC-081 dat publieke certificaten vanaf maart 2029 maximaal 47 dagen geldig zijn. Zo test ik CertPilot tegen de situatie waar elke organisatie naartoe moet. 16 dagen is ongeveer een derde van de geldigheid. [in eigen woorden herschrijven]

**Logboek:** "Fase B" (24 uur), "Fase C" (vernieuwingsdatum in het verleden), "Fase D0", "Fase D2" (47,0 dagen).

### 4. ACME-client

**Probleem:** CertPilot heeft een client nodig die met de CA praat: account, order, challenges, en het certificaat ophalen. De vraag hier is welke client CertPilot **als bouwsteen** gebruikt. De vergelijking met bestaande tools die hetzelfde doen als CertPilot staat bij onderdeel 16.

**Alternatieven:**

| | Posh-ACME | simple-acme (opvolger van win-acme) | Certbot |
|--|-----------|-------------------------------------|---------|
| K1 Native PowerShell | ja: module, geeft objecten terug | nee: `wacs.exe`, uitvoer als tekst | nee: Python-programma |
| K2 Testbaar met Pester | ja: de cmdlets zijn te vervangen door mocks | moeilijk: een extern proces | moeilijk: een extern proces |
| K4 Afhankelijkheden | één PowerShell-module | een programma, met settings.json | Python, vooral voor Linux |
| Stappen afzonderlijk aan te sturen | ja: `New-PAOrder`, `Send-ChallengeAck`, ... | nee: één run, met scripts als haken | beperkt |
| Getest | ja (fase B, D2) | ja (fase C) | nee |

**Waarom ik Certbot niet testte:** het vraagt Python en is vooral voor Linux gemaakt. Het past niet in een PowerShell-module op Windows, en zou niets toevoegen wat de twee geteste clients niet al tonen.

**Test met Posh-ACME (fase B):** een certificaat met de hand aangevraagd bij step-ca, met DNS-01. De eerste twee pogingen mislukten (zie onderdeel 6), daarna lukte het: een certificaat van de Intermediate CA, met een geldige keten.

**Test met simple-acme (fase C):** een certificaat aangevraagd voor `wacs-test.certpilot.local`, met een eigen script dat het TXT-record op DC1 zet. Wat ik zag:
- simple-acme controleert het TXT-record zelf voor de CA dat doet (`PreValidateDns`), en verbergt de waarde in de log;
- het maakt een eigen ACME-account, en bewaart de privésleutel op twee plaatsen;
- winget maakte geen snelkoppeling `wacs`, en de map voor de PEM-bestanden moest al bestaan;
- zonder adminrechten zijn de opties voor IIS en de certificaatstore uitgeschakeld.

**Keuze:** Posh-ACME. Het is een PowerShell-module die objecten teruggeeft, de stappen van ACME zijn afzonderlijk aan te sturen (onderdeel 7), en het is te vervangen door mocks in de tests. Van simple-acme nam ik één idee over: het TXT-record zelf controleren voor de CA dat doet (onderdeel 6). [in eigen woorden herschrijven]

**Logboek:** "Fase B", "Fase C", "Fase D2".

### 5. Validatiemethode

**Probleem:** de CA moet nagaan dat de aanvrager de naam controleert. ACME heeft daar twee gangbare methodes voor.

**Alternatieven:**

| | DNS-01 | HTTP-01 |
|--|--------|---------|
| Bewijs | een TXT-record `_acme-challenge.<naam>` | een bestand op `http://<naam>/.well-known/acme-challenge/` |
| Wat er nodig is | één DNS-server (DC1) die CertPilot kan aanspreken | op **elke** server een binding op poort 80 en een bestand per site |
| Werkt voor | elke server, ook zonder webserver | alleen servers met een webserver op poort 80 |
| Past bij een centrale tool | ja: alles vanaf de beheer-pc, naar één DNS-server | minder: CertPilot moet op elke server iets klaarzetten |
| Kan wildcards | ja | nee |
| Getest | ja (fase B, C, D1, D2, F) | ja (extra 3) |

**Redenering:** CertPilot draait centraal en spreekt de servers aan via remoting. De testsites hebben alleen een HTTPS-binding. Voor HTTP-01 zou CertPilot op elke server een extra binding en een bestand moeten zetten, en daarna weer opruimen. Bij DNS-01 maakt CertPilot één TXT-record op DC1, en dat werkt voor elke server.

**Test:** DNS-01 werkte in elke fase. De container van de CA kon de TXT-records via DC1 opzoeken (fase B). In fase F werden zes certificaten na elkaar uitgegeven met DNS-01.

**Test van HTTP-01 (extra 3):** de CA zoekt namen op via DC1, niet via het hosts-bestand van mijn pc. Elke labosite kreeg daarom een A-record op DC1 en een http-binding op poort 80. Het IIS-log van kritiek-01 toonde daarna twee keer `200` op het bestand van de challenge: eerst van de eigen controle van CertPilot, daarna van step-ca.

**Keuze:** DNS-01 blijft de standaard, want het werkt voor elke server en voor wildcards. HTTP-01 is een keuze (`-Challenge Http01` of `Acme.Challenge`) voor wie geen rechten op de DNS-server heeft; het bestand komt op de server uit de inventaris, en een wildcard wordt overgeslagen. [in eigen woorden herschrijven]

**Logboek:** "Designkeuze: DNS-01 in plaats van HTTP-01", "Fase B", "Fase D1", "Extra 3: HTTP-01 als tweede challenge".

### 6. Het TXT-record maken op Windows DNS

**Probleem:** voor DNS-01 moet CertPilot een TXT-record maken op DC1, wachten tot de CA het kan zien, en het daarna weer verwijderen.

**Alternatieven:**

| | Plugin `Windows` van Posh-ACME | Plugin `Manual` van Posh-ACME | Eigen code via `Invoke-Command` |
|--|---------------------------------|-------------------------------|---------------------------------|
| Werkt automatisch | ja | nee: de gebruiker maakt het record | ja |
| K4 Afhankelijkheden | de module `DnsServer` (RSAT) op de beheer-pc | geen | geen: de cmdlets draaien op DC1 zelf |
| Werkt op Windows 11 Home | **nee**: RSAT bestaat niet voor Home | ja | ja |
| Record controleren voor de CA | nee | nee | ja, zelf geschreven |
| Getest | ja: werkte niet | ja (fase B) | ja (fase D1) |

**Wat er misliep, en wat ik eruit leerde:**
1. **De plugin `Windows`** vraagt de module `DnsServer` op de beheer-pc. Die hoort bij RSAT, en RSAT bestaat niet voor Windows 11 Home.
2. **Met de plugin `Manual` mislukte de eerste poging:** "Timed out waiting 60 seconds for authorizations to become valid". Ik maakte het record in een tweede terminal, waar mijn variabelen niet bestonden; het record werd nooit aangemaakt. De CA controleert maar één keer, en probeert het daarna niet opnieuw.
3. **De tweede poging mislukte bijna:** ik plakte de voorbeeldtekst in plaats van de waarde. `nslookup` toonde dat voor ik de CA liet controleren.

**Keuze:** eigen code, in drie functies:
- `Add-CPDnsTxtRecord` voert `Add-DnsServerResourceRecord` uit op DC1 via `Invoke-Command`. Zo is er geen RSAT nodig op de beheer-pc.
- `Wait-CPDnsTxtRecord` vraagt DC1 of het record er is, voor de CA het controleert. Dat voorkomt de fout van punt 2, en het idee komt van simple-acme.
- `Remove-CPDnsTxtRecord` ruimt op in een `finally`-blok, en gooit zelf geen fout, zodat het opruimen de oorspronkelijke fout nooit verbergt.

De echte test tegen DC1 en een test met een onbereikbare server staan in het logboek. [in eigen woorden herschrijven]

**Logboek:** "Fase B", "Fase C", "Fase D1".

### 7. De stappen van ACME aansturen

**Alternatieven:** `New-PACertificate` (alles in één opdracht, met een plugin), de bouwstenen van Posh-ACME (`New-PAOrder`, `Get-PAAuthorization`, `Get-KeyAuthorization`, `Send-ChallengeAck`, `Submit-OrderFinalize`, `Complete-PAOrder`), of het ACME-protocol zelf schrijven.

**Keuze:** de bouwstenen. Met `New-PACertificate` kan CertPilot tussen de stappen niet zijn eigen DNS-code uitvoeren (onderdeel 6). Het protocol zelf schrijven (ondertekende verzoeken, nonces) zou veel werk zijn zonder meerwaarde. Uit de broncode van Posh-ACME bleek dat `Submit-OrderFinalize` zelf wacht tot de order geldig is, maar niet op de autorisaties; dat wachten doet CertPilot zelf. [in eigen woorden herschrijven]

**Logboek:** "Fase D0", "Fase D2".

---

## Uitrollen

### 9. IIS aansturen

**Alternatieven:** de modules IISAdministration en WebAdministration.

**Test:** dezelfde binding op WEB1 opgevraagd met beide modules. Dezelfde gegevens; WebAdministration was iets sneller (43 tegenover 65 ms voor alle bindings) en geeft de thumbprint al als tekst.

**Keuze:** IISAdministration. Het geeft objecten van `Microsoft.Web.Administration`, dezelfde bibliotheek als `Get-IISServerManager`. Daarmee zet CertPilot alle bindings om in één `CommitChanges` (onderdeel 10). Lezen en schrijven gebeuren zo met hetzelfde soort objecten. [in eigen woorden herschrijven]

**Logboek:** "Designtests", test 9.

### 10. Het certificaat installeren

**Probleem:** het nieuwe certificaat moet met zijn privésleutel op de server komen, elke HTTPS-binding van het oude certificaat moet naar het nieuwe, en de site mag daarbij nooit onbereikbaar of kapot achterblijven.

**Alternatieven en keuzes per deelprobleem:**

| Deelprobleem | Alternatief | Gekozen | Waarom |
|--------------|-------------|---------|--------|
| PFX naar de server | `Copy-Item -ToSession` naar een tijdelijk bestand | De bytes meesturen met `Invoke-Command`, importeren in het geheugen | Zie hieronder |
| Welk PFX | `cert.pfx` | `fullchain.pfx`, met de intermediate in `LocalMachine\CA` | Zonder intermediate kon Windows de keten niet opbouwen (fase B) |
| Wachtwoord van het PFX | het standaardwachtwoord `poshacme` | een willekeurig wachtwoord per aanvraag, in een `SecureString` | `poshacme` is publiek bekend |
| Sleutel op de server | exporteerbaar | niet exporteerbaar | De sleutel kan niet meer van de server gekopieerd worden |
| Binding omzetten | `Remove-IISSiteBinding` en `New-IISSiteBinding` | `ServerManager` en één `CommitChanges` | De binding verdwijnt nooit, ook niet even; een `CommitChanges` gebeurt helemaal of niet |
| Controleren | de configuratie van IIS lezen | een echte TLS-verbinding per binding, met de hostnaam als SNI | Wat telt, is wat `http.sys` aan een browser toont |
| Bij een fout | niets | de bindings terugzetten naar het oude certificaat, en het nieuwe certificaat weer verwijderen als geen binding het nog gebruikt (extra 4) | Het oude certificaat blijft staan, en een mislukte poging laat geen ongebruikt certificaat met sleutel achter |
| Oud certificaat | altijd verwijderen | alleen met `-RemoveOldCertificate`, en alleen als geen binding het nog gebruikt, met `-DeleteKey` | Zonder `-DeleteKey` bleef de privésleutel als los bestand achter |

**Wat er misliep, en wat ik eruit leerde:**
- **`Copy-Item -ToSession`:** de eerste versie kopieerde het PFX naar een tijdelijk bestand op de server. De unittests konden dat niet nabootsen: `-ToSession` is een dynamische parameter van de bestandssysteemprovider, en een mock in Pester kan het type daarvan niet loslaten. Ik stuur het PFX nu als bytes mee, en de server importeert het in het geheugen. Dat bleek ook veiliger: er komt nooit een PFX-bestand met een privésleutel op de schijf van de server.
- **Een fout in `-ArgumentList`:** `-ArgumentList (, $lijst), $x` gaf de server een lijst rond de bytes. Met één binding viel het niet op; de test met twee bindings vond de fout.
- **De controle met TLS** testte ik vooraf in Windows PowerShell 5.1 tegen step-ca; ze las de echte thumbprint.

**Test:** in D3 werd kritiek-02 vervangen; in fase F zes certificaten na een reset, telkens met de binding omgezet en het oude certificaat verwijderd. [aanvullen: kreeg je in de browser geen waarschuwing meer bij een vernieuwde site? Schermafbeelding voor en na]

**Keuze:** zie de tabel. [in eigen woorden herschrijven]

**Logboek:** "Fase B" (keten), "Fase D3", "Fase E en F", "Extra 4: rollback na een mislukte controle".

---

## Opbouw van de tool

### 8. Parallelle uitvoering

**Alternatieven:** `Invoke-Command` met meerdere servers in één aanroep, of `ForEach-Object -Parallel` met per server een eigen `Invoke-Command`. `-Parallel` draait op de beheer-pc in PowerShell 7; de servers merken er niets van, dus het is een echt alternatief.

**Test:** WEB1, DC1 en een server die niet bestaat, drie rondes. Na de eerste ronde waren beide even snel (rond 0,6 seconden), en beide gingen correct om met de onbestaande server. `Invoke-Command` is één opdracht, en elke fout draagt de servernaam in `TargetObject`. `-Parallel` vraagt `$using:`, het scriptblok volledig uitgeschreven, en een eigen `try/catch` per server; in mijn testscript noemde de foutmelding daardoor zelfs de server niet.

**Keuze:** `Invoke-Command` met meerdere servers. `-Parallel` geeft meer controle per server, zoals een eigen time-out, maar CertPilot heeft die niet nodig: een server die faalt, wordt gemeld en gelogd. [in eigen woorden herschrijven]

**Logboek:** "Designtests", test 8.

### 11. Architectuur

**Probleem:** hoe verdeel je inventaris, status, rapport, aanvragen en installeren over functies, zodat de module begrijpelijk, testbaar en uitbreidbaar blijft?

**De keten:** elke stap is een publieke functie, en de uitvoer van de ene is de invoer van de volgende, met een eigen objecttype (`CertPilot.CertificateInventoryItem`, `CertPilot.RenewalResult`, `CertPilot.InstallResult`). Elke functie die de uitvoer van een vorige stap krijgt, controleert of het juiste type binnenkomt.

**Alternatieven voor aanvragen en installeren:**

| | Eén functie (versie D4) | Twee publieke functies (versie E) |
|--|-------------------------|-----------------------------------|
| Gebruik | `... \| Invoke-CPCertificateRenewal` | `... \| Invoke-CPCertificateRenewal \| Install-CPCertificate` |
| Tussendoor kijken | nee | ja: wat is aangevraagd, of eerst `-WhatIf` op de installatie |
| Afspraak voor een doel | één functie die alles doet | twee vaste functies: `Get-CP<Doel>Binding` en `Set-CP<Doel>Binding` |
| Wat een nieuw doel (zoals RDP) moet bevatten | alles: importeren, omzetten, controleren | alleen bindings lezen en zetten |
| Sessies | één per certificaat | één per server |
| Onbereikbare server | elk certificaat probeert apart opnieuw | alle certificaten van die server meteen `Mislukt` |

**Test:** beide versies werkten op WEB1: D4 vernieuwde vier vervallen certificaten, versie E zes certificaten na een reset, en ook met het menu.

**Hoe ik tot de tweede versie kwam:** ik volgde een zelf opgezocht stappenplan dat aanvragen en installeren splitst. Eerst dacht ik dat dat plan van mijn docent kwam; dat was niet zo. Ik hield de nieuwe indeling om de redenen in de tabel, niet omdat het plan het zei.

**Uitbreidbaarheid:** waar een certificaat vandaan komt, staat in `Providers` (`Acme.ps1`, `Adcs.ps1`), en waar het naartoe gaat in `Targets` (`IIS.ps1`, `RDP.ps1`). Bovenaan elk bestand staat de afspraak. De extra's 6 en 7 waren de proef op de som: AD CS kwam erbij zonder dat `Install-CPCertificate` veranderde; voor RDP moest `Install-CPCertificate` alleen leren om meerdere targets na elkaar om te zetten (onderdelen 20 en 21).

**Keuze:** twee publieke functies, met providers en targets. [in eigen woorden herschrijven]

**Logboek:** "Fase D4", "Fase E en F", "Extra 6", "Extra 7".

### 12. Configuratie

**Alternatieven:** een `.psd1`-bestand met `Import-PowerShellDataFile`, een JSON-bestand, of alles als parameters.

**Keuze:** `.psd1`. Het is de standaardvorm voor gegevens in PowerShell, het laat commentaar toe (het voorbeeldbestand legt elke sleutel uit), en `Import-PowerShellDataFile` voert geen code uit: een unittest bevestigt dat een bestand met `(Get-Date)` erin geweigerd wordt. JSON heeft geen commentaar; alleen parameters zou elke aanroep lang maken. Parameters blijven wel voorgaan op de configuratie. JSON testte ik niet; het verschil zit in de eigenschappen hierboven, niet in iets wat een test zou tonen. [in eigen woorden herschrijven]

**Logboek:** "Opbouw in drie delen" (MVP-punt 3), "Stap 1" en "Stap 2" (Servers en LogPath).

### 13. Interactie

**Alternatieven:** een consolemenu, Out-GridView, WinForms.

**Test:** Out-GridView werkte als keuzemenu, met sorteren en filteren. Wat terugkwam was wel een kopie zonder het type van CertPilot, zodat de keten de originele objecten zou moeten terugzoeken.

**Waarom ik WinForms niet testte:** een eigen venster vraagt veel code, is niet te testen met Pester, en heeft dezelfde beperking als Out-GridView: een grafisch bureaublad.

**Keuze:** het consolemenu `Start-CPInteractive`. Het werkt overal, ook zonder grafisch bureaublad, en is volledig getest door `Read-Host` te vervangen door een vaste reeks antwoorden. Out-GridView kan later een extra keuze in het menu worden. Het menu kreeg met de extra's keuze 5 (netwerk scannen) en keuze 6 (dashboard openen). [in eigen woorden herschrijven]

**Later herzien:** na de extra's kwam er toch een venster bij, naast het menu. De bezwaren hierboven bleven gelden, maar bleken op te lossen: zie onderdeel 23. [in eigen woorden herschrijven]

**Logboek:** "Stap 3: het menu", "Designtests", test 13.

### 14. Rapport

**Alternatieven:** ConvertTo-Html met eigen CSS, of de module PSWriteHTML.

**Test:** hetzelfde rapport gemaakt met beide. PSWriteHTML gaf een tabel met zoeken en sorteren, maar het bestand woog 2.723 KB, tegenover 4 KB voor ConvertTo-Html, en de module moest uit de PowerShell Gallery geïnstalleerd worden.

**Keuze:** ConvertTo-Html. Ingebouwd, klein, en het volstaat voor een rapport per uitvoering. Voor het dashboard (onderdeel 22) koos ik later niet PSWriteHTML, maar eigen HTML: om dezelfde redenen, grootte en geen extra module. [in eigen woorden herschrijven]

**Logboek:** "Opbouw in drie delen" (Export-CPReport), "Designtests", test 14.

---

## Kwaliteit

### 15. Testen en CI

**Unittests en integratietests:** de unittests vervangen remoting, IIS, DNS en Posh-ACME door mocks, en draaien overal, ook in CI. Waar het kan, voeren ze de echte scriptblokken uit die op de servers draaien, met nagebootste cmdlets. De integratietests draaien tegen het labo en dragen de tag `Integration`; CI sluit ze uit, want GitHub kan het labo niet bereiken.

**Wat mislukte in CI, en wat ik eruit leerde:**
- **Twee aanroepen met `-EnableExit`:** het voorstel om `./Lab` met een tweede aanroep te controleren, liet de laatste aanroep de exit code bepalen. Een probleem in `./CertPilot` gevolgd door een schone `./Lab` gaf exit code 0. De workflow verzamelt nu alle bevindingen en faalt op het einde.
- **Pester 6:** de workflow installeerde de nieuwste Pester, 6.2.0, terwijl ik lokaal 5.7.1 gebruik. In Pester 6 voert een mock met alleen een filter het echte commando niet meer uit; 28 tests faalden alleen op GitHub. De tests werken nu met beide versies, en de workflow legt de versies vast (Pester 5.7.1, PSScriptAnalyzer 1.25.0).

**Nabootsen zonder het labo:** voor de extra's draaien de unittests tegen een echte TLS-server op localhost (discovery), een nagebootste RDP-server die de aanvraag byte per byte controleert (extra 6), en een nagebootste `certreq.exe` met een test-CA die de CSR echt tekent (extra 7). Een PowerShell-functie met de naam `certreq.exe` gaat voor het programma, zodat het echte scriptblok van de provider draait.

**Wat de labotests vonden dat de unittests niet vonden:** de geplande taak die in Windows Terminal afgebroken werd (onderdeel 17), en de sleutel van een geïmporteerde PFX op een andere plaats dan verwacht (onderdeel 20). Beide gedragingen zitten in Windows zelf, en een mock bootst ze niet na.

**Wat de integratietests vonden dat de unittests niet konden vinden:** een kapotte vertrouwensrelatie tussen WEB1 en het domein ("Access is denied", Status `0xC000018D`). Dat is een probleem van de omgeving, niet van de code.

**Keuze:** vaste versies in CI, unittests bij elke push, integratietests lokaal. [in eigen woorden herschrijven]

**Logboek:** "CI-pipeline met PSScriptAnalyzer en Pester", "./Lab in de CI-pipeline", "CI faalde door Pester 6", "Stap 4", "Probleem: WEB1 weigerde het domeinaccount".

---

## Extra's

Na het MVP bouwde ik acht extra's uit mijn voorstel. Elk extra had zijn eigen keuzes; hieronder de belangrijkste. Een extra telde pas als klaar na een test in het labo. Het venster (onderdeel 23) stond niet in het voorstel en kwam er als laatste bij. [in eigen woorden herschrijven]

### 17. De geplande taak

**Probleem:** certificaten van 47 dagen moeten regelmatig nagekeken worden, zonder dat iemand eraan moet denken. De taak heeft het accountbestand, het ACME-account van Posh-ACME en het vertrouwen in de CA nodig.

**Alternatieven:**

| | Als de gebruiker, alleen als aangemeld | Als `SYSTEM` | Als de gebruiker, ook als niet aangemeld |
|--|-----------------------------------------|--------------|------------------------------------------|
| Accountbestand, Posh-ACME-account en vertrouwen in de CA (`CurrentUser\Root`) | ja: die bestaan voor deze gebruiker | nee: `SYSTEM` kan er niet bij | ja |
| Windows bewaart een wachtwoord | nee | nee | ja |
| Getest | ja | nee, met reden | nee, met reden |

**Wat er misliep:** op 16 november werd de taak telkens na ongeveer 2,7 seconden afgebroken (`0xC000013A`), nog voor de module iets logde. Met tijdelijke testtaken bleek: een taak met een venster wordt op Windows 11 in de standaardterminal (Windows Terminal) geopend en daar gesloten, ook met `-WindowStyle Hidden`. Via `conhost.exe` of `conhost.exe --headless` liep de taak door, maar kwam de exit code van pwsh niet meer door.

| | Venster in de standaardterminal | Standaardterminal op "Windows-consolehost" zetten | `conhost.exe --headless` |
|--|--------------------------------|--------------------------------------------------|--------------------------|
| Taak loopt door | nee | ja | ja |
| Hangt af van een instelling op de pc | ja | ja | nee |
| Venster op het scherm | ja | ja | nee |
| Exit code in Taakplanner | ja | ja | nee: altijd 0 |

**Keuze:** de taak draait als de gebruiker, alleen als die aangemeld is, en start pwsh zonder venster via `conhost.exe --headless`. Dat de exit code wegvalt, vangen het log, het rapport, het dashboard en de Teams-melding op. Later bleek dat het tabblad Instellingen toch "geslaagd" toonde, omdat het de code van Taakplanner las, terwijl WEB1 van 11 tot 17 december onbereikbaar was. Het tabblad leest daarom nu de samenvatting die `Invoke-CPAutoRenewal` op het einde in het log schrijft (`Get-CPAutoRenewalOutcome`), en gebruikt de code van Taakplanner alleen als die samenvatting ontbreekt. Een exe zonder console die de code wel doorgeeft (zoals `wscript.exe` met een VBScript) heb ik niet gekozen: VBScript wordt uit Windows gehaald.

**Nog iets wat misliep, op een laptop:** van 18 tot 19 december kwam er geen melding in Teams. De energiegebeurtenissen van Windows toonden waarom. Op 18 december werkte de laptop de hele dag op batterij, en `New-ScheduledTaskSettingsSet` laat een taak standaard niet starten op batterij. Op 19 december startte de ingehaalde uitvoering op het moment dat de stekker erin ging en de laptop in slaapstand ging: zonder netwerk was WEB1 "niet bereikbaar", en vond de melding de naam van de Teams-server niet. Drie aanpassingen: de taak start en loopt door op batterij; `Invoke-CPAutoRenewal` wacht eerst tot 2 minuten op een netwerk (`Wait-CPNetwork`), en stopt anders met "Geen netwerk" in plaats van een vals "niet bereikbaar"; en `Send-CPTeamsNotification` probeert na een netwerkfout of 429/5xx nog twee keer, na 10 en 30 seconden. Een 400 of 404 wordt niet herhaald, want die gaat niet vanzelf over. [in eigen woorden herschrijven] In een echte omgeving zou een apart serviceaccount met een eigen accountbestand, Posh-ACME-account en vertrouwen in de CA de taak draaien. [in eigen woorden herschrijven]

**Logboek:** "Extra 1: een geplande taak", "Extra 6", stap 3.

### 18. Meldingen

**Probleem:** een taak die 's ochtends draait, moet laten weten wanneer er iets vernieuwd werd of misliep.

**Alternatieven (onderzocht):**

| | Office 365-connector in Teams | Teams Workflows met een webhook | E-mail via SMTP met wachtwoord | E-mail via Microsoft Graph |
|--|-------------------------------|----------------------------------|--------------------------------|----------------------------|
| Beschikbaar | nee: Microsoft schakelde de connectors uit | ja, mijn school laat de sjabloon toe | wordt afgebouwd, en werkt niet met MFA | vraagt een app-registratie bij de school |

**Keuze:** Teams Workflows. Het webhookadres is een geheim: wie het kent, kan in het kanaal posten. Daarom staat het in een bestand buiten de repository, en staat in de configuratie alleen het pad. Het adres komt nooit in het log. Een mislukte melding laat de vernieuwing nooit mislukken. [in eigen woorden herschrijven]

**Logboek:** "Extra 2: meldingen in Teams".

### 19. Netwerkdiscovery

**Probleem:** de inventaris ziet alleen de servers uit `Servers`, via remoting en met een adminaccount. Certificaten op andere toestellen blijven onzichtbaar.

**Alternatieven en test:**

| | IP-bereik scannen | De DNS-zone als bron |
|--|-------------------|----------------------|
| SNI | nee: een IP-adres stuurt geen naam mee | ja: de naam uit de zone gaat mee |
| Sites op WEB1 gevonden | 0: IIS sluit de verbinding zonder naam | alle 15 |
| Account nodig | nee | alleen om de zone te lezen op DC1 |

Ook de snelheid vroeg een keuze. De eerste versie startte een runspace per eindpunt met `ForEach-Object -Parallel`: 508 eindpunten duurden 18,6 s, en een kortere timeout hielp nauwelijks. Nu worden eerst alle TCP-verbindingen tegelijk gestart, en krijgen alleen de open poorten een TLS-handshake: 4,4 s.

**Keuze:** de zone als bron (een IP-bereik kan ook), zonder remoting naar de toestellen zelf, met hoogstens 1024 adressen per scan. Gevonden servers worden niet automatisch toegevoegd aan `Servers`; dat blijft een keuze van de beheerder. [in eigen woorden herschrijven]

**Logboek:** "Extra 5: netwerkdiscovery".

### 20. Een tweede target: Remote Desktop

**Probleem:** RDP toont standaard een self-signed certificaat. Met RDP als target krijgt het een certificaat van de CA, en wordt het op dezelfde manier vernieuwd. Het toont ook of de afspraak voor targets (onderdeel 11) werkt.

**Keuzes:**

| Deelprobleem | Gekozen | Waarom |
|--------------|---------|--------|
| Het certificaat instellen | `Win32_TSGeneralSetting` via CIM | Zo stelt Windows het certificaat van de listener RDP-Tcp in |
| Leesrecht op de sleutel | NETWORK SERVICE krijgt leesrecht, voor het certificaat ingesteld wordt | Zonder dat recht valt RDP terug op zijn eigen certificaat |
| Welke targets omzetten | Standaard alle targets die het oude certificaat gebruiken, `-Target` om te beperken | De beheerder moet niet weten waar een certificaat overal gebruikt wordt |
| Controleren | Eerst de RDP-aanvraag (X.224), dan de TLS-handshake | RDP begint niet meteen met TLS |
| Een fout bij het tweede target | Het eerste target gaat terug naar het oude certificaat | Geen halve toestand |

**Wat er misliep:** de geplande taak vond de sleutel van een geïmporteerde PFX niet. Zo'n sleutel staat in `Crypto\RSA\MachineKeys`, maar .NET geeft er een CNG-object voor terug, en de code zocht in `Crypto\Keys`. De labotest van stap 2 vond dat niet, omdat `New-SelfSignedCertificate` een echte CNG-sleutel maakt. De rollback zette RDP correct terug. Nu worden beide mappen geprobeerd.

**Keuze:** zie de tabel. De afspraak voor targets hield stand: `Targets\RDP.ps1` heeft dezelfde twee functies als `Targets\IIS.ps1`. `Install-CPCertificate` moest wel leren om meerdere targets na elkaar om te zetten en terug te zetten. [in eigen woorden herschrijven]

**Logboek:** "Extra 6: RDP als tweede target".

### 21. Een tweede CA: AD CS

**Probleem:** veel Windows-omgevingen gebruiken AD CS voor interne certificaten. AD CS spreekt geen ACME (onderdeel 2), dus CertPilot heeft een tweede manier van aanvragen nodig.

**Waar de CA staat:** op DC1. Microsoft raadt een CA op een domeincontroller af, maar het labo heeft geen derde server, en een aparte VM zou meer geheugen en opzetwerk vragen.

**Hoe aanvragen:**

| | `Get-Certificate` in `LocalMachine` | `Get-Certificate` in `CurrentUser` | `certreq` vanaf WEB1 via remoting | Eigen CSR, `certreq -submit` op de CA-server |
|--|-------------------------------------|------------------------------------|----------------------------------|---------------------------------------------|
| Resultaat | geweigerd: de aanvraag gebeurt als de computer, zonder recht *Enroll* | geweigerd: de client geeft een computersjabloon niet aan een gebruiker | niet getest: een remote sessie kan het account niet doorgeven aan een derde server (double hop) | `Issued` |
| Getest | ja | ja | nee, met reden | ja |

**Welke CA:** een instelling `Provider` in de configuratie (`Acme` of `Adcs`), met `-Provider` als voorrang. Het alternatief, per certificaat de CA kiezen die het uitgaf, is slimmer maar ingewikkelder.

**Test:** de geplande taak vernieuwde na een lab-reset 6 certificaten met AD CS, zonder fouten. Een aanvraag duurde ongeveer een seconde, tegenover ongeveer 15 seconden met DNS-01. De certificaten zijn 2 jaar geldig (sjabloon `WebServer`).

**Keuze:** de sleutel en de CSR komen van CertPilot zelf, en de CSR wordt op de CA-server ingediend. Zo geeft de provider hetzelfde terug als die voor ACME: een PFX met wachtwoord. `Install-CPCertificate`, de targets, het menu en de taak veranderden niet. [in eigen woorden herschrijven]

**Logboek:** "Extra 7: AD CS als tweede CA".

### 22. Dashboard

**Alternatieven:** PSWriteHTML of eigen HTML (zie onderdeel 14 voor de vergelijking).

**Keuze:** eigen HTML in één bestand, zonder externe bestanden: 12 tot 19 KB, tegenover 2,7 MB met PSWriteHTML, en zonder module om te installeren voor de geplande taak. Sorteren en filteren doet een klein stuk JavaScript. De geschiedenis komt uit wat CertPilot al bewaart: de CSV-rapporten voor de trend, het log voor de laatste uitvoeringen.

**Veiligheid:** een naam in een certificaat kan van iemand anders komen, zeker bij de netwerkscan. Elke waarde wordt HTML-gecodeerd, en een Content-Security-Policy verbiedt alles van buiten. Een test controleert dat `<script>` als tekst verschijnt.

**In de keten:** de geplande taak werkt het dashboard bij na elke uitvoering. Een mislukt dashboard laat de vernieuwing niet mislukken. [in eigen woorden herschrijven]

**Logboek:** "Extra 8: een HTML-dashboard".

### 23. Een venster: Start-CPGui

**Waarom:** het menu werkt, maar toont alles als tekst, en vernieuwen kan alleen voor alles wat aandacht vraagt. Een venster maakt de status in één oogopslag zichtbaar, en laat toe om zelf te kiezen welke certificaten vernieuwd worden. [in eigen woorden herschrijven]

**Alternatieven:**

| Optie | Voor | Tegen |
|-------|------|-------|
| WPF met XAML | Opmaak los van de code, tabel met sorteren en binding, zit in .NET op Windows | Alleen Windows met een bureaublad, STA-thread nodig |
| WinForms | Eenvoudig, ook in .NET | Opmaak in code, minder mooi, geen binding met stijlen |
| Een mooiere console (PwshSpectreConsole) | Werkt overal, makkelijk te testen | Externe module, blijft een console |
| Een extensie voor VS Code | Mooi geïntegreerd | TypeScript in plaats van PowerShell, afhankelijk van een editor |
| Een lokale webapp (bijvoorbeeld Pode) | Werkt in de browser | Een webserver die certificaten vervangt, heeft authenticatie en CSRF-bescherming nodig |

**Keuze:** WPF, met de opmaak in `Gui\CertPilot.xaml` en de code in `Gui\Gui.ps1`. Het venster heeft geen eigen logica voor certificaten: het roept dezelfde publieke functies aan als het menu. [in eigen woorden herschrijven]

**De bezwaren uit onderdeel 13, en hoe ze opgelost zijn:**

- *Niet te testen met Pester.* Wat het venster toont, komt uit kleine functies zonder WPF: de rijen, de tellingen, het filter, de samenvatting van een vernieuwing. Die zijn gewoon te testen. Daarnaast laden de tests de echte XAML zonder het venster te tonen, en klikken ze op de knoppen met `RaiseEvent`. De achtergrondtaak wordt in die tests vervangen door een mock die meteen antwoordt. Wat niet te testen valt, zoals of het venster vloeiend blijft, is getest in het labo.
- *Een grafisch bureaublad.* Dat blijft zo, maar het menu en de geplande taak blijven bestaan voor wie er geen heeft. `Start-CPGui` zegt het duidelijk als het niet op Windows of niet in een STA-thread draait.
- *Veel code.* Dat klopte: bij de afwerking ongeveer 300 regels XAML en 1150 regels PowerShell, waarvan een groot deel help en commentaar, plus 780 regels tests. Het menu is ongeveer 260 regels.

**Op de achtergrond:** de servers bevragen duurt seconden tot minuten. In de thread van het venster zou het venster zolang bevriezen. Daarom loopt elke taak in een eigen runspace met CertPilot geladen, en kijkt een timer van het venster elke 200 ms of ze klaar is. Er loopt telkens maar één taak: de knoppen staan uit zolang ze loopt. Tijdens een vernieuwing kan het venster niet sluiten, zodat er geen certificaat aangevraagd maar niet geïnstalleerd blijft. Een inventaris of een scan mag wel afgebroken worden. [in eigen woorden herschrijven]

**Vaststellingen tijdens het bouwen:**

- Een vinkje in de tabel schrijft rechtstreeks naar het PowerShell-object van de rij (binding `TwoWay`). Omgekeerd ververst de tabel niet vanzelf, omdat een `PSCustomObject` geen wijzigingen meldt; na "Selecteer wat aandacht vraagt" wordt de tabel daarom opnieuw getekend.
- Een bestaande test van de knop "Dashboard openen" vond een fout bij het toevoegen van het tabblad Netwerkscan: `@($null)` heeft in PowerShell één element, zodat het venster dacht dat er al een scan was en niet opnieuw scande. [in eigen woorden herschrijven]

**Test:** in het labo toonde het venster dezelfde tegels en tabel als het menu, en opende het het dashboard met de netwerkscan (stap 1). Selectief vernieuwen vanuit het venster werkte (stap 2). Het tabblad Netwerkscan toonde de verwachte resultaten, en "Dashboard openen" hergebruikte de scan (stap 3).

**Logboek:** Extra 9: een venster (Start-CPGui).

**Later toegevoegd: het tabblad Instellingen.** [in eigen woorden herschrijven] Wie CertPilot voor het eerst gebruikt, moest een psd1-bestand leren bewerken, en wist bij "Access is denied" niet wat er ontbrak. Het tabblad Instellingen lost beide op:

- **Opslaan zonder de rest van het bestand te verliezen.** `Save-CPConfiguration` zoekt met de parser van PowerShell de plaats van elke waarde, en vervangt alleen die tekst. Commentaar en de blokken die het venster niet kent (`Acme`, `Adcs`, `Discovery`, `Notification`) blijven staan. Het alternatief, de configuratie opnieuw opbouwen met een eigen schrijver, zou al het commentaar wissen. Het resultaat gaat eerst naar een tijdelijk bestand en door `Import-CPConfiguration`; pas dan vervangt het het echte bestand.
- **Een eerste start zonder bestand.** Het venster opent dan op Instellingen, en Opslaan maakt een kort bestand met uitleg. Het venster vraagt ook geen account meer in de console: zonder `-Credential` gebruikt het het eigen Windows-account, en een ander account kies je in het venster.
- **Verbinding testen** (`Test-CPServerConnection`) test in volgorde de naam, poort 5985, het aanmelden, de adminrechten en IIS, en stopt bij de eerste fout met een uitleg: `Enable-PSRemoting`, `TrustedHosts` met het juiste commando, een account met adminrechten, of het secure channel. Deze pc (`localhost`) krijgt een eigen uitleg, omdat het daar meestal om PowerShell als administrator gaat.
- **De geplande taak** maakt het venster met `Register-CPScheduledTask`. Het account komt met `Export-Clixml` in `%LOCALAPPDATA%\CertPilot\account.xml`, versleuteld voor de gebruiker.
- **Meldingen in Teams** zet je in het venster aan. Het webhookadres komt in een apart bestand (`%LOCALAPPDATA%\CertPilot\teams-webhook.txt`), en de configuratie krijgt alleen het pad: wie het adres kent, kan in het kanaal posten, en de configuratie kan in een repository belanden. Het adresvak is daarom een wachtwoordvak, en het venster toont het adres nooit opnieuw. "Testmelding sturen" werkt ook voor het opslaan, zodat je een fout adres meteen ziet. Uitzetten haalt het blok `Notification` uit de configuratie; daarvoor kan `Save-CPConfiguration` nu een sleutel verwijderen en een blok schrijven. Mail via Power Automate is nog niet ingebouwd. [aanvullen: of je dit nog doet]
- **Zonder labo** dient de eigen pc als server (`localhost`). Ik koos om ook dan remoting te gebruiken, in plaats van een aparte weg zonder remoting: zo blijft er één manier om een server aan te spreken, en werkt alles wat de servers kunnen (inventaris, installeren, terugdraaien) ook lokaal. De prijs is dat de pc eerst klaar moet zijn. Daarom kijkt het paneel **Deze pc** zonder remoting na wat er ontbreekt (`Get-CPLocalReadiness`: adminrechten, poort 5985, IIS), met een knop per probleem. "Remoting aanzetten" start Windows PowerShell als administrator, omdat `Invoke-Command` standaard het eindpunt van Windows PowerShell 5.1 gebruikt, net zoals op de servers. Het venster vraagt eerst een bevestiging en zegt wat er verandert, ook `LocalAccountTokenFilterPolicy`; de README legt uit hoe je het terugdraait. [in eigen woorden herschrijven]

**Test:** [aanvullen: wat je zag in het labo]

---

## Positionering

### 16. Bestaande tools

**Vraag:** waarom een eigen tool, als er al tools bestaan die certificaten vernieuwen? Hier gaat het om tools die **hetzelfde doen als CertPilot**, niet om bouwstenen (die staan bij onderdeel 4).

| | CertPilot | simple-acme (win-acme) | Certify The Web | Keyfactor, Venafi, Sectigo |
|--|-----------|------------------------|-----------------|----------------------------|
| Waar het draait | één beheer-pc, servers via remoting | op elke server, met een geplande taak | op elke server, met een grafische interface | centraal platform |
| Overzicht over servers heen | ja: inventaris en rapport | nee | [aanvullen uit voorstel] | ja |
| Elke server moet de CA bereiken | nee | ja | ja | [aanvullen uit voorstel] |
| Kost | gratis, eigen code | gratis | [aanvullen uit voorstel] | commercieel |
| Getest | ja | ja (fase C) | nee | nee |

**Test met simple-acme:** zie onderdeel 4. Het belangrijkste verschil met CertPilot is de architectuur: simple-acme draait op elke server, en elke server moet dan de CA kunnen bereiken. In mijn labo lukte dat niet (onderdeel 2), en dat toont precies het nadeel. Met CertPilot spreekt alleen de beheer-pc de CA aan, en er is één overzicht over alle servers.

**Certify The Web en de commerciële platformen** komen uit mijn productvoorstel; ik testte ze niet. [aanvullen: waarom niet, en wat het voorstel erover zegt]

**Positionering:** [in eigen woorden herschrijven]

**Logboek:** "Fase C".

---

## Bronnen

De bronnen staan in de [README](../README.md#bronnen-en-hulpmiddelen). Claude Code werd gebruikt als hulpmiddel bij het schrijven van code, tests en documentatie; per onderdeel staat in het leerlogboek wat ik deed, wat misliep en wat ik eruit leerde.
