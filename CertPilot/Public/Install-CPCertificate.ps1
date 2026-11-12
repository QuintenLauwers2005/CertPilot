function Install-CPCertificate {
    <#
    .SYNOPSIS
        Installeert vernieuwde certificaten op hun server en zet de bindings om.

    .DESCRIPTION
        Neemt de uitvoer van Invoke-CPCertificateRenewal aan uit de pipeline. Voor
        elk certificaat met resultaat Aangevraagd, op de server waar het oude staat:

          1. het nieuwe certificaat importeren, met de tussenliggende CA;
          2. elke binding van het oude certificaat omzetten naar het nieuwe;
          3. controleren of de server het nieuwe certificaat echt aanbiedt, met
             een TLS-verbinding per binding. Klopt dat niet, dan volgt een rollback:
             de bindings gaan terug naar het oude certificaat, en het nieuwe
             certificaat wordt weer verwijderd als geen binding het gebruikt.
             Dat laatste gebeurt ook als het omzetten zelf mislukt;
          4. met -RemoveOldCertificate het oude certificaat verwijderen, maar alleen
             als geen enkele binding het nog gebruikt.

        Het oude certificaat blijft dus staan als er iets misgaat. Mislukt een
        certificaat, dan gaat CertPilot verder met het volgende.

        Per server wordt een sessie geopend, hoeveel certificaten er ook zijn.

    .PARAMETER InputObject
        Een CertPilot.RenewalResult van Invoke-CPCertificateRenewal.

    .PARAMETER Credential
        Een account met adminrechten op de servers.

    .PARAMETER Target
        Het soort doel. Voorlopig alleen IIS. Een nieuw doel is een bestand in
        Targets met de functies Get-CP<Doel>Binding en Set-CP<Doel>Binding.

    .PARAMETER RemoveOldCertificate
        Verwijdert het oude certificaat als geen binding het nog gebruikt.

    .EXAMPLE
        Get-CPCertificateInventory -ComputerName 192.168.56.20 -Credential $cred |
            Test-CPCertificateExpiry |
            Where-Object Status -in 'Kritiek', 'Vervallen' |
            Invoke-CPCertificateRenewal -Credential $cred |
            Install-CPCertificate -Credential $cred -RemoveOldCertificate

        De volledige keten: inventaris, status, aanvragen en installeren.

    .EXAMPLE
        $nieuw = $status | Invoke-CPCertificateRenewal -Credential $cred
        $nieuw | Install-CPCertificate -Credential $cred -WhatIf

        Vraagt eerst aan, en toont dan wat de installatie zou doen, zonder iets te veranderen.

    .EXAMPLE
        $nieuw | Install-CPCertificate -Credential $cred | Where-Object Result -ne 'Geinstalleerd'

        Toont alleen de certificaten waarbij iets misging.

    .OUTPUTS
        CertPilot.InstallResult, een per aangevraagd certificaat.

    .NOTES
        Vereist op de servers PowerShell remoting, adminrechten en IISAdministration.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('CertPilot.InstallResult')]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty,

        [ValidateSet('IIS')]
        [string]$Target = 'IIS',

        [switch]$RemoveOldCertificate
    )

    begin {
        $getBinding = 'Get-CP{0}Binding' -f $Target
        $setBinding = 'Set-CP{0}Binding' -f $Target
        $items = New-Object -TypeName 'System.Collections.Generic.List[object]'
    }

    process {
        $typeNames = @($InputObject.PSObject.TypeNames)
        if ($typeNames -notcontains 'CertPilot.RenewalResult' -and $typeNames -notcontains 'Deserialized.CertPilot.RenewalResult') {
            Write-Error -Message ('Invoer van het type {0} wordt overgeslagen. Verwacht een CertPilot.RenewalResult van Invoke-CPCertificateRenewal.' -f $typeNames[0]) `
                -Category InvalidArgument -TargetObject $InputObject
            return
        }
        if ($InputObject.Result -ne 'Aangevraagd' -or -not $InputObject.Certificate) {
            Write-Verbose ('{0} op {1}: resultaat {2}, niets te installeren.' -f $InputObject.Subject, $InputObject.ComputerName, $InputObject.Result)
            return
        }
        $items.Add($InputObject)
    }

    end {
        $sessionParameters = @{ ErrorAction = 'Stop' }
        if ($Credential -ne [System.Management.Automation.PSCredential]::Empty) {
            $sessionParameters.Credential = $Credential
        }

        foreach ($group in ($items | Group-Object -Property ComputerName)) {
            $computerName = $group.Name
            $session = $null
            $sessionError = $null

            try {
                foreach ($item in $group.Group) {
                    $certificate = $item.Certificate
                    $result = [PSCustomObject]@{
                        PSTypeName            = 'CertPilot.InstallResult'
                        ComputerName          = $computerName
                        Subject               = $item.Subject
                        Sites                 = [string[]]@($item.Sites)
                        OldThumbprint         = $item.OldThumbprint
                        Thumbprint            = $certificate.Thumbprint
                        NotAfter              = $certificate.NotAfter
                        Bindings              = [string[]]@()
                        OldCertificateRemoved = $false
                        NewCertificateRemoved = $false
                        Result                = $null
                        Message               = $null
                    }

                    $description = '{0} op {1} (vervangt {2})' -f ($certificate.DnsNames -join ', '), $computerName, $item.OldThumbprint
                    if (-not $PSCmdlet.ShouldProcess($description, 'Certificaat installeren')) {
                        $result.Result = 'Gesimuleerd'
                        $result
                        continue
                    }

                    $imported = $false
                    try {
                        # Een sessie per server, pas geopend als er echt iets te doen is.
                        if (-not $session -and -not $sessionError) {
                            try {
                                $session = New-PSSession -ComputerName $computerName @sessionParameters
                            }
                            catch {
                                $sessionError = 'geen verbinding met {0}: {1}' -f $computerName, $_.Exception.Message
                            }
                        }
                        if ($sessionError) {
                            throw $sessionError
                        }

                        Write-CPLog -Level Info -Message ('Installatie van {0} op {1} gestart (vervangt {2})' -f $certificate.Thumbprint, $computerName, $item.OldThumbprint)

                        # 1. Importeren.
                        $intermediateCount = Import-CPRemoteCertificate -Session $session -PfxPath $certificate.PfxPath `
                            -PfxPassword $certificate.PfxPassword -Thumbprint $certificate.Thumbprint
                        $imported = $true
                        Write-CPLog -Level Info -Message ('{0}: certificaat {1} geimporteerd, met {2} tussenliggende CA' -f $computerName, $certificate.Thumbprint, $intermediateCount)

                        # 2. Bindings omzetten, via de vaste functie van de target.
                        $changed = @(& $setBinding -Session $session -OldThumbprint $item.OldThumbprint -NewThumbprint $certificate.Thumbprint -Confirm:$false)
                        $result.Bindings = [string[]]@($changed | ForEach-Object { '{0} ({1})' -f $_.SiteName, $_.BindingInformation })

                        if ($changed.Count -eq 0) {
                            $message = '{0}: geen enkele binding gebruikte {1}; er is niets omgezet.' -f $computerName, $item.OldThumbprint
                            Write-CPLog -Level Warning -Message $message
                            Write-Warning $message
                        }
                        else {
                            # 3. Controleren wat een client ziet, en bij een probleem terugzetten.
                            $mismatches = @(Test-CPRemoteTlsCertificate -Session $session -Binding $changed -Thumbprint $certificate.Thumbprint)
                            if ($mismatches.Count -gt 0) {
                                $details = ($mismatches | ForEach-Object {
                                        '{0} toont {1}{2}' -f $_.BindingInformation, $(if ($_.Seen) { $_.Seen } else { 'geen certificaat' }), $(if ($_.Problem) { " ($($_.Problem))" })
                                    }) -join '; '
                                try {
                                    $null = & $setBinding -Session $session -OldThumbprint $certificate.Thumbprint -NewThumbprint $item.OldThumbprint -Confirm:$false
                                }
                                catch {
                                    throw ('Controle mislukt ({0}), en terugzetten naar {1} mislukte ook: {2}. Controleer de bindings met de hand.' -f $details, $item.OldThumbprint, $_.Exception.Message)
                                }
                                $result.Bindings = [string[]]@()
                                throw ('Controle mislukt, bindings teruggezet naar {0}: {1}' -f $item.OldThumbprint, $details)
                            }

                            # 4. Oud certificaat opruimen, alleen als geen binding het nog gebruikt.
                            if ($RemoveOldCertificate) {
                                $stillUsed = @(& $getBinding -Session $session -Thumbprint $item.OldThumbprint)
                                if ($stillUsed.Count -eq 0) {
                                    $result.OldCertificateRemoved = Remove-CPRemoteCertificate -Session $session -Thumbprint $item.OldThumbprint -Confirm:$false
                                }
                                else {
                                    Write-CPLog -Level Info -Message ('{0}: oud certificaat {1} blijft staan, want {2} binding(s) gebruiken het nog' -f $computerName, $item.OldThumbprint, $stillUsed.Count)
                                }
                            }
                        }

                        $result.Result = 'Geinstalleerd'
                        $result.Message = '{0} binding(s) omgezet{1}' -f $changed.Count, $(if ($result.OldCertificateRemoved) { ', oud certificaat verwijderd' })
                        Write-CPLog -Level Info -Message ('{0}: {1} geinstalleerd, {2}' -f $computerName, $certificate.Thumbprint, $result.Message)
                    }
                    catch {
                        # Verder met het volgende certificaat; de fout staat in het resultaat en in het log.
                        $message = $_.Exception.Message

                        # Rollback: het nieuwe certificaat stond al op de server. Zonder opruimen
                        # zou elke mislukte poging een ongebruikt certificaat met sleutel achterlaten.
                        # Alleen als geen binding het gebruikt, bijvoorbeeld als ook het terugzetten mislukte.
                        if ($imported) {
                            try {
                                $usedBy = @(& $getBinding -Session $session -Thumbprint $certificate.Thumbprint)
                                if ($usedBy.Count -eq 0) {
                                    $result.NewCertificateRemoved = Remove-CPRemoteCertificate -Session $session -Thumbprint $certificate.Thumbprint -Confirm:$false
                                    $message += '; het nieuwe certificaat is weer verwijderd'
                                }
                                else {
                                    $message += ('; het nieuwe certificaat blijft staan, want {0} binding(s) gebruiken het' -f $usedBy.Count)
                                }
                            }
                            catch {
                                $message += ('; het nieuwe certificaat {0} kon niet verwijderd worden ({1}). Verwijder het met de hand.' -f $certificate.Thumbprint, $_.Exception.Message)
                            }
                        }

                        $result.Result = 'Mislukt'
                        $result.Message = $message
                        Write-CPLog -Level Error -Message ('Installatie van {0} mislukt: {1}' -f $description, $message)
                        Write-Warning ('{0}: {1}' -f $description, $message)
                    }
                    $result
                }
            }
            finally {
                if ($session) {
                    Remove-PSSession -Session $session -ErrorAction SilentlyContinue
                }
            }
        }
    }
}
