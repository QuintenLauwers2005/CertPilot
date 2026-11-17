<#
    Provider: Active Directory Certificate Services (AD CS), een Enterprise CA.

    Volgt de afspraak uit Acme.ps1: Request-CPAdcsCertificate met -DnsName geeft een
    CertPilot.IssuedCertificate terug, met een PFX-bestand en een wachtwoord, en gooit
    bij een fout een duidelijke fout zonder iets achter te laten.
#>

function Request-CPAdcsCertificate {
    <#
    .SYNOPSIS
        Vraagt een certificaat aan bij een AD CS-CA, met een certificaatsjabloon.
    .DESCRIPTION
        AD CS kent geen challenge: de CA kijkt of het account het recht Enroll heeft
        op het sjabloon. De stappen:

          1. op deze pc een nieuwe sleutel en een CSR maken, met de namen als SAN;
          2. de CSR op de CA-server indienen met certreq -submit, via PowerShell
             remoting, en het certificaat met de keten ophalen;
          3. controleren of het certificaat bij de sleutel past, en er een PFX-bestand
             van maken met een willekeurig wachtwoord.

        De aanvraag gebeurt op de CA-server zelf. Vanaf een andere server via remoting
        zou het niet lukken: een remote sessie kan het account niet doorgeven aan een
        derde server. Get-Certificate werkt ook niet: dat weigert een computersjabloon
        zoals WebServer aan te vragen als gebruiker.

        Wacht de aanvraag op goedkeuring door een beheerder van de CA, dan volgt een
        fout met het aanvraagnummer. Keurt de beheerder ze goed, dan haalt een nieuwe
        uitvoering van CertPilot een nieuw certificaat op; het oude aanvraagnummer
        wordt niet meer gebruikt.

        Het PFX-bestand komt in %LOCALAPPDATA%\CertPilot\Adcs\<naam>, zoals Posh-ACME
        zijn bestanden in het profiel van de gebruiker bewaart.
    .PARAMETER DnsName
        De naam of namen voor het certificaat. De eerste is de hoofdnaam (de CN).
    .PARAMETER CertificationAuthority
        De CA als configuratiestring: <server>\<naam van de CA>, bijvoorbeeld
        DC1.certpilot.local\CertPilot-Lab-AD-CA.
    .PARAMETER Template
        Het certificaatsjabloon. Standaard WebServer.
    .PARAMETER Server
        De server waarop certreq draait: de CA-server, als naam of IP-adres.
        Standaard de server uit -CertificationAuthority.
    .PARAMETER Credential
        Een account met het recht Enroll op het sjabloon, en met toegang tot de
        CA-server via PowerShell remoting.
    .PARAMETER KeyLength
        De lengte van de RSA-sleutel.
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
        [ValidatePattern('^[^\\]+\\[^\\]+$')]
        [string]$CertificationAuthority,

        [ValidateNotNullOrEmpty()]
        [string]$Template = 'WebServer',

        [ValidateNotNullOrEmpty()]
        [string]$Server,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty,

        [ValidateSet(2048, 3072, 4096)]
        [int]$KeyLength = 2048
    )

    $mainName = $DnsName[0]
    if (-not $Server) {
        $Server = $CertificationAuthority.Split('\')[0]
    }

    if (-not $PSCmdlet.ShouldProcess(($DnsName -join ', '), ('Certificaat aanvragen bij {0} (sjabloon {1})' -f $CertificationAuthority, $Template))) {
        return
    }

    # Draait op de CA-server, dus alleen syntax voor Windows PowerShell 5.1.
    $scriptBlock = {
        # CertPilot:adcs-submit
        param($csr, $configString, $templateName)
        $ErrorActionPreference = 'Stop'

        $folder = Join-Path -Path $env:TEMP -ChildPath ('CertPilot-{0}' -f [guid]::NewGuid())
        $null = New-Item -ItemType Directory -Path $folder
        try {
            $requestFile = Join-Path -Path $folder -ChildPath 'request.csr'
            $certificateFile = Join-Path -Path $folder -ChildPath 'certificate.cer'
            $chainFile = Join-Path -Path $folder -ChildPath 'chain.p7b'
            Set-Content -LiteralPath $requestFile -Value $csr -Encoding Ascii

            # -q: nooit een venster. -attrib: het sjabloon, want de CSR zegt dat niet.
            $output = & certreq.exe -submit -q -config $configString -attrib ('CertificateTemplate:{0}' -f $templateName) `
                $requestFile $certificateFile $chainFile 2>&1
            [PSCustomObject]@{
                ExitCode    = $LASTEXITCODE
                Output      = (@($output) -join "`n")
                Certificate = if (Test-Path -LiteralPath $certificateFile) { [System.IO.File]::ReadAllBytes($certificateFile) } else { $null }
                Chain       = if (Test-Path -LiteralPath $chainFile) { [System.IO.File]::ReadAllBytes($chainFile) } else { $null }
            }
        }
        finally {
            Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Write-CPLog -Level Info -Message ('AD CS-aanvraag gestart voor {0} bij {1}, sjabloon {2}' -f ($DnsName -join ', '), $CertificationAuthority, $Template)

    $key = $null
    try {
        # 1. Sleutel en CSR, op deze pc. De sleutel verlaat de pc alleen in het PFX-bestand.
        $key = [System.Security.Cryptography.RSA]::Create($KeyLength)
        $subject = [System.Security.Cryptography.X509Certificates.X500DistinguishedName]::new(('CN={0}' -f $mainName))
        $request = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new($subject, $key,
            [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $san = [System.Security.Cryptography.X509Certificates.SubjectAlternativeNameBuilder]::new()
        foreach ($name in $DnsName) {
            $san.AddDnsName($name)
        }
        $request.CertificateExtensions.Add($san.Build())
        $csr = "-----BEGIN NEW CERTIFICATE REQUEST-----`n{0}`n-----END NEW CERTIFICATE REQUEST-----" -f
        [Convert]::ToBase64String($request.CreateSigningRequest(), 'InsertLineBreaks')

        # 2. Indienen op de CA-server.
        $invokeParameters = @{
            ComputerName = $Server
            ScriptBlock  = $scriptBlock
            ArgumentList = $csr, $CertificationAuthority, $Template
            ErrorAction  = 'Stop'
        }
        if ($Credential -ne [System.Management.Automation.PSCredential]::Empty) {
            $invokeParameters.Credential = $Credential
        }
        $response = Invoke-Command @invokeParameters

        if (-not $response.Certificate) {
            $requestId = if ($response.Output -match 'RequestId:\s*"?(\d+)') { $Matches[1] } else { '?' }
            if ($response.Output -match '(?i)pending|Taken Under Submission') {
                throw ('de aanvraag {0} wacht op goedkeuring door een beheerder van de CA.' -f $requestId)
            }
            # certreq herhaalt de reden in verschillende vormen. Alleen de eerste regel met
            # de reden, zonder RequestId en zonder herhalingen; de foutcode erbij als ze ontbreekt.
            $lines = @($response.Output -split "`n" |
                    ForEach-Object { (($_ -replace '^\s*Certificate Request Processor:\s*', '') -replace '\s+', ' ').Trim() } |
                    Where-Object { $_ -and $_ -notmatch '^RequestId:' } |
                    Select-Object -Unique)
            $reason = if ($lines.Count -gt 0) { $lines[0] } else { 'geen uitvoer' }
            if ($response.Output -match '\b(CERTSRV_E_\w+)') {
                $code = $Matches[1]
                if (-not $reason.Contains($code)) {
                    $reason = '{0} ({1})' -f $reason, $code
                }
            }
            throw ('certreq gaf geen certificaat (aanvraag {0}, exit code {1}): {2}' -f $requestId, $response.ExitCode, $reason)
        }

        # 3. Certificaat en sleutel samen, met de keten, in een PFX-bestand.
        # certreq schrijft Base64, met of zonder -----BEGIN ...-----; .NET wil de binaire vorm.
        $toBinary = {
            param([byte[]]$bytes)
            $text = [System.Text.Encoding]::ASCII.GetString($bytes)
            if ($text -match '-----BEGIN [^-]+-----([A-Za-z0-9+/=\s]+)-----END') {
                [Convert]::FromBase64String(($Matches[1] -replace '\s', ''))
            }
            elseif ($text -match '^[A-Za-z0-9+/=\s]+$') {
                [Convert]::FromBase64String(($text -replace '\s', ''))
            }
            else {
                $bytes
            }
        }
        $issued = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new([byte[]](& $toBinary $response.Certificate))
        try {
            $withKey = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::CopyWithPrivateKey($issued, $key)
        }
        catch {
            throw ('het certificaat {0} past niet bij de sleutel van de aanvraag.' -f $issued.Thumbprint)
        }

        $collection = [System.Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
        $null = $collection.Add($withKey)
        if ($response.Chain) {
            $chain = [System.Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
            $chain.Import([byte[]](& $toBinary $response.Chain))
            foreach ($caCertificate in $chain) {
                if ($caCertificate.Thumbprint -ne $issued.Thumbprint) {
                    $null = $collection.Add($caCertificate)
                }
            }
        }

        # Willekeurig wachtwoord, zoals bij Acme.ps1.
        $randomBytes = [byte[]]::new(24)
        [System.Security.Cryptography.RandomNumberGenerator]::Fill($randomBytes)
        $plainPassword = [Convert]::ToBase64String($randomBytes)
        $pfxPassword = [System.Security.SecureString]::new()
        foreach ($character in $plainPassword.ToCharArray()) {
            $pfxPassword.AppendChar($character)
        }
        $pfxPassword.MakeReadOnly()

        $profileFolder = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { [Environment]::GetFolderPath('LocalApplicationData') }
        $folder = Join-Path -Path $profileFolder -ChildPath ('CertPilot\Adcs\{0}' -f ($mainName -replace '[^A-Za-z0-9.-]', '_'))
        $null = New-Item -ItemType Directory -Path $folder -Force
        $pfxPath = Join-Path -Path $folder -ChildPath ('{0}.pfx' -f $issued.Thumbprint)
        [System.IO.File]::WriteAllBytes($pfxPath, $collection.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Pkcs12, $plainPassword))
        $plainPassword = $null
    }
    catch {
        $message = 'AD CS-aanvraag voor {0} mislukt: {1}' -f $mainName, $_.Exception.Message
        Write-CPLog -Level Error -Message $message
        throw $message
    }
    finally {
        if ($key) {
            $key.Dispose()
        }
    }

    Write-CPLog -Level Info -Message ('Certificaat uitgegeven door {0} voor {1}: thumbprint {2}, geldig tot {3:yyyy-MM-dd HH:mm}' -f `
            $CertificationAuthority, ($DnsName -join ', '), $issued.Thumbprint, $issued.NotAfter)

    [PSCustomObject]@{
        PSTypeName  = 'CertPilot.IssuedCertificate'
        Provider    = 'Adcs'
        DnsNames    = [string[]]$DnsName
        Subject     = $issued.Subject
        Thumbprint  = $issued.Thumbprint
        NotBefore   = $issued.NotBefore
        NotAfter    = $issued.NotAfter
        PfxPath     = $pfxPath
        PfxPassword = $pfxPassword
    }
}
