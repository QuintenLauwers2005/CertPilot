function Test-CPServerConnection {
    <#
    .SYNOPSIS
        Test of CertPilot een server kan bereiken, en zegt in gewone taal wat er ontbreekt.
    .DESCRIPTION
        Voor de knop "Verbinding testen" in het venster. Per server, in deze volgorde,
        en bij de eerste fout stopt de test voor die server:

          1. de naam (DNS), behalve bij een IP-adres of deze pc;
          2. poort 5985 (WinRM);
          3. aanmelden met remoting, met het account van het venster;
          4. adminrechten en IIS op de server.

        Elke fout krijgt een uitleg met wat je eraan kunt doen. Deze pc (localhost)
        krijgt een eigen uitleg: daar is geen tweede server of domein nodig, maar wel
        remoting en een PowerShell als administrator.
    .PARAMETER ComputerName
        De servers: namen of IP-adressen.
    .PARAMETER Credential
        Het account. Zonder: het eigen Windows-account.
    .PARAMETER TimeoutMilliseconds
        Hoe lang de poorttest wacht. Standaard 2000.
    .OUTPUTS
        PSCustomObject met ComputerName, Status (OK, Let op of Fout) en Message.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty,

        [ValidateRange(100, 60000)]
        [int]$TimeoutMilliseconds = 2000
    )

    $hasCredential = $Credential -ne [System.Management.Automation.PSCredential]::Empty
    foreach ($name in $ComputerName) {
        $isLocal = Test-CPLocalComputer -ComputerName $name
        $result = [PSCustomObject]@{
            PSTypeName   = 'CertPilot.ConnectionTest'
            ComputerName = $name
            Status       = 'Fout'
            Message      = ''
        }

        # 1. De naam.
        $address = $null
        if (-not $isLocal -and -not [System.Net.IPAddress]::TryParse($name, [ref]$address)) {
            try {
                $null = [System.Net.Dns]::GetHostAddresses($name)
            }
            catch {
                $result.Message = 'De naam {0} is onbekend. Kijk de naam na, of gebruik het IP-adres van de server.' -f $name
                $result
                continue
            }
        }

        # 2. WinRM.
        if (-not (Test-CPTcpPort -ComputerName $name -Port 5985 -TimeoutMilliseconds $TimeoutMilliseconds)) {
            $result.Message = if ($isLocal) {
                'Remoting staat niet aan op deze pc. Voer een keer Enable-PSRemoting uit in een PowerShell als administrator.'
            }
            else {
                'De server antwoordt niet op poort 5985 (WinRM). Staat de server aan? Voer op de server Enable-PSRemoting uit, en kijk de firewall na.'
            }
            $result
            continue
        }

        # 3. Aanmelden.
        $invokeParameters = @{
            ComputerName = $name
            ErrorAction  = 'Stop'
            ScriptBlock  = {
                $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
                [PSCustomObject]@{
                    IsAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
                    IIS     = $null -ne (Get-Service -Name W3SVC -ErrorAction SilentlyContinue)
                }
            }
        }
        if ($hasCredential) {
            $invokeParameters.Credential = $Credential
        }
        try {
            $remote = Invoke-Command @invokeParameters
        }
        catch {
            $result.Message = ConvertTo-CPConnectionMessage -ErrorRecord $_ -ComputerName $name -IsLocal $isLocal -HasCredential $hasCredential
            $result
            continue
        }

        # 4. Rechten en IIS.
        if (-not $remote.IsAdmin) {
            $result.Status = 'Let op'
            $result.Message = 'Verbonden, maar het account is geen administrator op deze server. Certificaten installeren zal niet lukken.'
        }
        elseif (-not $remote.IIS) {
            $result.Status = 'Let op'
            $result.Message = if ($isLocal) {
                'Verbonden, maar IIS staat niet op deze pc, dus er zijn geen websites. Zet IIS aan via Windows-onderdelen (Internet Information Services) om CertPilot te proberen.'
            }
            else {
                'Verbonden als administrator, maar IIS draait niet. CertPilot vindt hier alleen het certificaat van Remote Desktop, als dat er is.'
            }
        }
        else {
            $result.Status = 'OK'
            $result.Message = 'Verbonden als administrator. IIS draait.'
        }
        $result
    }
}

function ConvertTo-CPConnectionMessage {
    <#
    .SYNOPSIS
        Zet een fout van Invoke-Command om naar een uitleg met wat je eraan kunt doen.
    .PARAMETER ErrorRecord
        De fout van Invoke-Command.
    .PARAMETER ComputerName
        De server.
    .PARAMETER IsLocal
        Of de server deze pc is.
    .PARAMETER HasCredential
        Of er een account opgegeven was.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [System.Management.Automation.ErrorRecord]$ErrorRecord,

        [Parameter(Mandatory)]
        [string]$ComputerName,

        [bool]$IsLocal,

        [bool]$HasCredential
    )

    $text = $ErrorRecord.Exception.Message
    $code = $ErrorRecord.Exception.PSObject.Properties['ErrorCode']
    $accessDenied = ($code -and $code.Value -eq 5) -or $text -match 'Access is denied|Toegang geweigerd|Acc.s refus.'

    if ($text -match 'TrustedHosts') {
        return ("Deze pc vertrouwt {0} nog niet. Buiten een domein, of met een IP-adres, moet de server in TrustedHosts staan. In een PowerShell als administrator: Set-Item WSMan:\localhost\Client\TrustedHosts -Value '{0}' -Concatenate" -f $ComputerName)
    }
    if ($accessDenied -and $IsLocal -and -not $HasCredential) {
        return 'Toegang geweigerd. Start PowerShell als administrator: CertPilot leest de certificaten van deze pc via remoting, en dat vraagt adminrechten.'
    }
    if ($accessDenied) {
        return 'Toegang geweigerd. Heeft het account adminrechten op de server, en klopt het wachtwoord? Kies het account bij Account. In een domein: kijk op de server of Test-ComputerSecureChannel True geeft.'
    }
    if ($text -match 'Kerberos') {
        return 'Aanmelden met Kerberos mislukte. Gebruik de volledige naam van de server (server.domein), of het IP-adres met de server in TrustedHosts.'
    }
    'Aanmelden mislukte: {0}' -f $text
}

function Test-CPLocalComputer {
    <#
    .SYNOPSIS
        Geeft aan of een naam deze pc is: localhost, 127.0.0.1, ::1, . of de eigen computernaam.
    .PARAMETER ComputerName
        De naam of het adres.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$ComputerName
    )

    $ComputerName -in @('localhost', '127.0.0.1', '::1', '.', [Environment]::MachineName)
}

function Test-CPTcpPort {
    <#
    .SYNOPSIS
        Geeft aan of een TCP-poort binnen de tijd antwoordt.
    .PARAMETER ComputerName
        De naam of het adres.
    .PARAMETER Port
        De poort.
    .PARAMETER TimeoutMilliseconds
        Hoe lang er gewacht wordt.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$ComputerName,

        [Parameter(Mandatory)]
        [ValidateRange(1, 65535)]
        [int]$Port,

        [int]$TimeoutMilliseconds = 2000
    )

    $client = [System.Net.Sockets.TcpClient]::new()
    try {
        $task = $client.ConnectAsync($ComputerName, $Port)
        $task.Wait($TimeoutMilliseconds) -and $client.Connected
    }
    catch {
        $false
    }
    finally {
        $client.Dispose()
    }
}
