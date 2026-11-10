<#
    Provider: ACME (bijvoorbeeld step-ca of Let's Encrypt), met DNS-01 op Windows DNS.

    Afspraak voor elke provider in deze map, zodat er later een andere CA bij kan
    zonder dat de rest van CertPilot verandert:
      - een functie Request-CP<Naam>Certificate met minstens -DnsName;
      - die een object van het type CertPilot.IssuedCertificate teruggeeft, met
        DnsNames, Subject, Thumbprint, NotBefore, NotAfter, PfxPath en PfxPassword;
      - en die bij een fout een duidelijke fout gooit, zonder iets achter te laten.
#>

function Request-CPAcmeCertificate {
    <#
    .SYNOPSIS
        Vraagt een certificaat aan bij een ACME-server, met DNS-01 op een Windows DNS-server.
    .DESCRIPTION
        Stuurt de stappen van ACME zelf aan met de bouwstenen van Posh-ACME, zodat
        CertPilot tussen de stappen de TXT-records op de DNS-server kan zetten:

          1. de ACME-server kiezen en een geldig account gebruiken of aanmaken;
          2. een order aanmaken (New-PAOrder), met elke keer een nieuwe sleutel;
          3. per naam de TXT-waarde berekenen (Get-KeyAuthorization -ForDNS) en het
             record aanmaken op de DNS-server (Add-CPDnsTxtRecord);
          4. wachten tot de DNS-server elk record geeft (Wait-CPDnsTxtRecord), want
             de CA controleert maar een keer;
          5. de CA laten controleren (Send-ChallengeAck) en wachten tot elke
             autorisatie geldig is;
          6. de TXT-records altijd opruimen, ook na een fout;
          7. de order afronden (Submit-OrderFinalize, Complete-PAOrder).

        Het PFX-bestand met de volledige keten krijgt een willekeurig wachtwoord in
        plaats van het bekende standaardwachtwoord van Posh-ACME.

        Let op: Set-PAServer verandert ook de actieve server van Posh-ACME voor deze
        gebruiker. Posh-ACME bewaart order, sleutel en PFX in het profiel van de
        gebruiker, onder %LOCALAPPDATA%\Posh-ACME.
    .PARAMETER DnsName
        De naam of namen voor het certificaat. De eerste is de hoofdnaam.
    .PARAMETER DirectoryUrl
        Het adres van de ACME-directory, bijvoorbeeld https://localhost:9000/acme/acme/directory.
    .PARAMETER ZoneName
        De DNS-zone waarin de TXT-records komen, bijvoorbeeld certpilot.local.
    .PARAMETER DnsServer
        De Windows DNS-server voor die zone.
    .PARAMETER DnsCredential
        Een account dat TXT-records mag aanmaken in de zone.
    .PARAMETER KeyLength
        Het soort sleutel voor het certificaat.
    .PARAMETER ValidationTimeoutSeconds
        Hoe lang er maximaal gewacht wordt tot de CA de challenges goedkeurt.
    .OUTPUTS
        CertPilot.IssuedCertificate
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('CertPilot.IssuedCertificate')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string[]]$DnsName,

        [Parameter(Mandatory)]
        [ValidatePattern('^https://')]
        [string]$DirectoryUrl,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ZoneName,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$DnsServer,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $DnsCredential = [System.Management.Automation.PSCredential]::Empty,

        [ValidateSet('2048', '3072', '4096', 'ec-256', 'ec-384')]
        [string]$KeyLength = '2048',

        [ValidateRange(10, 3600)]
        [int]$ValidationTimeoutSeconds = 120
    )

    $mainName = $DnsName[0]
    if (-not $PSCmdlet.ShouldProcess(($DnsName -join ', '), 'Certificaat aanvragen bij ' + $DirectoryUrl)) {
        return
    }

    # Posh-ACME pas laden als het echt nodig is, met een duidelijke fout als het ontbreekt.
    if (-not (Get-Command -Name 'New-PAOrder' -ErrorAction SilentlyContinue)) {
        try {
            Import-Module -Name 'Posh-ACME' -MinimumVersion '4.0' -ErrorAction Stop
        }
        catch {
            throw 'De module Posh-ACME ontbreekt. Installeer ze met: Install-Module Posh-ACME -Scope CurrentUser'
        }
    }

    $dnsParameters = @{ ZoneName = $ZoneName; DnsServer = $DnsServer }
    if ($DnsCredential -ne [System.Management.Automation.PSCredential]::Empty) {
        $dnsParameters.Credential = $DnsCredential
    }

    # Willekeurig wachtwoord voor het PFX-bestand. Het wordt teken per teken in een
    # SecureString gezet, zodat het nooit als gewone tekst in een variabele staat.
    $randomBytes = [byte[]]::new(24)
    [System.Security.Cryptography.RandomNumberGenerator]::Fill($randomBytes)
    $pfxPassword = [System.Security.SecureString]::new()
    foreach ($character in [Convert]::ToBase64String($randomBytes).ToCharArray()) {
        $pfxPassword.AppendChar($character)
    }
    $pfxPassword.MakeReadOnly()

    $createdRecords = New-Object -TypeName 'System.Collections.Generic.List[hashtable]'
    Write-CPLog -Level Info -Message ('ACME-aanvraag gestart voor {0} bij {1}' -f ($DnsName -join ', '), $DirectoryUrl)

    try {
        # 1. Server en account.
        Set-PAServer -DirectoryUrl $DirectoryUrl -ErrorAction Stop -InformationAction Ignore
        $account = Get-PAAccount -List -Status 'valid' -ErrorAction Stop | Select-Object -First 1
        if ($account) {
            Set-PAAccount -ID $account.id -ErrorAction Stop
        }
        else {
            Write-CPLog -Level Info -Message 'Geen geldig ACME-account gevonden; er wordt een nieuw aangemaakt.'
            $null = New-PAAccount -AcceptTOS -ErrorAction Stop
        }

        # 2. Order.
        $order = New-PAOrder -Domain $DnsName -KeyLength $KeyLength -PfxPassSecure $pfxPassword -AlwaysNewKey -Force -ErrorAction Stop

        # 3 tot 5. Challenges, alleen als de order er nog op wacht.
        if ($order.status -eq 'pending') {
            $authorizations = @(Get-PAAuthorization -AuthURLs $order.authorizations -ErrorAction Stop)

            foreach ($authorization in $authorizations | Where-Object { $_.status -eq 'pending' }) {
                # Ook voor *.voorbeeld.local staat het record op _acme-challenge.voorbeeld.local.
                $record = @{
                    RecordName = '_acme-challenge.' + $authorization.identifier.value
                    Value      = Get-KeyAuthorization -Token $authorization.DNS01Token -ForDNS -ErrorAction Stop
                    Url        = $authorization.DNS01Url
                }
                Add-CPDnsTxtRecord -RecordName $record.RecordName -Value $record.Value @dnsParameters
                $createdRecords.Add($record)
            }

            foreach ($record in $createdRecords) {
                Wait-CPDnsTxtRecord -RecordName $record.RecordName -Value $record.Value -DnsServer $DnsServer
            }

            foreach ($record in $createdRecords) {
                $null = Send-ChallengeAck -ChallengeUrl $record.Url -ErrorAction Stop
            }

            $pollIntervalSeconds = 2
            $maxPolls = [math]::Ceiling($ValidationTimeoutSeconds / $pollIntervalSeconds)
            for ($poll = 1; $poll -le $maxPolls; $poll++) {
                $authorizations = @(Get-PAAuthorization -AuthURLs $order.authorizations -ErrorAction Stop)

                $invalid = @($authorizations | Where-Object { $_.status -eq 'invalid' })
                if ($invalid) {
                    $details = foreach ($item in $invalid) {
                        $challengeError = @($item.challenges | Where-Object { $_.type -eq 'dns-01' -and $_.error } | Select-Object -First 1)
                        '{0}: {1}' -f $item.identifier.value, $(if ($challengeError) { $challengeError[0].error.detail } else { 'geen details' })
                    }
                    throw ('De CA keurde de DNS-01-challenge af. {0}' -f ($details -join '; '))
                }
                if (@($authorizations | Where-Object { $_.status -ne 'valid' }).Count -eq 0) {
                    break
                }
                if ($poll -eq $maxPolls) {
                    throw ('De CA keurde de challenges niet goed binnen {0} seconden.' -f $ValidationTimeoutSeconds)
                }
                Start-Sleep -Seconds $pollIntervalSeconds
            }
        }
    }
    catch {
        $message = 'ACME-aanvraag voor {0} mislukt: {1}' -f $mainName, $_.Exception.Message
        Write-CPLog -Level Error -Message $message
        throw $message
    }
    finally {
        # 6. Altijd opruimen. Remove-CPDnsTxtRecord gooit zelf geen fout, zodat een
        # mislukte opruiming de oorspronkelijke fout nooit verbergt.
        foreach ($record in $createdRecords) {
            Remove-CPDnsTxtRecord -RecordName $record.RecordName -Value $record.Value @dnsParameters
        }
    }

    # 7. Afronden: Submit-OrderFinalize wacht zelf tot de order geldig is.
    try {
        $order = Get-PAOrder -Name $order.Name -Refresh -ErrorAction Stop
        if ($order.status -eq 'ready') {
            Submit-OrderFinalize -Order $order -ErrorAction Stop
            $order = Get-PAOrder -Name $order.Name -Refresh -ErrorAction Stop
        }
        if ($order.status -ne 'valid') {
            throw ('de order heeft status {0} in plaats van valid.' -f $order.status)
        }
        $certificate = Complete-PAOrder -Order $order -ErrorAction Stop
    }
    catch {
        $message = 'ACME-aanvraag voor {0} kon niet afgerond worden: {1}' -f $mainName, $_.Exception.Message
        Write-CPLog -Level Error -Message $message
        throw $message
    }

    Write-CPLog -Level Info -Message ('Certificaat uitgegeven voor {0}: thumbprint {1}, geldig tot {2:yyyy-MM-dd HH:mm}' -f `
            ($DnsName -join ', '), $certificate.Thumbprint, $certificate.NotAfter)

    [PSCustomObject]@{
        PSTypeName  = 'CertPilot.IssuedCertificate'
        Provider    = 'Acme'
        DnsNames    = [string[]]$DnsName
        Subject     = $certificate.Subject
        Thumbprint  = $certificate.Thumbprint
        NotBefore   = $certificate.NotBefore
        NotAfter    = $certificate.NotAfter
        PfxPath     = $certificate.PfxFullChain
        PfxPassword = $pfxPassword
    }
}
