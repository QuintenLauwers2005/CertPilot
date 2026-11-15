function Get-CPRemoteCertificateData {
    <#
    .SYNOPSIS
        Haalt de ruwe certificaat- en bindinggegevens (IIS en RDP) op van een of meer servers.
    .DESCRIPTION
        Roept Invoke-Command een keer aan met alle servers, zodat ze parallel worden
        bevraagd. Geeft platte records terug met RecordType Certificate of Binding en
        een ComputerName. Een server die niet bereikbaar is of halverwege faalt, wordt
        gelogd en levert geen records op; de andere servers gaan gewoon door.

        Het certificaat van Remote Desktop komt als een Binding met SiteName RDP en
        Protocol rdp, maar alleen als het in LocalMachine\My staat. Het standaard
        zelfondertekende certificaat van RDP staat in de store Remote Desktop: dat
        beheert CertPilot niet, en het komt dus niet in de inventaris.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty
    )

    # Draait op de servers, dus alleen syntax voor Windows PowerShell 5.1.
    # De records zijn bewust plat: remoting serialiseert maar een niveau diep,
    # waardoor geneste objecten als tekst zouden aankomen.
    $scriptBlock = {
        $ErrorActionPreference = 'Stop'

        foreach ($certificate in Get-ChildItem -Path 'Cert:\LocalMachine\My') {
            [PSCustomObject]@{
                RecordType    = 'Certificate'
                Thumbprint    = $certificate.Thumbprint
                Subject       = $certificate.Subject
                DnsNameList   = [string[]]@($certificate.DnsNameList | ForEach-Object { $_.Unicode })
                NotBefore     = $certificate.NotBefore
                NotAfter      = $certificate.NotAfter
                Issuer        = $certificate.Issuer
                HasPrivateKey = $certificate.HasPrivateKey
            }
        }

        $iisInstalled = [bool](Get-Service -Name 'W3SVC' -ErrorAction SilentlyContinue)
        $iisError = $null
        if ($iisInstalled) {
            try {
                Import-Module -Name 'IISAdministration'
                foreach ($site in Get-IISSite) {
                    foreach ($binding in $site.Bindings) {
                        $certificateHash = $null
                        if ($binding.CertificateHash) {
                            $certificateHash = [System.BitConverter]::ToString($binding.CertificateHash) -replace '-', ''
                        }

                        # BindingInformation is <adres>:<poort>:<hostnaam>; het adres kan zelf
                        # dubbele punten bevatten (IPv6), dus lezen we van rechts.
                        $port = $null
                        $hostName = $null
                        if ($binding.BindingInformation -match '^(?<address>.*):(?<port>\d+):(?<host>[^:]*)$') {
                            $port = [int]$Matches['port']
                            $hostName = $Matches['host']
                        }

                        [PSCustomObject]@{
                            RecordType           = 'Binding'
                            SiteName             = $site.Name
                            Protocol             = $binding.Protocol
                            BindingInformation   = $binding.BindingInformation
                            HostName             = $hostName
                            Port                 = $port
                            CertificateHash      = $certificateHash
                            CertificateStoreName = $binding.CertificateStoreName
                        }
                    }
                }
            }
            catch {
                $iisError = $_.Exception.Message
            }
        }

        # Remote Desktop: het certificaat staat in Win32_TSGeneralSetting, de poort in het register.
        $rdpError = $null
        try {
            $setting = Get-CimInstance -Namespace 'root\cimv2\TerminalServices' -ClassName 'Win32_TSGeneralSetting' -Filter "TerminalName='RDP-Tcp'"
            $rdpHash = if ($setting) { [string]$setting.SSLCertificateSHA1Hash } else { '' }
            if ($rdpHash -and (Test-Path -LiteralPath ('Cert:\LocalMachine\My\{0}' -f $rdpHash))) {
                $rdpPort = 3389
                $winStation = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -ErrorAction SilentlyContinue
                if ($winStation -and $winStation.PortNumber) {
                    $rdpPort = [int]$winStation.PortNumber
                }
                [PSCustomObject]@{
                    RecordType           = 'Binding'
                    SiteName             = 'RDP'
                    Protocol             = 'rdp'
                    BindingInformation   = ('*:{0}:' -f $rdpPort)
                    HostName             = ''
                    Port                 = $rdpPort
                    CertificateHash      = $rdpHash.ToUpperInvariant()
                    CertificateStoreName = 'My'
                }
            }
        }
        catch {
            $rdpError = $_.Exception.Message
        }

        # Het statusrecord komt als laatste: zonder dit record is de server niet volledig gelukt.
        [PSCustomObject]@{
            RecordType   = 'Status'
            IISInstalled = $iisInstalled
            IISError     = $iisError
            RdpError     = $rdpError
        }
    }

    $targets = @($ComputerName | Sort-Object -Unique)
    $invokeParameters = @{
        ComputerName  = $targets
        ScriptBlock   = $scriptBlock
        ErrorAction   = 'SilentlyContinue'
        ErrorVariable = 'remoteErrors'
    }
    if ($Credential -ne [System.Management.Automation.PSCredential]::Empty) {
        $invokeParameters.Credential = $Credential
    }

    Write-Verbose ('Gegevens ophalen van {0}' -f ($targets -join ', '))
    $records = @(Invoke-Command @invokeParameters)

    $statusRecords = @($records | Where-Object { $_.RecordType -eq 'Status' })
    $completed = @($statusRecords | ForEach-Object { $_.PSComputerName })

    foreach ($server in $targets) {
        if ($server -in $completed) {
            continue
        }
        $serverErrors = @($remoteErrors | Where-Object {
                $_.TargetObject -eq $server -or
                $_.CategoryInfo.TargetName -eq $server -or
                ($_.OriginInfo -and $_.OriginInfo.PSComputerName -eq $server)
            })
        $reason = if ($serverErrors) { $serverErrors[0].Exception.Message } else { 'geen gegevens ontvangen' }
        $message = 'Server {0} mislukt: {1}' -f $server, $reason
        Write-CPLog -Level Warning -Message $message
        Write-Warning $message
    }

    foreach ($status in $statusRecords) {
        if ($status.IISError) {
            $message = 'IIS-bindings van {0} konden niet gelezen worden: {1}' -f $status.PSComputerName, $status.IISError
            Write-CPLog -Level Warning -Message $message
            Write-Warning $message
        }
        elseif (-not $status.IISInstalled) {
            Write-CPLog -Level Info -Message ('IIS is niet geinstalleerd op {0}; geen bindings.' -f $status.PSComputerName)
        }
        if ($status.RdpError) {
            $message = 'Het RDP-certificaat van {0} kon niet gelezen worden: {1}' -f $status.PSComputerName, $status.RdpError
            Write-CPLog -Level Warning -Message $message
            Write-Warning $message
        }
    }

    $records |
        Where-Object { $_.RecordType -in 'Certificate', 'Binding' -and $_.PSComputerName -in $completed } |
        Select-Object -Property @{ Name = 'ComputerName'; Expression = { $_.PSComputerName } }, * -ExcludeProperty PSComputerName, RunspaceId, PSShowComputerName
}
