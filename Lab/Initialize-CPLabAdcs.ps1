#Requires -Version 5.1
#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Zet AD CS klaar als tweede CA voor CertPilot (extra 7).

.DESCRIPTION
    Installeert de rol Active Directory Certificate Services en maakt van deze
    server een Enterprise Root CA. Controleert daarna of het sjabloon WebServer
    gepubliceerd is, en publiceert het anders.

    Een Enterprise CA staat in Active Directory: elk lid van het domein vertrouwt
    haar root automatisch (na een gpupdate), en de sjablonen bepalen wie wat mag
    aanvragen. Het sjabloon WebServer laat de naam in de aanvraag zelf kiezen; de
    groepen Domain Admins en Enterprise Admins mogen het aanvragen.

    Is de CA er al, dan verandert het script niets aan de CA zelf; het controleert
    alleen het sjabloon. Het script is bedoeld voor DC1 in het labo, en moet draaien
    als lid van Enterprise Admins.

    Neem eerst een snapshot: een CA op een domeincontroller verwijder je niet zomaar.
    Microsoft raadt een CA op een domeincontroller af; het labo heeft geen derde server.

.PARAMETER CAName
    De naam van de CA. Standaard CertPilot-Lab-AD-CA.

.PARAMETER Template
    Het sjabloon dat gepubliceerd moet zijn. Standaard WebServer.

.PARAMETER ValidityYears
    Hoelang het root-certificaat van de CA geldig is. Standaard 5 jaar.

.EXAMPLE
    .\Initialize-CPLabAdcs.ps1

    Installeert AD CS en de CA, en controleert het sjabloon WebServer.

.EXAMPLE
    .\Initialize-CPLabAdcs.ps1 -WhatIf

    Toont wat er zou gebeuren.

.OUTPUTS
    Een PSCustomObject met CAName, ConfigString, Template, CACertificate, NotAfter en Result.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidatePattern('^[A-Za-z0-9-]{1,64}$')]
    [string]$CAName = 'CertPilot-Lab-AD-CA',

    [ValidateNotNullOrEmpty()]
    [string]$Template = 'WebServer',

    [ValidateRange(1, 20)]
    [int]$ValidityYears = 5
)

$ErrorActionPreference = 'Stop'
if (-not $PSBoundParameters.ContainsKey('InformationAction')) {
    $InformationPreference = 'Continue'
}

# Zonder CIM: met -WhatIf zou het laden van die module elke alias als What if tonen.
$domain = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().DomainName
$configString = '{0}.{1}\{2}' -f $env:COMPUTERNAME, $domain, $CAName
$configurationKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\CertSvc\Configuration'
$result = 'Overgeslagen'

# 1. De rol installeren.
$feature = Get-WindowsFeature -Name 'ADCS-Cert-Authority'
if (-not $feature.Installed) {
    if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Rol AD CS (ADCS-Cert-Authority) installeren')) {
        $null = Install-WindowsFeature -Name 'ADCS-Cert-Authority' -IncludeManagementTools
        Write-Information 'De rol AD CS is geinstalleerd.'
    }
}
else {
    Write-Information 'De rol AD CS was al geinstalleerd.'
}

# 2. De CA inrichten, als er nog geen is.
$active = (Get-ItemProperty -LiteralPath $configurationKey -ErrorAction SilentlyContinue).Active
if (-not $active) {
    if ($PSCmdlet.ShouldProcess($configString, 'Enterprise Root CA inrichten')) {
        $null = Install-AdcsCertificationAuthority -CAType EnterpriseRootCA -CACommonName $CAName `
            -KeyLength 2048 -HashAlgorithmName SHA256 -ValidityPeriod Years -ValidityPeriodUnits $ValidityYears -Force
        $active = $CAName
        $result = 'Aangemaakt'
        Write-Information ('De CA {0} is ingericht.' -f $CAName)
    }
    else {
        $result = 'Gesimuleerd'
    }
}
elseif ($active -ne $CAName) {
    throw ('Op deze server staat al een andere CA: {0}. Geef -CAName {0} op, of gebruik een andere server.' -f $active)
}
else {
    Write-Information ('De CA {0} bestond al.' -f $CAName)
}

$caCertificate = $null
if ($result -ne 'Gesimuleerd') {
    # 3. De dienst moet draaien.
    $service = Get-Service -Name 'CertSvc'
    if ($service.Status -ne 'Running') {
        Start-Service -Name 'CertSvc'
        Write-Information 'De dienst CertSvc is gestart.'
    }
    # Vlak na het inrichten draait de dienst al, maar antwoordt de CA nog niet
    # ("RPC server is unavailable"). Wachten tot certutil -ping lukt.
    $deadline = (Get-Date).AddSeconds(60)
    do {
        $null = & certutil.exe -ping 2>&1
        $ready = $LASTEXITCODE -eq 0
        if (-not $ready) {
            Start-Sleep -Seconds 3
        }
    } until ($ready -or (Get-Date) -gt $deadline)
    if (-not $ready) {
        throw 'De CA antwoordt niet na 60 seconden (certutil -ping). Controleer de dienst CertSvc.'
    }

    # 4. Het sjabloon publiceren, als het er nog niet bij staat.
    Import-Module -Name 'ADCSAdministration'
    $published = @(Get-CATemplate | ForEach-Object Name)
    if ($published -notcontains $Template) {
        if ($PSCmdlet.ShouldProcess($CAName, ('Sjabloon {0} publiceren' -f $Template))) {
            Add-CATemplate -Name $Template -Force
            Write-Information ('Het sjabloon {0} is gepubliceerd.' -f $Template)
            if ($result -eq 'Overgeslagen') { $result = 'Bijgewerkt' }
        }
    }
    else {
        Write-Information ('Het sjabloon {0} was al gepubliceerd.' -f $Template)
    }

    # 5. Het root-certificaat van de CA, om te tonen en te vergelijken.
    $caCertificate = Get-ChildItem -Path 'Cert:\LocalMachine\My' |
        Where-Object { $_.Subject -like ('CN={0}*' -f $active) -and $_.Subject -eq $_.Issuer } |
        Sort-Object -Property NotAfter -Descending |
        Select-Object -First 1
}

Write-Information ('Configuratiestring voor CertPilot: {0}' -f $configString)
Write-Information 'WEB1 vertrouwt de root na "gpupdate /target:computer /force" of een herstart.'

[PSCustomObject]@{
    CAName        = $CAName
    ConfigString  = $configString
    Template      = $Template
    CACertificate = if ($caCertificate) { $caCertificate.Thumbprint } else { $null }
    NotAfter      = if ($caCertificate) { $caCertificate.NotAfter } else { $null }
    Result        = $result
}
