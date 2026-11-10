function Invoke-CPCertificateRenewal {
    <#
    .SYNOPSIS
        Vernieuwt de certificaten die bijna of al vervallen zijn, en installeert ze in IIS.

    .DESCRIPTION
        Neemt de objecten van Test-CPCertificateExpiry aan uit de pipeline. Voor elk
        certificaat met de status Waarschuwing, Kritiek of Vervallen:

          1. vraagt het een nieuw certificaat aan bij de ACME-server, met DNS-01 op
             de DNS-server (provider Acme);
          2. installeert het dat op dezelfde server, en zet elke HTTPS-binding van
             het oude certificaat om naar het nieuwe (target IIS).

        De meest dringende certificaten komen eerst. Mislukt een certificaat, dan
        gaat CertPilot verder met het volgende; het resultaat zegt wat er misliep.
        Certificaten met status OK, en certificaten die door geen enkele site
        gebruikt worden, worden overgeslagen.

        De ACME-server, de DNS-zone en de DNS-server komen uit de parameters, of
        anders uit het blok Acme in de configuratie.

    .PARAMETER InputObject
        Een CertPilot.CertificateInventoryItem met een Status, zoals Test-CPCertificateExpiry het teruggeeft.

    .PARAMETER Status
        Welke statussen vernieuwd worden. Standaard Waarschuwing, Kritiek en Vervallen.

    .PARAMETER Credential
        Een account met adminrechten op de servers.

    .PARAMETER DnsCredential
        Een account dat TXT-records mag aanmaken op de DNS-server. Zonder deze
        parameter wordt -Credential gebruikt.

    .PARAMETER DirectoryUrl
        Het adres van de ACME-directory. Anders Acme.DirectoryUrl uit de configuratie.

    .PARAMETER ZoneName
        De DNS-zone voor de TXT-records. Anders Acme.DnsZone uit de configuratie.

    .PARAMETER DnsServer
        De Windows DNS-server voor die zone. Anders Acme.DnsServer uit de configuratie.

    .PARAMETER ConfigurationPath
        Een configuratiebestand. Standaard Config\CertPilot.psd1 in de module, als dat bestaat.

    .PARAMETER RemoveOldCertificate
        Verwijdert het oude certificaat van de server als geen binding het nog gebruikt.

    .EXAMPLE
        Get-CPCertificateInventory -ComputerName 192.168.56.20 -Credential $cred |
            Test-CPCertificateExpiry |
            Invoke-CPCertificateRenewal -Credential $cred -WhatIf

        Toont welke certificaten vernieuwd zouden worden, zonder iets te veranderen.

    .EXAMPLE
        Get-CPCertificateInventory -ComputerName 192.168.56.20 -Credential $cred |
            Test-CPCertificateExpiry |
            Invoke-CPCertificateRenewal -Credential $cred -RemoveOldCertificate

        Vernieuwt alles met status Waarschuwing, Kritiek of Vervallen, en ruimt de oude certificaten op.

    .EXAMPLE
        $inventaris | Test-CPCertificateExpiry | Invoke-CPCertificateRenewal -Credential $cred -Status Vervallen

        Vernieuwt alleen de certificaten die al vervallen zijn.

    .OUTPUTS
        CertPilot.RenewalResult, een per certificaat dat niet OK was.

    .NOTES
        Vereist Posh-ACME op deze pc (Install-Module Posh-ACME -Scope CurrentUser),
        en op de servers PowerShell remoting, adminrechten en IISAdministration.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('CertPilot.RenewalResult')]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject,

        [ValidateSet('Waarschuwing', 'Kritiek', 'Vervallen', 'OK')]
        [string[]]$Status = @('Waarschuwing', 'Kritiek', 'Vervallen'),

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $DnsCredential = [System.Management.Automation.PSCredential]::Empty,

        [ValidatePattern('^https://')]
        [string]$DirectoryUrl,

        [ValidateNotNullOrEmpty()]
        [string]$ZoneName,

        [ValidateNotNullOrEmpty()]
        [string]$DnsServer,

        [ValidateNotNullOrEmpty()]
        [string]$ConfigurationPath,

        [switch]$RemoveOldCertificate
    )

    begin {
        # Ontbrekende instellingen aanvullen uit het blok Acme in de configuratie.
        $settings = @{ DirectoryUrl = $DirectoryUrl; ZoneName = $ZoneName; DnsServer = $DnsServer }
        if (-not ($DirectoryUrl -and $ZoneName -and $DnsServer)) {
            $configuration = $null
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
                if (-not $settings.DirectoryUrl) { $settings.DirectoryUrl = $configuration.Acme.DirectoryUrl }
                if (-not $settings.ZoneName) { $settings.ZoneName = $configuration.Acme.DnsZone }
                if (-not $settings.DnsServer) { $settings.DnsServer = $configuration.Acme.DnsServer }
            }
        }
        $missing = @(
            if (-not $settings.DirectoryUrl) { '-DirectoryUrl (Acme.DirectoryUrl)' }
            if (-not $settings.ZoneName) { '-ZoneName (Acme.DnsZone)' }
            if (-not $settings.DnsServer) { '-DnsServer (Acme.DnsServer)' }
        )
        if ($missing) {
            throw ('Er ontbreken instellingen om te vernieuwen: {0}. Geef ze op als parameter of zet ze in het blok Acme van de configuratie.' -f ($missing -join ', '))
        }

        # Hetzelfde account voor DNS als voor de servers, tenzij er een apart is opgegeven.
        if ($DnsCredential -eq [System.Management.Automation.PSCredential]::Empty) {
            $DnsCredential = $Credential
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
            Write-CPLog -Message ('Vernieuwing gestart voor {0} certificaat/certificaten' -f $sorted.Count)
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
            if (-not $PSCmdlet.ShouldProcess($target, 'Certificaat vernieuwen')) {
                $result.Result = 'Gesimuleerd'
                $results.Add($result)
                continue
            }

            try {
                # -Confirm:$false: de gebruiker bevestigde hierboven al; niet opnieuw vragen per stap.
                $requestParameters = @{
                    DnsName       = $names
                    DirectoryUrl  = $settings.DirectoryUrl
                    ZoneName      = $settings.ZoneName
                    DnsServer     = $settings.DnsServer
                    DnsCredential = $DnsCredential
                    Confirm       = $false
                }
                $newCertificate = Request-CPAcmeCertificate @requestParameters

                $installParameters = @{
                    ComputerName         = $item.ComputerName
                    Certificate          = $newCertificate
                    OldThumbprint        = $item.Thumbprint
                    Credential           = $Credential
                    RemoveOldCertificate = $RemoveOldCertificate
                    Confirm              = $false
                }
                $installation = Install-CPIisCertificate @installParameters

                $result.NewThumbprint = $newCertificate.Thumbprint
                $result.NewNotAfter = $newCertificate.NotAfter
                $result.Result = 'Vernieuwd'
                $result.Message = '{0} binding(s) omgezet{1}' -f @($installation.Bindings).Count, $(if ($installation.OldCertificateRemoved) { ', oud certificaat verwijderd' })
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
            $summary = @(foreach ($outcome in 'Vernieuwd', 'Mislukt', 'Overgeslagen', 'Gesimuleerd') {
                    $count = @($results | Where-Object { $_.Result -eq $outcome }).Count
                    if ($count -gt 0) { '{0} {1}' -f $count, $outcome }
                }) -join ', '
            Write-CPLog -Message ('Vernieuwing klaar: {0}' -f $summary)
        }
        foreach ($result in $results) {
            $result
        }
    }
}
