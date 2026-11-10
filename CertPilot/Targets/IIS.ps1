<#
    Target: IIS op een Windows-server, via PowerShell remoting.

    Afspraak voor elk doel in deze map, zodat er later een ander doel bij kan
    (bijvoorbeeld een andere webserver) zonder dat de rest van CertPilot verandert:
      - een functie Install-CP<Naam>Certificate met minstens -ComputerName,
        -Certificate (een CertPilot.IssuedCertificate van een provider) en
        -OldThumbprint (het certificaat dat vervangen wordt);
      - die een object van het type CertPilot.InstallResult teruggeeft;
      - en die bij een fout de server laat zoals hij was, of zo dicht mogelijk daarbij.
#>

function Install-CPIisCertificate {
    <#
    .SYNOPSIS
        Installeert een nieuw certificaat op een IIS-server en zet de HTTPS-bindings om.
    .DESCRIPTION
        Werkt in vier stappen, elk met een eigen scriptblok op de server:

          1. het PFX importeren: het certificaat met sleutel in LocalMachine\My en
             de tussenliggende CA in LocalMachine\CA. Het PFX gaat als bytes mee
             met de opdracht en wordt in het geheugen geimporteerd, dus het komt
             nooit als bestand op de schijf van de server;
          2. elke HTTPS-binding die het oude certificaat gebruikt, omzetten naar het
             nieuwe, in een wijziging (CommitChanges);
          3. controleren wat een client echt ziet: per binding een TLS-verbinding
             op de server zelf, en de thumbprint vergelijken. Klopt die niet, dan
             worden de bindings teruggezet naar het oude certificaat;
          4. met -RemoveOldCertificate het oude certificaat verwijderen, maar alleen
             als geen enkele binding het nog gebruikt.

        Wordt er niets omgezet omdat geen binding het oude certificaat gebruikt, dan
        volgt een waarschuwing. Het nieuwe certificaat staat dan wel in de store.
    .PARAMETER ComputerName
        De IIS-server.
    .PARAMETER Certificate
        Het nieuwe certificaat, zoals een provider het teruggeeft (CertPilot.IssuedCertificate).
    .PARAMETER OldThumbprint
        De thumbprint van het certificaat dat vervangen wordt.
    .PARAMETER Credential
        Een account met adminrechten op de server.
    .PARAMETER RemoveOldCertificate
        Verwijdert het oude certificaat uit LocalMachine\My als geen binding het nog gebruikt.
    .OUTPUTS
        CertPilot.InstallResult
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('CertPilot.InstallResult')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName,

        [Parameter(Mandatory)]
        [PSTypeName('CertPilot.IssuedCertificate')]
        [object]$Certificate,

        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9A-Fa-f]{40}$')]
        [string]$OldThumbprint,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty,

        [switch]$RemoveOldCertificate
    )

    $newThumbprint = $Certificate.Thumbprint.ToUpperInvariant()
    $OldThumbprint = $OldThumbprint.ToUpperInvariant()

    if (-not (Test-Path -LiteralPath $Certificate.PfxPath -PathType Leaf)) {
        throw ('PFX-bestand niet gevonden: {0}' -f $Certificate.PfxPath)
    }
    if (-not $PSCmdlet.ShouldProcess($ComputerName, ('Certificaat {0} installeren in plaats van {1}' -f $newThumbprint, $OldThumbprint))) {
        return
    }

    # Alle scriptblokken draaien op de server, dus alleen syntax voor Windows PowerShell 5.1.
    # De eerste regel is een merkteken, zodat de tests ze uit elkaar kunnen houden.

    $importBlock = {
        # CertPilot:import
        param([byte[]]$pfxBytes, [securestring]$password, $expectedThumbprint)
        $ErrorActionPreference = 'Stop'

        $plain = (New-Object System.Management.Automation.PSCredential ('pfx', $password)).GetNetworkCredential().Password
        # MachineKeySet: de sleutel hoort bij de computer, zodat IIS ze kan gebruiken.
        # PersistKeySet: de sleutel blijft bewaard. Niet Exportable: ze kan er niet meer uit.
        $flags = [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]'MachineKeySet, PersistKeySet'
        $collection = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2Collection
        $collection.Import($pfxBytes, $plain, $flags)

        $leaf = @($collection | Where-Object { $_.HasPrivateKey })
        if ($leaf.Count -ne 1) {
            throw ('Het PFX-bestand bevat {0} certificaten met een sleutel in plaats van 1.' -f $leaf.Count)
        }
        if ($leaf[0].Thumbprint -ne $expectedThumbprint) {
            throw ('Het PFX-bestand bevat {0} in plaats van {1}.' -f $leaf[0].Thumbprint, $expectedThumbprint)
        }

        $myStore = New-Object System.Security.Cryptography.X509Certificates.X509Store ('My', 'LocalMachine')
        $myStore.Open('ReadWrite')
        try { $myStore.Add($leaf[0]) } finally { $myStore.Close() }

        # Tussenliggende CA's (niet zelf ondertekend) naar Intermediate Certification Authorities.
        $intermediates = @($collection | Where-Object { -not $_.HasPrivateKey -and $_.Subject -ne $_.Issuer })
        $caStore = New-Object System.Security.Cryptography.X509Certificates.X509Store ('CA', 'LocalMachine')
        $caStore.Open('ReadWrite')
        try { foreach ($intermediate in $intermediates) { $caStore.Add($intermediate) } } finally { $caStore.Close() }

        $intermediates.Count
    }

    $switchBlock = {
        # CertPilot:switch
        param($fromThumbprint, $toThumbprint)
        $ErrorActionPreference = 'Stop'
        Import-Module -Name 'IISAdministration'

        $toHash = New-Object byte[] ($toThumbprint.Length / 2)
        for ($i = 0; $i -lt $toHash.Length; $i++) {
            $toHash[$i] = [Convert]::ToByte($toThumbprint.Substring($i * 2, 2), 16)
        }

        $manager = Get-IISServerManager
        $changed = foreach ($site in $manager.Sites) {
            foreach ($binding in $site.Bindings) {
                if ($binding.Protocol -ne 'https' -or -not $binding.CertificateHash) { continue }
                $current = [System.BitConverter]::ToString($binding.CertificateHash) -replace '-', ''
                if ($current -ne $fromThumbprint) { continue }

                $binding.CertificateHash = $toHash
                $binding.CertificateStoreName = 'My'

                $address = '*'; $port = 443; $hostName = ''
                if ($binding.BindingInformation -match '^(?<address>.*):(?<port>\d+):(?<host>[^:]*)$') {
                    $address = $Matches['address']; $port = [int]$Matches['port']; $hostName = $Matches['host']
                }
                [PSCustomObject]@{
                    SiteName           = $site.Name
                    BindingInformation = $binding.BindingInformation
                    Address            = $address
                    Port               = $port
                    HostName           = $hostName
                }
            }
        }
        if (@($changed).Count -gt 0) {
            $manager.CommitChanges()
        }
        $changed
    }

    $verifyBlock = {
        # CertPilot:verify
        param($bindings, $expectedThumbprint)
        foreach ($binding in $bindings) {
            # Verbinden met de server zelf; met de hostnaam als SNI, zoals een browser doet.
            $address = if ($binding.Address -eq '*' -or -not $binding.Address) { '127.0.0.1' } else { $binding.Address.Trim('[', ']') }
            $sniName = if ($binding.HostName) { $binding.HostName } else { 'localhost' }
            $seen = $null
            $problem = $null
            $client = $null
            $ssl = $null
            try {
                $client = New-Object System.Net.Sockets.TcpClient
                $client.Connect($address, [int]$binding.Port)
                # Alleen de thumbprint lezen; of het certificaat vertrouwd is, telt hier niet.
                $accept = [System.Net.Security.RemoteCertificateValidationCallback] { $true }
                $ssl = New-Object System.Net.Security.SslStream ($client.GetStream(), $false, $accept)
                $ssl.AuthenticateAsClient($sniName)
                $seen = (New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 ($ssl.RemoteCertificate)).Thumbprint
            }
            catch {
                $problem = $_.Exception.Message
            }
            finally {
                if ($ssl) { $ssl.Dispose() }
                if ($client) { $client.Dispose() }
            }
            if ($seen -ne $expectedThumbprint) {
                [PSCustomObject]@{
                    BindingInformation = $binding.BindingInformation
                    Seen               = $seen
                    Problem            = $problem
                }
            }
        }
    }

    $removeBlock = {
        # CertPilot:remove
        param($thumbprint)
        $ErrorActionPreference = 'Stop'
        Import-Module -Name 'IISAdministration'
        $stillUsed = foreach ($site in (Get-IISServerManager).Sites) {
            foreach ($binding in $site.Bindings) {
                if ($binding.CertificateHash -and ([System.BitConverter]::ToString($binding.CertificateHash) -replace '-', '') -eq $thumbprint) {
                    $site.Name
                }
            }
        }
        if (@($stillUsed).Count -gt 0) {
            return $false
        }
        $path = 'Cert:\LocalMachine\My\' + $thumbprint
        if (Test-Path -LiteralPath $path) {
            Remove-Item -LiteralPath $path -Force
        }
        $true
    }

    $sessionParameters = @{ ComputerName = $ComputerName; ErrorAction = 'Stop' }
    if ($Credential -ne [System.Management.Automation.PSCredential]::Empty) {
        $sessionParameters.Credential = $Credential
    }

    Write-CPLog -Level Info -Message ('Installatie van {0} op {1} gestart (vervangt {2})' -f $newThumbprint, $ComputerName, $OldThumbprint)
    $session = $null
    try {
        $session = New-PSSession @sessionParameters

        # 1. Importeren. De PFX-bytes gaan versleuteld mee via de WinRM-sessie.
        $pfxBytes = [System.IO.File]::ReadAllBytes($Certificate.PfxPath)
        $intermediateCount = Invoke-Command -Session $session -ErrorAction Stop -ScriptBlock $importBlock `
            -ArgumentList $pfxBytes, $Certificate.PfxPassword, $newThumbprint
        Write-CPLog -Level Info -Message ('{0}: certificaat {1} geimporteerd, met {2} tussenliggende CA' -f $ComputerName, $newThumbprint, $intermediateCount)

        # 2. Bindings omzetten.
        $changed = @(Invoke-Command -Session $session -ErrorAction Stop -ScriptBlock $switchBlock -ArgumentList $OldThumbprint, $newThumbprint)
        if ($changed.Count -eq 0) {
            $message = '{0}: geen enkele HTTPS-binding gebruikte {1}; er is niets omgezet.' -f $ComputerName, $OldThumbprint
            Write-CPLog -Level Warning -Message $message
            Write-Warning $message
        }

        # 3. Controleren, en bij een probleem terugzetten.
        if ($changed.Count -gt 0) {
            $plainBindings = @($changed | Select-Object -Property SiteName, BindingInformation, Address, Port, HostName)
            $mismatches = @(Invoke-Command -Session $session -ErrorAction Stop -ScriptBlock $verifyBlock -ArgumentList $plainBindings, $newThumbprint)
            if ($mismatches.Count -gt 0) {
                $null = Invoke-Command -Session $session -ErrorAction Stop -ScriptBlock $switchBlock -ArgumentList $newThumbprint, $OldThumbprint
                $details = ($mismatches | ForEach-Object {
                        '{0} toont {1}{2}' -f $_.BindingInformation, $(if ($_.Seen) { $_.Seen } else { 'geen certificaat' }), $(if ($_.Problem) { " ($($_.Problem))" })
                    }) -join '; '
                throw ('Controle mislukt, bindings teruggezet naar {0}: {1}' -f $OldThumbprint, $details)
            }
        }

        # 4. Oud certificaat opruimen.
        $oldRemoved = $false
        if ($RemoveOldCertificate -and $changed.Count -gt 0) {
            $oldRemoved = [bool](Invoke-Command -Session $session -ErrorAction Stop -ScriptBlock $removeBlock -ArgumentList $OldThumbprint)
            if (-not $oldRemoved) {
                Write-CPLog -Level Info -Message ('{0}: oud certificaat {1} blijft staan, want een andere binding gebruikt het nog' -f $ComputerName, $OldThumbprint)
            }
        }
    }
    catch {
        $message = 'Installatie op {0} mislukt: {1}' -f $ComputerName, $_.Exception.Message
        Write-CPLog -Level Error -Message $message
        throw $message
    }
    finally {
        if ($session) {
            Remove-PSSession -Session $session -ErrorAction SilentlyContinue
        }
    }

    $bindingNames = [string[]]@($changed | ForEach-Object { '{0} ({1})' -f $_.SiteName, $_.BindingInformation })
    Write-CPLog -Level Info -Message ('{0}: {1} binding(s) omgezet naar {2}{3}' -f $ComputerName, $bindingNames.Count, $newThumbprint, $(if ($oldRemoved) { '; oud certificaat verwijderd' }))

    [PSCustomObject]@{
        PSTypeName            = 'CertPilot.InstallResult'
        ComputerName          = $ComputerName
        Thumbprint            = $newThumbprint
        OldThumbprint         = $OldThumbprint
        Bindings              = $bindingNames
        OldCertificateRemoved = $oldRemoved
    }
}
