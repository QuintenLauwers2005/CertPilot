function Invoke-CPCertificateRenewal {
    <#
    .SYNOPSIS
        Vraagt nieuwe certificaten aan voor de certificaten die bijna of al vervallen zijn.

    .DESCRIPTION
        Neemt de objecten van Test-CPCertificateExpiry aan uit de pipeline. Voor elk
        certificaat met de status Waarschuwing, Kritiek of Vervallen vraagt het een
        nieuw certificaat aan, met dezelfde namen, bij een van twee providers:

          Acme  een ACME-server zoals step-ca. De CA controleert de namen met DNS-01
                (een TXT-record op de DNS-server) of met HTTP-01 (een bestand op de
                webserver waar het certificaat staat).
          Adcs  een AD CS-CA (Active Directory Certificate Services). Er is geen
                challenge: het account moet het recht Enroll hebben op het sjabloon.

        Installeren doet deze functie niet: stuur het resultaat door naar
        Install-CPCertificate. Zo kan je eerst bekijken wat er aangevraagd is.

        De meest dringende certificaten komen eerst. Mislukt een certificaat, dan
        gaat CertPilot verder met het volgende; het resultaat zegt wat er misliep.
        Certificaten met status OK, en certificaten die door geen enkele site
        gebruikt worden, worden overgeslagen.

        De provider komt uit -Provider, anders uit Provider in de configuratie, en
        anders is het Acme. De ACME-server, de challenge, de DNS-zone en de DNS-server
        komen uit de parameters, of anders uit het blok Acme in de configuratie;
        zonder keuze is de challenge Dns01. Voor Adcs komen de CA, het sjabloon en de
        CA-server uit -CertificationAuthority en het blok Adcs.

    .PARAMETER InputObject
        Een CertPilot.CertificateInventoryItem met een Status, zoals Test-CPCertificateExpiry het teruggeeft.

    .PARAMETER Status
        Welke statussen vernieuwd worden. Standaard Waarschuwing, Kritiek en Vervallen.

    .PARAMETER Provider
        Acme of Adcs. Anders Provider uit de configuratie, en anders Acme.

    .PARAMETER CertificationAuthority
        Voor Adcs: de CA als <server>\<naam van de CA>. Anders
        Adcs.CertificationAuthority uit de configuratie.

    .PARAMETER Credential
        Voor DNS-01 een account dat TXT-records mag aanmaken op de DNS-server; voor
        HTTP-01 een account met adminrechten op de webservers; voor Adcs een account
        met het recht Enroll op het sjabloon en toegang tot de CA-server. In het labo is dat
        dezelfde domeinbeheerder als voor de servers; in een echte omgeving bij
        voorkeur een apart account met alleen de nodige rechten.

    .PARAMETER Challenge
        Dns01 of Http01. Anders Acme.Challenge uit de configuratie, en anders Dns01.
        Met Http01 is de webserver de server uit de inventaris; elke site heeft dan
        een http-binding op poort 80 nodig. Certificaten met een wildcardnaam worden
        dan overgeslagen.

    .PARAMETER DirectoryUrl
        Het adres van de ACME-directory. Anders Acme.DirectoryUrl uit de configuratie.

    .PARAMETER ZoneName
        Voor DNS-01: de DNS-zone voor de TXT-records. Anders Acme.DnsZone uit de configuratie.

    .PARAMETER DnsServer
        Voor DNS-01: de Windows DNS-server voor die zone. Anders Acme.DnsServer uit de configuratie.

    .PARAMETER ConfigurationPath
        Een configuratiebestand. Standaard Config\CertPilot.psd1 in de module, als dat bestaat.

    .EXAMPLE
        Get-CPCertificateInventory -ComputerName 192.168.56.20 -Credential $cred |
            Test-CPCertificateExpiry |
            Invoke-CPCertificateRenewal -Credential $cred -WhatIf

        Toont welke certificaten aangevraagd zouden worden, zonder iets te veranderen.

    .EXAMPLE
        Get-CPCertificateInventory -ComputerName 192.168.56.20 -Credential $cred |
            Test-CPCertificateExpiry |
            Where-Object Status -in 'Kritiek', 'Vervallen' |
            Invoke-CPCertificateRenewal -Credential $cred |
            Install-CPCertificate -Credential $cred -RemoveOldCertificate

        De volledige keten: aanvragen en meteen installeren.

    .EXAMPLE
        $inventaris | Test-CPCertificateExpiry |             Invoke-CPCertificateRenewal -Credential $cred -Status Vervallen

        Vraagt alleen nieuwe certificaten aan voor de certificaten die al vervallen zijn.

    .EXAMPLE
        $status | Invoke-CPCertificateRenewal -Credential $cred -Challenge Http01

        Vraagt aan met HTTP-01: de CA haalt een bestand op van elke webserver, en de
        DNS-server blijft onaangeroerd.

    .EXAMPLE
        $status | Invoke-CPCertificateRenewal -Credential $cred -Provider Adcs

        Vraagt aan bij de AD CS-CA uit het blok Adcs van de configuratie.

    .OUTPUTS
        CertPilot.RenewalResult, een per certificaat dat niet OK was. Bij resultaat
        Aangevraagd zit het nieuwe certificaat in de eigenschap Certificate.

    .NOTES
        Acme vereist Posh-ACME op deze pc (Install-Module Posh-ACME -Scope CurrentUser).
        Adcs vereist PowerShell remoting naar de CA-server.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('CertPilot.RenewalResult')]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject,

        [ValidateSet('Waarschuwing', 'Kritiek', 'Vervallen', 'OK')]
        [string[]]$Status = @('Waarschuwing', 'Kritiek', 'Vervallen'),

        [Alias('DnsCredential')]
        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty,

        [ValidateSet('Acme', 'Adcs')]
        [string]$Provider,

        [ValidatePattern('^[^\\]+\\[^\\]+$')]
        [string]$CertificationAuthority,

        [ValidateSet('Dns01', 'Http01')]
        [string]$Challenge,

        [ValidatePattern('^https://')]
        [string]$DirectoryUrl,

        [ValidateNotNullOrEmpty()]
        [string]$ZoneName,

        [ValidateNotNullOrEmpty()]
        [string]$DnsServer,

        [ValidateNotNullOrEmpty()]
        [string]$ConfigurationPath
    )

    begin {
        # Ontbrekende instellingen aanvullen uit de configuratie. Zonder -Provider is
        # de configuratie altijd nodig, want daar staat welke provider het is.
        $settings = @{ Challenge = $Challenge; DirectoryUrl = $DirectoryUrl; ZoneName = $ZoneName; DnsServer = $DnsServer }
        $complete = $DirectoryUrl -and $Challenge -and ($Challenge -eq 'Http01' -or ($ZoneName -and $DnsServer))
        $configuration = $null
        if (-not $Provider -or $Provider -eq 'Adcs' -or -not $complete) {
            if ($PSBoundParameters.ContainsKey('ConfigurationPath')) {
                $configuration = Import-CPConfiguration -Path $ConfigurationPath
            }
            else {
                $defaultPath = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Config\CertPilot.psd1'
                if (Test-Path -LiteralPath $defaultPath -PathType Leaf) {
                    $configuration = Import-CPConfiguration -Path $defaultPath
                }
            }
            if ($configuration -and $configuration.Acme) {
                if (-not $settings.Challenge) { $settings.Challenge = $configuration.Acme.Challenge }
                if (-not $settings.DirectoryUrl) { $settings.DirectoryUrl = $configuration.Acme.DirectoryUrl }
                if (-not $settings.ZoneName) { $settings.ZoneName = $configuration.Acme.DnsZone }
                if (-not $settings.DnsServer) { $settings.DnsServer = $configuration.Acme.DnsServer }
            }
        }

        $providerName = if ($Provider) { $Provider } elseif ($configuration -and $configuration.Provider) { $configuration.Provider } else { 'Acme' }
        if ($providerName -eq 'Adcs') {
            $adcs = @{ CertificationAuthority = $CertificationAuthority }
            if ($configuration -and $configuration.Adcs) {
                if (-not $adcs.CertificationAuthority) { $adcs.CertificationAuthority = $configuration.Adcs.CertificationAuthority }
                # Sjabloon en server uit de configuratie horen alleen bij de CA uit de configuratie.
                if ($adcs.CertificationAuthority -eq $configuration.Adcs.CertificationAuthority) {
                    $adcs.Template = $configuration.Adcs.Template
                    $adcs.Server = $configuration.Adcs.Server
                }
            }
            if (-not $adcs.CertificationAuthority) {
                throw 'Er ontbreken instellingen om te vernieuwen met Adcs: -CertificationAuthority (Adcs.CertificationAuthority). Geef ze op als parameter of zet ze in het blok Adcs van de configuratie.'
            }
        }
        else {
            if (-not $settings.Challenge) {
                $settings.Challenge = 'Dns01'
            }
            $missing = @(
                if (-not $settings.DirectoryUrl) { '-DirectoryUrl (Acme.DirectoryUrl)' }
                if ($settings.Challenge -eq 'Dns01') {
                    if (-not $settings.ZoneName) { '-ZoneName (Acme.DnsZone)' }
                    if (-not $settings.DnsServer) { '-DnsServer (Acme.DnsServer)' }
                }
            )
            if ($missing) {
                throw ('Er ontbreken instellingen om te vernieuwen met {0}: {1}. Geef ze op als parameter of zet ze in het blok Acme van de configuratie.' -f $settings.Challenge, ($missing -join ', '))
            }
        }

        $items = New-Object -TypeName 'System.Collections.Generic.List[object]'
    }

    process {
        if (-not (Test-CPInventoryItem -InputObject $InputObject)) {
            return
        }
        if (-not $InputObject.PSObject.Properties['Status']) {
            throw ('Het certificaat {0} op {1} heeft geen Status. Stuur de inventaris eerst door Test-CPCertificateExpiry.' -f $InputObject.Thumbprint, $InputObject.ComputerName)
        }
        if ($InputObject.Status -in $Status) {
            $items.Add($InputObject)
        }
        else {
            Write-Verbose ('{0} op {1}: status {2}, niets te doen.' -f $InputObject.Subject, $InputObject.ComputerName, $InputObject.Status)
        }
    }

    end {
        $results = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $sorted = @($items | Sort-Object -Property DaysRemaining, ComputerName, Subject)
        if ($sorted.Count -gt 0) {
            Write-CPLog -Message ('Aanvraag gestart voor {0} certificaat/certificaten' -f $sorted.Count)
        }

        foreach ($item in $sorted) {
            $sites = [string[]]@($item.Sites)
            $result = [PSCustomObject]@{
                PSTypeName    = 'CertPilot.RenewalResult'
                ComputerName  = $item.ComputerName
                Subject       = $item.Subject
                Sites         = $sites
                OldStatus     = $item.Status
                OldThumbprint = $item.Thumbprint
                NewThumbprint = $null
                NewNotAfter   = $null
                Certificate   = $null
                Result        = $null
                Message       = $null
            }

            # Namen: de DNS-namen van het oude certificaat, anders de CN uit het Subject.
            $names = @($item.DnsNames | Where-Object { $_ })
            if ($names.Count -eq 0 -and $item.Subject -match 'CN=([^,]+)') {
                $names = @($Matches[1].Trim())
            }

            $skipReason = $null
            if ($sites.Count -eq 0) {
                $skipReason = 'geen enkele site gebruikt dit certificaat'
            }
            elseif ($names.Count -eq 0) {
                $skipReason = 'geen DNS-naam gevonden in het certificaat'
            }
            elseif ($providerName -eq 'Adcs') {
                # Geen challenge: de CA controleert de namen niet, alleen het recht Enroll.
                $skipReason = $null
            }
            elseif ($settings.Challenge -eq 'Http01') {
                $wildcards = @($names | Where-Object { $_.StartsWith('*.') })
                if ($wildcards) {
                    $skipReason = 'HTTP-01 kan geen wildcard aanvragen ({0})' -f ($wildcards -join ', ')
                }
            }
            else {
                $outsideZone = @(foreach ($name in $names) {
                        try { $null = Get-CPDnsNodeName -RecordName $name -ZoneName $settings.ZoneName } catch { $name }
                    })
                if ($outsideZone) {
                    $skipReason = '{0} valt niet onder de zone {1}' -f ($outsideZone -join ', '), $settings.ZoneName
                }
            }
            if ($skipReason) {
                $result.Result = 'Overgeslagen'
                $result.Message = $skipReason
                Write-CPLog -Level Info -Message ('{0} op {1} overgeslagen: {2}' -f $item.Subject, $item.ComputerName, $skipReason)
                $results.Add($result)
                continue
            }

            $target = '{0} op {1} ({2}, {3} dagen)' -f ($names -join ', '), $item.ComputerName, $item.Status, $item.DaysRemaining
            if (-not $PSCmdlet.ShouldProcess($target, 'Nieuw certificaat aanvragen')) {
                $result.Result = 'Gesimuleerd'
                $results.Add($result)
                continue
            }

            try {
                if ($providerName -eq 'Adcs') {
                    $adcsParameters = @{
                        DnsName                = $names
                        CertificationAuthority = $adcs.CertificationAuthority
                        Credential             = $Credential
                        Confirm                = $false
                    }
                    if ($adcs.Template) { $adcsParameters.Template = $adcs.Template }
                    if ($adcs.Server) { $adcsParameters.Server = $adcs.Server }
                    $newCertificate = Request-CPAdcsCertificate @adcsParameters
                }
                else {
                    # -Confirm:$false: de gebruiker bevestigde hierboven al; niet opnieuw vragen per stap.
                    $requestParameters = @{
                        DnsName      = $names
                        DirectoryUrl = $settings.DirectoryUrl
                        Challenge    = $settings.Challenge
                        Credential   = $Credential
                        Confirm      = $false
                    }
                    if ($settings.Challenge -eq 'Dns01') {
                        $requestParameters.ZoneName = $settings.ZoneName
                        $requestParameters.DnsServer = $settings.DnsServer
                    }
                    else {
                        # HTTP-01: het bestand komt op de server waar het certificaat nu staat.
                        $requestParameters.WebServer = $item.ComputerName
                    }
                    $newCertificate = Request-CPAcmeCertificate @requestParameters
                }

                $result.Certificate = $newCertificate
                $result.NewThumbprint = $newCertificate.Thumbprint
                $result.NewNotAfter = $newCertificate.NotAfter
                $result.Result = 'Aangevraagd'
                $result.Message = 'klaar om te installeren met Install-CPCertificate'
            }
            catch {
                # Verder met het volgende certificaat; de fout staat in het resultaat en in het log.
                $result.Result = 'Mislukt'
                $result.Message = $_.Exception.Message
                Write-Warning ('{0}: {1}' -f $target, $_.Exception.Message)
            }
            $results.Add($result)
        }

        if ($sorted.Count -gt 0) {
            # Vaste volgorde, zodat de samenvatting altijd hetzelfde leest.
            $summary = @(foreach ($outcome in 'Aangevraagd', 'Mislukt', 'Overgeslagen', 'Gesimuleerd') {
                    $count = @($results | Where-Object { $_.Result -eq $outcome }).Count
                    if ($count -gt 0) { '{0} {1}' -f $count, $outcome }
                }) -join ', '
            Write-CPLog -Message ('Aanvraag klaar: {0}' -f $summary)
        }
        foreach ($result in $results) {
            $result
        }
    }
}
