#Requires -Version 5.1
#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Bouwt de CertPilot-testomgeving op in IIS.

.DESCRIPTION
    Maakt 15 IIS-testsites aan, verdeeld over alle vervalstatussen: 3 vervallen,
    3 kritiek, 4 waarschuwing en 5 OK. Elke site krijgt een eigen sitemap, een
    self-signed certificaat in LocalMachine\My, een HTTPS-binding met SNI en een
    HTTP-binding op poort 80. Die laatste is voor HTTP-01 (extra 3): de CA haalt
    daar de challenge op. De A-records op DC1 maakt Set-CPLabDnsRecords.ps1.

    Sites die al bestaan worden overgeslagen, dus het script kan veilig opnieuw
    worden uitgevoerd. Mislukt een site, dan wordt het certificaat van die poging
    weer verwijderd. Op het einde toont het een samenvatting en de regels voor
    het hosts-bestand van je pc. Het script is bedoeld voor WEB1 in het labo en
    vereist adminrechten voor IIS en de certificaatstore.

    De vervaldatums zijn relatief ten opzichte van het moment van uitvoeren, dus
    het labo veroudert: elke dag schuiven de certificaten een dag op en kunnen ze
    van status veranderen. Gebruik -Reset voor een demo of een nieuwe testreeks.

.PARAMETER Reset
    Verwijdert eerst de testsites, de certificaten waarvan de FriendlyName begint
    met CertPilot-Lab-, de certificaten die CertPilot voor de testsites bij de
    labo-CA's (CertPilot-Lab-CA van step-ca en CertPilot-Lab-AD-CA van AD CS)
    aanvroeg, en de sitemappen. Bouwt daarna alles opnieuw op.

.PARAMETER DomainSuffix
    Domein dat achter de sitenaam komt om de hostnaam te vormen.
    Standaard: certpilot.local.

.PARAMETER SitesRoot
    Map waarin de sitemappen worden aangemaakt. Moet een volledig lokaal pad zijn
    op een bestaand station, en mag geen stationsroot of bestand zijn. Een ongeldig
    pad wordt geweigerd voor er iets gewijzigd of verwijderd wordt.
    Standaard: C:\inetpub\sites.

.PARAMETER WebServerIP
    Labo-adres van WEB1, gebruikt in de regels voor het hosts-bestand.
    Zonder deze parameter staat er een tijdelijke tekst die je zelf vervangt.

.EXAMPLE
    .\Initialize-CPLab.ps1

    Maakt de testsites aan die nog niet bestaan.

.EXAMPLE
    .\Initialize-CPLab.ps1 -Reset -WhatIf

    Toont wat er verwijderd en aangemaakt zou worden, zonder iets te wijzigen.

.EXAMPLE
    .\Initialize-CPLab.ps1 -WebServerIP 192.0.2.20 -Verbose

    Maakt de testsites aan, toont details en vult het adres in de hosts-regels in.

.EXAMPLE
    .\Initialize-CPLab.ps1 -InformationAction SilentlyContinue | Where-Object Result -eq 'Mislukt'

    Verbergt de meldingen en toont alleen de sites die mislukt zijn.

.OUTPUTS
    PSCustomObject per site, met de eigenschappen Name, HostName, Result en Error.
    Result is Aangemaakt, Overgeslagen, Mislukt of Gesimuleerd. Meldingen gaan via
    de information stream en komen dus niet in de pipeline terecht.

.NOTES
    Het labo veroudert. De vervaldatums zijn relatief ten opzichte van het moment
    waarop de certificaten zijn aangemaakt, dus na twee dagen is kritiek-01 vervallen.
    Voer -Reset uit voor je het project demonstreert of testresultaten vergelijkt.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [switch]$Reset,

    [ValidateNotNullOrEmpty()]
    [string]$DomainSuffix = 'certpilot.local',

    # Wordt gecontroleerd bij het binden, dus voor -Reset ook maar iets verwijdert.
    # De map zelf hoeft nog niet te bestaan: het script maakt ze aan.
    [ValidateScript({
            if ($_ -notmatch '^[A-Za-z]:(\\[^\\/:*?"<>|]+)+\\?$' -or $_ -match '\\\.{1,2}(\\|$)') {
                throw "SitesRoot moet een volledig lokaal pad onder een stationsletter zijn, en niet de root van een station: $_"
            }
            if (-not (Test-Path -LiteralPath $_.Substring(0, 3))) {
                throw "Het station van SitesRoot bestaat niet: $_"
            }
            if (Test-Path -LiteralPath $_ -PathType Leaf) {
                throw "SitesRoot verwijst naar een bestand en niet naar een map: $_"
            }
            $true
        })]
    [string]$SitesRoot = 'C:\inetpub\sites',

    [ipaddress]$WebServerIP
)

$ErrorActionPreference = 'Stop'

# Meldingen standaard tonen, tenzij de gebruiker zelf -InformationAction meegeeft.
if (-not $PSBoundParameters.ContainsKey('InformationAction')) {
    $InformationPreference = 'Continue'
}

$friendlyNamePrefix = 'CertPilot-Lab-'
$certStorePath = 'Cert:\LocalMachine\My'

# Geen exacte drempelwaarden (7 of 30): die schuiven meteen naar een andere status
# omdat de resterende tijd vanaf het aanmaken afneemt.
# Dezelfde 15 namen staan in Set-CPLabDnsRecords.ps1. Pas beide lijsten samen aan.
$sites = @(
    @{ Name = 'vervallen-01';    DaysUntilExpiry = -30 }
    @{ Name = 'vervallen-02';    DaysUntilExpiry = -5 }
    @{ Name = 'vervallen-03';    DaysUntilExpiry = -90 }
    @{ Name = 'kritiek-01';      DaysUntilExpiry = 2 }
    @{ Name = 'kritiek-02';      DaysUntilExpiry = 4 }
    @{ Name = 'kritiek-03';      DaysUntilExpiry = 6 }
    @{ Name = 'waarschuwing-01'; DaysUntilExpiry = 8 }
    @{ Name = 'waarschuwing-02'; DaysUntilExpiry = 14 }
    @{ Name = 'waarschuwing-03'; DaysUntilExpiry = 21 }
    @{ Name = 'waarschuwing-04'; DaysUntilExpiry = 28 }
    @{ Name = 'ok-01';           DaysUntilExpiry = 35 }
    @{ Name = 'ok-02';           DaysUntilExpiry = 60 }
    @{ Name = 'ok-03';           DaysUntilExpiry = 90 }
    @{ Name = 'ok-04';           DaysUntilExpiry = 180 }
    @{ Name = 'ok-05';           DaysUntilExpiry = 365 }
)

if (-not (Get-Service -Name 'W3SVC' -ErrorAction SilentlyContinue)) {
    # Install-WindowsFeature bestaat alleen op Windows Server; op Windows 10 en 11 is IIS een optioneel onderdeel.
    $isServer = (Get-CimInstance -ClassName Win32_OperatingSystem).ProductType -ne 1
    if ($isServer) {
        throw 'IIS is niet geinstalleerd op deze machine. Installeer het met: Install-WindowsFeature Web-Server -IncludeManagementTools'
    }
    throw 'IIS is niet geinstalleerd op deze pc. Installeer het als administrator met: Enable-WindowsOptionalFeature -Online -All -FeatureName IIS-WebServerRole, IIS-WebServer, IIS-ManagementScriptingTools'
}
if (-not (Get-Module -ListAvailable -Name 'IISAdministration')) {
    throw 'De module IISAdministration is niet beschikbaar op deze machine.'
}
Import-Module -Name 'IISAdministration'

# IISAdministration onthoudt zijn toestand per sessie. Zonder reset kan een tweede
# uitvoering in hetzelfde venster verouderde gegevens over de sites zien.
Reset-IISServerManager -Confirm:$false -WhatIf:$false | Out-Null

if ($Reset) {
    $installedSiteNames = @(Get-IISSite | ForEach-Object { $_.Name })
    foreach ($site in $sites) {
        if (($site.Name -in $installedSiteNames) -and
            $PSCmdlet.ShouldProcess($site.Name, 'IIS-site verwijderen')) {
            Remove-IISSite -Name $site.Name -Confirm:$false | Out-Null
            Write-Verbose ('IIS-site {0} is verwijderd.' -f $site.Name)
        }
    }

    # De self-signed certificaten van dit script, en de certificaten die CertPilot
    # voor dezelfde testsites bij een van de labo-CA's aanvroeg. Zo vertrekt een demo na
    # -Reset altijd van dezelfde beginsituatie.
    $labSubjects = @($sites | ForEach-Object { 'CN={0}.{1}' -f $_.Name, $DomainSuffix })
    $labCertificates = @(
        Get-ChildItem -Path $certStorePath |
            Where-Object {
                $_.FriendlyName -like ('{0}*' -f $friendlyNamePrefix) -or
                (($_.Issuer -like '*CertPilot-Lab-CA*' -or $_.Issuer -like '*CertPilot-Lab-AD-CA*') -and $_.Subject -in $labSubjects)
            }
    )
    foreach ($certificate in $labCertificates) {
        if ($PSCmdlet.ShouldProcess(('{0} ({1})' -f $certificate.Subject, $certificate.Thumbprint), 'Certificaat verwijderen')) {
            Remove-Item -LiteralPath $certificate.PSPath -DeleteKey
            Write-Verbose ('Certificaat {0} is verwijderd.' -f $certificate.Thumbprint)
        }
    }

    foreach ($site in $sites) {
        $sitePath = Join-Path -Path $SitesRoot -ChildPath $site.Name
        if ((Test-Path -LiteralPath $sitePath) -and
            $PSCmdlet.ShouldProcess($sitePath, 'Sitemap verwijderen')) {
            Remove-Item -LiteralPath $sitePath -Recurse -Force
            Write-Verbose ('Sitemap {0} is verwijderd.' -f $sitePath)
        }
    }

    Reset-IISServerManager -Confirm:$false -WhatIf:$false | Out-Null
}

# Get-IISSite -Name geeft bij een onbestaande site een waarschuwing, dus filteren
# we op de volledige lijst.
$existingSiteNames = @(Get-IISSite | ForEach-Object { $_.Name })
if ($Reset -and $WhatIfPreference) {
    # Na een echte reset bestaat geen enkele testsite nog.
    $existingSiteNames = @()
}

$results = New-Object -TypeName 'System.Collections.Generic.List[object]'

foreach ($site in $sites) {
    $hostName = '{0}.{1}' -f $site.Name, $DomainSuffix
    $sitePath = Join-Path -Path $SitesRoot -ChildPath $site.Name
    $errorMessage = $null
    $createdCertificate = $null

    try {
        if ($site.Name -in $existingSiteNames) {
            $outcome = 'Overgeslagen'
        }
        elseif ($PSCmdlet.ShouldProcess($hostName, 'Certificaat, sitemap en IIS-site aanmaken')) {
            $notAfter = (Get-Date).AddDays($site.DaysUntilExpiry)
            $notBefore = $notAfter.AddDays(-365)

            $createdCertificate = New-SelfSignedCertificate `
                -DnsName $hostName `
                -NotBefore $notBefore `
                -NotAfter $notAfter `
                -FriendlyName ('{0}{1}' -f $friendlyNamePrefix, $site.Name) `
                -CertStoreLocation $certStorePath
            Write-Verbose ('Certificaat {0} is geldig tot {1}.' -f $createdCertificate.Thumbprint, $notAfter)

            New-Item -Path $sitePath -ItemType Directory -Force | Out-Null
            if (-not (Test-Path -LiteralPath $sitePath -PathType Container)) {
                throw ('Sitemap {0} is niet aangemaakt.' -f $sitePath)
            }
            $indexPath = Join-Path -Path $sitePath -ChildPath 'index.html'
            Set-Content -Path $indexPath -Value ('<h1>{0}</h1>' -f $hostName) -Encoding UTF8
            Write-Verbose ('Sitemap {0} is klaar.' -f $sitePath)

            New-IISSite `
                -Name $site.Name `
                -PhysicalPath $sitePath `
                -BindingInformation ('*:443:{0}' -f $hostName) `
                -Protocol https `
                -CertificateThumbPrint $createdCertificate.Thumbprint `
                -CertStoreLocation $certStorePath `
                -SslFlag Sni | Out-Null

            # Voor HTTP-01: de CA haalt de challenge op via http://<naam>/.well-known/acme-challenge/.
            New-IISSiteBinding -Name $site.Name -BindingInformation ('*:80:{0}' -f $hostName) -Protocol http | Out-Null

            $outcome = 'Aangemaakt'
        }
        else {
            $outcome = 'Gesimuleerd'
        }
    }
    catch {
        $outcome = 'Mislukt'
        $errorMessage = $_.Exception.Message

        # Zonder opruimen krijgt elke nieuwe poging er een wees-certificaat bij.
        if ($createdCertificate) {
            $orphanPath = Join-Path -Path $certStorePath -ChildPath $createdCertificate.Thumbprint
            try {
                Remove-Item -LiteralPath $orphanPath -DeleteKey -Confirm:$false
                Write-Verbose ('Certificaat {0} van de mislukte poging is verwijderd.' -f $createdCertificate.Thumbprint)
            }
            catch {
                $errorMessage = '{0} Certificaat {1} kon niet verwijderd worden: {2}' -f $errorMessage, $createdCertificate.Thumbprint, $_.Exception.Message
            }
        }
    }

    if ($errorMessage) {
        Write-Information ('{0}: {1} ({2})' -f $outcome, $hostName, $errorMessage)
    }
    else {
        Write-Information ('{0}: {1}' -f $outcome, $hostName)
    }

    $results.Add([PSCustomObject]@{
            Name     = $site.Name
            HostName = $hostName
            Result   = $outcome
            Error    = $errorMessage
        })
}

Write-Information ''
Write-Information 'Samenvatting'
$summaryLabels = @('Aangemaakt', 'Overgeslagen', 'Mislukt')
if ($WhatIfPreference) {
    $summaryLabels += 'Gesimuleerd'
}
foreach ($label in $summaryLabels) {
    $count = @($results | Where-Object { $_.Result -eq $label }).Count
    Write-Information ('  {0}: {1}' -f $label, $count)
}

$hostsAddress = if ($WebServerIP) { $WebServerIP.ToString() } else { '<IP-van-WEB1>' }
Write-Information ''
Write-Information 'Regels voor het hosts-bestand van je pc:'
foreach ($result in $results) {
    Write-Information ('{0} {1}' -f $hostsAddress, $result.HostName)
}
Write-Information ''

$results
