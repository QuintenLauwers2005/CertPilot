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
| WEB1 | [invullen] | [invullen] |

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
