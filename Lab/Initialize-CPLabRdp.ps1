#Requires -Version 5.1
#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Zet Remote Desktop klaar als tweede target voor CertPilot (extra 6).

.DESCRIPTION
    Zet Remote Desktop en de firewallregel ervoor aan, maakt een self-signed
    certificaat voor de naam van deze server in LocalMachine\My en laat RDP dat
    certificaat gebruiken. Het certificaat vervalt standaard binnen 10 dagen, zodat
    CertPilot het als Waarschuwing ziet en het kan vernieuwen.

    NLA (Network Level Authentication) blijft zoals het staat; het script toont
    alleen of het aan staat.

    Bestaat het labcertificaat al, dan wordt er geen nieuw gemaakt, tenzij met
    -Reset. Het script is bedoeld voor WEB1 in het labo.

.PARAMETER Reset
    Verwijdert eerst de certificaten voor deze naam met FriendlyName
    CertPilot-Lab-RDP, en die welke CertPilot voor deze naam bij de labo-CA
    (CertPilot-Lab-CA) aanvroeg. Maakt daarna een nieuw labcertificaat.

.PARAMETER HostName
    De naam in het certificaat. Standaard de volledige naam van deze server,
    bijvoorbeeld WEB1.certpilot.local.

.PARAMETER DaysUntilExpiry
    Binnen hoeveel dagen het certificaat vervalt. Standaard 10.

.EXAMPLE
    .\Initialize-CPLabRdp.ps1

    Zet RDP aan en geeft het een labcertificaat, als dat er nog niet is.

.EXAMPLE
    .\Initialize-CPLabRdp.ps1 -Reset -DaysUntilExpiry 5

    Begint opnieuw met een certificaat dat binnen 5 dagen vervalt (Kritiek).

.OUTPUTS
    Een PSCustomObject met HostName, Thumbprint, NotAfter, Port, NlaEnabled en Result.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [switch]$Reset,

    [ValidateNotNullOrEmpty()]
    [string]$HostName = ('{0}.{1}' -f $env:COMPUTERNAME, (Get-CimInstance -ClassName Win32_ComputerSystem).Domain),

    [ValidateRange(-365, 3650)]
    [int]$DaysUntilExpiry = 10
)

$ErrorActionPreference = 'Stop'
if (-not $PSBoundParameters.ContainsKey('InformationAction')) {
    $InformationPreference = 'Continue'
}

$friendlyName = 'CertPilot-Lab-RDP'
$certStorePath = 'Cert:\LocalMachine\My'
$terminalServerKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
$rdpTcpKey = Join-Path -Path $terminalServerKey -ChildPath 'WinStations\RDP-Tcp'
$subject = 'CN={0}' -f $HostName

# 1. Remote Desktop en de firewallregel aanzetten.
if ((Get-ItemProperty -LiteralPath $terminalServerKey).fDenyTSConnections -ne 0) {
    if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Remote Desktop aanzetten')) {
        Set-ItemProperty -LiteralPath $terminalServerKey -Name 'fDenyTSConnections' -Value 0
        Write-Information 'Remote Desktop staat nu aan.'
    }
}
else {
    Write-Information 'Remote Desktop stond al aan.'
}
# De groep op zijn resource-naam, zodat het ook werkt op een Windows in een andere taal.
$rules = @(Get-NetFirewallRule -Group '@FirewallAPI.dll,-28752' -ErrorAction SilentlyContinue)
if ($rules.Count -eq 0) {
    Write-Warning 'De firewallregels voor Remote Desktop werden niet gevonden.'
}
elseif (@($rules | Where-Object { $_.Enabled -ne 'True' }).Count -gt 0 -and
    $PSCmdlet.ShouldProcess('Remote Desktop', 'Firewallregels aanzetten')) {
    $rules | Enable-NetFirewallRule
    Write-Information 'De firewallregels voor Remote Desktop staan nu aan.'
}

# 2. Bij -Reset de vorige labcertificaten voor deze naam verwijderen.
if ($Reset) {
    $old = @(Get-ChildItem -Path $certStorePath | Where-Object {
            $_.Subject -eq $subject -and ($_.FriendlyName -eq $friendlyName -or $_.Issuer -like '*CertPilot-Lab-CA*')
        })
    foreach ($certificate in $old) {
        if ($PSCmdlet.ShouldProcess(('{0} ({1})' -f $certificate.Subject, $certificate.Thumbprint), 'Certificaat verwijderen')) {
            Remove-Item -LiteralPath $certificate.PSPath -DeleteKey
            Write-Information ('Certificaat {0} is verwijderd.' -f $certificate.Thumbprint)
        }
    }
}

# 3. Het labcertificaat maken, als het er nog niet is.
$certificate = Get-ChildItem -Path $certStorePath |
    Where-Object { $_.Subject -eq $subject -and $_.FriendlyName -eq $friendlyName } |
    Sort-Object -Property NotAfter -Descending |
    Select-Object -First 1
$result = 'Overgeslagen'
if (-not $certificate -or ($Reset -and $WhatIfPreference)) {
    if ($PSCmdlet.ShouldProcess($HostName, 'Self-signed certificaat voor RDP aanmaken')) {
        $notAfter = (Get-Date).AddDays($DaysUntilExpiry)
        $certificate = New-SelfSignedCertificate -DnsName $HostName -NotBefore $notAfter.AddDays(-365) -NotAfter $notAfter `
            -FriendlyName $friendlyName -CertStoreLocation $certStorePath
        $result = 'Aangemaakt'
        Write-Information ('Certificaat {0} is geldig tot {1}.' -f $certificate.Thumbprint, $notAfter)
    }
    else {
        $result = 'Gesimuleerd'
    }
}

if ($certificate -and $result -ne 'Gesimuleerd') {
    # 4. De dienst TermService draait als NETWORK SERVICE en moet de private sleutel kunnen lezen.
    $rsa = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($certificate)
    $keyPath = if ($rsa -is [System.Security.Cryptography.RSACng]) {
        Join-Path -Path $env:ProgramData -ChildPath ('Microsoft\Crypto\Keys\{0}' -f $rsa.Key.UniqueName)
    }
    else {
        Join-Path -Path $env:ProgramData -ChildPath ('Microsoft\Crypto\RSA\MachineKeys\{0}' -f $rsa.CspKeyContainerInfo.UniqueKeyContainerName)
    }
    if ($PSCmdlet.ShouldProcess($keyPath, 'Leesrecht voor NETWORK SERVICE op de private sleutel')) {
        $acl = Get-Acl -LiteralPath $keyPath
        $networkService = New-Object System.Security.Principal.SecurityIdentifier ('S-1-5-20')
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule ($networkService, 'Read', 'Allow')
        $acl.AddAccessRule($rule)
        Set-Acl -LiteralPath $keyPath -AclObject $acl
    }

    # 5. RDP dit certificaat laten gebruiken.
    $setting = Get-CimInstance -Namespace 'root\cimv2\TerminalServices' -ClassName 'Win32_TSGeneralSetting' -Filter "TerminalName='RDP-Tcp'"
    if ($setting.SSLCertificateSHA1Hash -ne $certificate.Thumbprint) {
        if ($PSCmdlet.ShouldProcess('RDP-Tcp', ('Certificaat {0} gebruiken' -f $certificate.Thumbprint))) {
            Set-CimInstance -InputObject $setting -Property @{ SSLCertificateSHA1Hash = $certificate.Thumbprint }
            Write-Information ('RDP gebruikt nu certificaat {0}.' -f $certificate.Thumbprint)
        }
    }
    else {
        Write-Information ('RDP gebruikte certificaat {0} al.' -f $certificate.Thumbprint)
    }
}

$rdpTcp = Get-ItemProperty -LiteralPath $rdpTcpKey
$port = if ($rdpTcp.PortNumber) { [int]$rdpTcp.PortNumber } else { 3389 }
$nla = $rdpTcp.UserAuthentication -eq 1
Write-Information ('Poort {0}, NLA {1}.' -f $port, $(if ($nla) { 'aan' } else { 'uit' }))
Write-Information ('Om vanaf je pc te verbinden: zet "<IP-van-deze-server> {0}" in het hosts-bestand, of gebruik DC1 als DNS-server.' -f $HostName)

[PSCustomObject]@{
    HostName   = $HostName
    Thumbprint = if ($certificate) { $certificate.Thumbprint } else { $null }
    NotAfter   = if ($certificate) { $certificate.NotAfter } else { $null }
    Port       = $port
    NlaEnabled = $nla
    Result     = $result
}
