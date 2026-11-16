<#
    Target: Remote Desktop op een Windows-server, via PowerShell remoting.

    Volgt dezelfde afspraak als IIS.ps1: Get-CPRdpBinding en Set-CPRdpBinding werken
    in een bestaande sessie en geven CertPilot.Binding-objecten terug. RDP heeft
    hoogstens een binding: het certificaat van de listener RDP-Tcp, in
    Win32_TSGeneralSetting. De binding heeft SiteName RDP en Protocol rdp, zoals in
    de inventaris.
#>

function Get-CPRdpBinding {
    <#
    .SYNOPSIS
        Geeft het certificaat dat Remote Desktop gebruikt, als binding.
    .PARAMETER Session
        Een PSSession naar de server.
    .PARAMETER Thumbprint
        Alleen als RDP dit certificaat gebruikt.
    .OUTPUTS
        CertPilot.Binding
    #>
    [CmdletBinding()]
    [OutputType('CertPilot.Binding')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object]$Session,

        [ValidatePattern('^[0-9A-Fa-f]{40}$')]
        [string]$Thumbprint
    )

    # Draait op de server, dus alleen syntax voor Windows PowerShell 5.1.
    $scriptBlock = {
        # CertPilot:get-rdp-binding
        param($thumbprint)
        $ErrorActionPreference = 'Stop'

        $setting = Get-CimInstance -Namespace 'root\cimv2\TerminalServices' -ClassName 'Win32_TSGeneralSetting' -Filter "TerminalName='RDP-Tcp'"
        $hash = if ($setting) { ([string]$setting.SSLCertificateSHA1Hash).ToUpperInvariant() } else { '' }
        if ($hash -and (-not $thumbprint -or $hash -eq $thumbprint)) {
            $port = 3389
            $winStation = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -ErrorAction SilentlyContinue
            if ($winStation -and $winStation.PortNumber) {
                $port = [int]$winStation.PortNumber
            }
            [PSCustomObject]@{
                SiteName           = 'RDP'
                Protocol           = 'rdp'
                BindingInformation = ('*:{0}:' -f $port)
                Address            = '*'
                Port               = $port
                HostName           = ''
                Thumbprint         = $hash
            }
        }
    }

    $filter = if ($Thumbprint) { $Thumbprint.ToUpperInvariant() } else { $null }
    Invoke-Command -Session $Session -ScriptBlock $scriptBlock -ArgumentList $filter -ErrorAction Stop |
        ConvertTo-CPBinding -ComputerName $Session.ComputerName
}

function Set-CPRdpBinding {
    <#
    .SYNOPSIS
        Laat Remote Desktop het nieuwe certificaat gebruiken, als het nu het oude gebruikt.
    .DESCRIPTION
        Verandert niets als RDP een ander certificaat gebruikt dan OldThumbprint: zo
        blijft een certificaat dat met de hand voor RDP gekozen werd, staan.

        De dienst TermService draait als NETWORK SERVICE en moet de private sleutel
        van het nieuwe certificaat kunnen lezen. Zonder dat recht valt RDP terug op
        zijn eigen zelfondertekende certificaat. Daarom krijgt NETWORK SERVICE eerst
        leesrecht op het sleutelbestand, en pas dan wordt het certificaat ingesteld.

        Om terug te zetten roep je dezelfde functie aan met de thumbprints omgedraaid.
    .PARAMETER Session
        Een PSSession naar de server.
    .PARAMETER OldThumbprint
        Het certificaat dat RDP nu gebruikt.
    .PARAMETER NewThumbprint
        Het certificaat dat RDP moet gebruiken. Het moet al in LocalMachine\My staan.
    .OUTPUTS
        CertPilot.Binding, als RDP omgezet is.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('CertPilot.Binding')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object]$Session,

        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9A-Fa-f]{40}$')]
        [string]$OldThumbprint,

        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9A-Fa-f]{40}$')]
        [string]$NewThumbprint
    )

    # Draait op de server, dus alleen syntax voor Windows PowerShell 5.1.
    $scriptBlock = {
        # CertPilot:set-rdp-binding
        param($fromThumbprint, $toThumbprint)
        $ErrorActionPreference = 'Stop'

        $setting = Get-CimInstance -Namespace 'root\cimv2\TerminalServices' -ClassName 'Win32_TSGeneralSetting' -Filter "TerminalName='RDP-Tcp'"
        if (-not $setting -or ([string]$setting.SSLCertificateSHA1Hash).ToUpperInvariant() -ne $fromThumbprint) {
            return
        }

        $certificatePath = 'Cert:\LocalMachine\My\{0}' -f $toThumbprint
        if (-not (Test-Path -LiteralPath $certificatePath)) {
            throw ('Certificaat {0} staat niet in LocalMachine\My.' -f $toThumbprint)
        }
        $certificate = Get-Item -LiteralPath $certificatePath

        # Het sleutelbestand: CNG in Crypto\Keys, de oudere CSP's in Crypto\RSA\MachineKeys.
        # Ook voor een CSP-sleutel geeft .NET een RSACng met Key.UniqueName; dat zegt dus
        # niet in welke map het bestand staat. Daarom beide mappen proberen.
        $key = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($certificate)
        if (-not $key) {
            $key = [System.Security.Cryptography.X509Certificates.ECDsaCertificateExtensions]::GetECDsaPrivateKey($certificate)
        }
        if (-not $key) {
            throw ('Certificaat {0} heeft geen private sleutel.' -f $toThumbprint)
        }
        $keyName = if ($key.PSObject.Properties['Key'] -and $key.Key.UniqueName) {
            $key.Key.UniqueName
        }
        else {
            $key.CspKeyContainerInfo.UniqueKeyContainerName
        }
        $candidates = @('Microsoft\Crypto\Keys', 'Microsoft\Crypto\RSA\MachineKeys') | ForEach-Object {
            Join-Path -Path (Join-Path -Path $env:ProgramData -ChildPath $_) -ChildPath $keyName
        }
        $keyPath = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        if (-not $keyPath) {
            throw ('Het sleutelbestand {0} van certificaat {1} werd niet gevonden in Crypto\Keys of Crypto\RSA\MachineKeys.' -f $keyName, $toThumbprint)
        }
        $acl = Get-Acl -LiteralPath $keyPath
        $networkService = New-Object System.Security.Principal.SecurityIdentifier ('S-1-5-20')
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule ($networkService, 'Read', 'Allow')))
        Set-Acl -LiteralPath $keyPath -AclObject $acl

        Set-CimInstance -InputObject $setting -Property @{ SSLCertificateSHA1Hash = $toThumbprint }

        $port = 3389
        $winStation = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -ErrorAction SilentlyContinue
        if ($winStation -and $winStation.PortNumber) {
            $port = [int]$winStation.PortNumber
        }
        [PSCustomObject]@{
            SiteName           = 'RDP'
            Protocol           = 'rdp'
            BindingInformation = ('*:{0}:' -f $port)
            Address            = '*'
            Port               = $port
            HostName           = ''
            Thumbprint         = $toThumbprint
        }
    }

    $from = $OldThumbprint.ToUpperInvariant()
    $to = $NewThumbprint.ToUpperInvariant()
    if (-not $PSCmdlet.ShouldProcess($Session.ComputerName, ('RDP-certificaat {0} vervangen door {1}' -f $from, $to))) {
        return
    }

    Invoke-Command -Session $Session -ScriptBlock $scriptBlock -ArgumentList $from, $to -ErrorAction Stop |
        ConvertTo-CPBinding -ComputerName $Session.ComputerName
}
