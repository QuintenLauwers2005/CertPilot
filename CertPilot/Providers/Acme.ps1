<#
    Provider: ACME (bijvoorbeeld step-ca of Let's Encrypt), met DNS-01 op Windows DNS
    of HTTP-01 op een IIS-webserver.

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
        Vraagt een certificaat aan bij een ACME-server, met DNS-01 of HTTP-01.
    .DESCRIPTION
        Stuurt de stappen van ACME zelf aan met de bouwstenen van Posh-ACME, zodat
        CertPilot tussen de stappen de challenges kan plaatsen:

          1. de ACME-server kiezen en een geldig account gebruiken of aanmaken;
          2. een order aanmaken (New-PAOrder), met elke keer een nieuwe sleutel;
          3. per naam de waarde berekenen (Get-KeyAuthorization) en de challenge
             plaatsen: een TXT-record op de DNS-server (DNS-01, Add-CPDnsTxtRecord)
             of een bestand op de webserver (HTTP-01, Add-CPHttpChallenge);
          4. wachten tot elke challenge zichtbaar is (Wait-CPDnsTxtRecord of
             Wait-CPHttpChallenge), want de CA controleert maar een keer;
          5. de CA laten controleren (Send-ChallengeAck) en wachten tot elke
             autorisatie geldig is;
          6. de challenges altijd opruimen, ook na een fout;
          7. de order afronden (Submit-OrderFinalize, Complete-PAOrder).

        DNS-01 heeft rechten op de DNS-server nodig en werkt ook voor wildcards.
        HTTP-01 heeft alleen de webserver nodig, met een http-binding op poort 80
        voor elke naam, maar kan geen wildcards.

        Het PFX-bestand met de volledige keten krijgt een willekeurig wachtwoord in
        plaats van het bekende standaardwachtwoord van Posh-ACME.

        Let op: Set-PAServer verandert ook de actieve server van Posh-ACME voor deze
        gebruiker. Posh-ACME bewaart order, sleutel en PFX in het profiel van de
        gebruiker, onder %LOCALAPPDATA%\Posh-ACME.
    .PARAMETER DnsName
        De naam of namen voor het certificaat. De eerste is de hoofdnaam.
    .PARAMETER DirectoryUrl
        Het adres van de ACME-directory, bijvoorbeeld https://localhost:9000/acme/acme/directory.
    .PARAMETER Challenge
        Dns01 (de standaard) of Http01.
    .PARAMETER ZoneName
        Voor DNS-01: de DNS-zone waarin de TXT-records komen, bijvoorbeeld certpilot.local.
    .PARAMETER DnsServer
        Voor DNS-01: de Windows DNS-server voor die zone.
    .PARAMETER WebServer
        Voor HTTP-01: de IIS-webserver met de sites, bijvoorbeeld 192.168.56.20.
    .PARAMETER Credential
        Voor DNS-01 een account dat TXT-records mag aanmaken in de zone; voor HTTP-01
        een account met adminrechten op de webserver. De oude naam DnsCredential werkt ook.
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

        [ValidateSet('Dns01', 'Http01')]
        [string]$Challenge = 'Dns01',

        [ValidateNotNullOrEmpty()]
        [string]$ZoneName,

        [ValidateNotNullOrEmpty()]
        [string]$DnsServer,

        [ValidateNotNullOrEmpty()]
        [string]$WebServer,

        [Alias('DnsCredential')]
        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty,

        [ValidateSet('2048', '3072', '4096', 'ec-256', 'ec-384')]
        [string]$KeyLength = '2048',

        [ValidateRange(10, 3600)]
        [int]$ValidationTimeoutSeconds = 120
    )

    $mainName = $DnsName[0]

    # Eerst nakijken of alles er is, zodat er niets naar de CA gaat bij een fout in de opdracht.
    if ($Challenge -eq 'Dns01' -and -not ($ZoneName -and $DnsServer)) {
        throw 'Voor DNS-01 zijn -ZoneName en -DnsServer nodig.'
    }
    if ($Challenge -eq 'Http01') {
        if (-not $WebServer) {
            throw 'Voor HTTP-01 is -WebServer nodig.'
        }
        $wildcards = @($DnsName | Where-Object { $_.StartsWith('*.') })
        if ($wildcards) {
            throw ('HTTP-01 kan geen wildcardcertificaat aanvragen ({0}). Gebruik DNS-01.' -f ($wildcards -join ', '))
        }
    }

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

    # Wat elke challenge nodig heeft om te plaatsen en op te ruimen.
    if ($Challenge -eq 'Dns01') {
        $placeParameters = @{ ZoneName = $ZoneName; DnsServer = $DnsServer }
        $challengeType = 'dns-01'
    }
    else {
        $placeParameters = @{ ComputerName = $WebServer }
        $challengeType = 'http-01'
    }
    if ($Credential -ne [System.Management.Automation.PSCredential]::Empty) {
        $placeParameters.Credential = $Credential
    }
    $challengeLabel = $challengeType.ToUpperInvariant()

    # Willekeurig wachtwoord voor het PFX-bestand. Het wordt teken per teken in een
    # SecureString gezet, zodat het nooit als gewone tekst in een variabele staat.
    $randomBytes = [byte[]]::new(24)
    [System.Security.Cryptography.RandomNumberGenerator]::Fill($randomBytes)
    $pfxPassword = [System.Security.SecureString]::new()
    foreach ($character in [Convert]::ToBase64String($randomBytes).ToCharArray()) {
        $pfxPassword.AppendChar($character)
    }
    $pfxPassword.MakeReadOnly()

    $created = New-Object -TypeName 'System.Collections.Generic.List[hashtable]'
    Write-CPLog -Level Info -Message ('ACME-aanvraag gestart voor {0} bij {1}, met {2}' -f ($DnsName -join ', '), $DirectoryUrl, $challengeLabel)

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
                $name = $authorization.identifier.value
                if ($Challenge -eq 'Dns01') {
                    # Ook voor *.voorbeeld.local staat het record op _acme-challenge.voorbeeld.local.
                    $item = @{
                        RecordName = '_acme-challenge.' + $name
                        Value      = Get-KeyAuthorization -Token $authorization.DNS01Token -ForDNS -ErrorAction Stop
                        Url        = $authorization.DNS01Url
                    }
                    Add-CPDnsTxtRecord -RecordName $item.RecordName -Value $item.Value @placeParameters
                }
                else {
                    # Voor HTTP-01 is de waarde de key authorization zelf, zonder hash.
                    $item = @{
                        DnsName = $name
                        Token   = $authorization.HTTP01Token
                        Value   = Get-KeyAuthorization -Token $authorization.HTTP01Token -ErrorAction Stop
                        Url     = $authorization.HTTP01Url
                    }
                    Add-CPHttpChallenge -DnsName $item.DnsName -Token $item.Token -Value $item.Value @placeParameters -Confirm:$false
                }
                $created.Add($item)
            }

            foreach ($item in $created) {
                if ($Challenge -eq 'Dns01') {
                    Wait-CPDnsTxtRecord -RecordName $item.RecordName -Value $item.Value -DnsServer $DnsServer
                }
                else {
                    Wait-CPHttpChallenge -DnsName $item.DnsName -Token $item.Token -Value $item.Value
                }
            }

            foreach ($item in $created) {
                $null = Send-ChallengeAck -ChallengeUrl $item.Url -ErrorAction Stop
            }

            $pollIntervalSeconds = 2
            $maxPolls = [math]::Ceiling($ValidationTimeoutSeconds / $pollIntervalSeconds)
            for ($poll = 1; $poll -le $maxPolls; $poll++) {
                $authorizations = @(Get-PAAuthorization -AuthURLs $order.authorizations -ErrorAction Stop)

                $invalid = @($authorizations | Where-Object { $_.status -eq 'invalid' })
                if ($invalid) {
                    $details = foreach ($failed in $invalid) {
                        $challengeError = @($failed.challenges | Where-Object { $_.type -eq $challengeType -and $_.error } | Select-Object -First 1)
                        '{0}: {1}' -f $failed.identifier.value, $(if ($challengeError) { $challengeError[0].error.detail } else { 'geen details' })
                    }
                    throw ('De CA keurde de {0}-challenge af. {1}' -f $challengeLabel, ($details -join '; '))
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
        # 6. Altijd opruimen. De Remove-functies gooien zelf geen fout, zodat een
        # mislukte opruiming de oorspronkelijke fout nooit verbergt.
        foreach ($item in $created) {
            if ($Challenge -eq 'Dns01') {
                Remove-CPDnsTxtRecord -RecordName $item.RecordName -Value $item.Value @placeParameters
            }
            else {
                Remove-CPHttpChallenge -DnsName $item.DnsName -Token $item.Token @placeParameters -Confirm:$false
            }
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
