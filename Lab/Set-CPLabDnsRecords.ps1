#Requires -Version 5.1
<#
.SYNOPSIS
    Maakt op DC1 een A-record per labosite, voor HTTP-01 (extra 3).

.DESCRIPTION
    Voor HTTP-01 haalt de CA een bestand op via http://<naam>/.well-known/acme-challenge/.
    De container van step-ca zoekt namen op via DC1 (--dns 192.168.56.10) en kent
    het hosts-bestand van deze pc niet. Daarom heeft elke labosite een A-record
    nodig dat naar WEB1 wijst.

    Het script voert de opdrachten uit op DC1 via Invoke-Command, omdat er op deze
    pc geen RSAT (module DnsServer) is. Initialize-CPLab.ps1 kan dit niet doen: dat
    draait op WEB1, en van daar kan een sessie niet verder naar DC1 (double hop).

    Een record dat al naar WebServerIP wijst, wordt overgeslagen, zodat het script
    veilig opnieuw kan worden uitgevoerd. Een record dat naar een ander adres wijst,
    blijft onaangeroerd en wordt gemeld. De records blijven staan na
    Initialize-CPLab.ps1 -Reset; ze hangen niet af van de certificaten.

    Dit is een hulpscript voor het labo, geen onderdeel van de module CertPilot.

.PARAMETER Remove
    Verwijdert de A-records van de labosites, maar alleen als ze naar WebServerIP wijzen.

.PARAMETER ZoneName
    De DNS-zone op DC1.

.PARAMETER DnsServer
    De DNS-server waarop de records komen.

.PARAMETER WebServerIP
    Het adres van WEB1, waar de records naar wijzen.

.PARAMETER AccountFile
    Het bestand met het account voor DC1, gemaakt met Export-Clixml.

.EXAMPLE
    .\Lab\Set-CPLabDnsRecords.ps1

    Maakt de 15 A-records aan die nog niet bestaan.

.EXAMPLE
    .\Lab\Set-CPLabDnsRecords.ps1 -Remove -WhatIf

    Toont welke records verwijderd zouden worden, zonder iets te wijzigen.

.OUTPUTS
    PSCustomObject per naam, met Name, HostName, Address, Result en Error. Result is
    Aangemaakt, Overgeslagen, Verwijderd, Niet gevonden, Ander adres, Mislukt of Gesimuleerd.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [switch]$Remove,

    [ValidateNotNullOrEmpty()]
    [string]$ZoneName = 'certpilot.local',

    [ValidateNotNullOrEmpty()]
    [string]$DnsServer = '192.168.56.10',

    [ipaddress]$WebServerIP = '192.168.56.20',

    [string]$AccountFile = (Join-Path -Path $env:LOCALAPPDATA -ChildPath 'CertPilot-lab\dc1-credential.xml')
)

$ErrorActionPreference = 'Stop'

# Dezelfde 15 namen als in Initialize-CPLab.ps1. Pas beide lijsten samen aan.
$siteNames = @(
    'vervallen-01', 'vervallen-02', 'vervallen-03',
    'kritiek-01', 'kritiek-02', 'kritiek-03',
    'waarschuwing-01', 'waarschuwing-02', 'waarschuwing-03', 'waarschuwing-04',
    'ok-01', 'ok-02', 'ok-03', 'ok-04', 'ok-05'
)

if (-not (Test-Path -LiteralPath $AccountFile -PathType Leaf)) {
    throw ('Accountbestand niet gevonden: {0}. Maak het aan met Get-Credential | Export-Clixml.' -f $AccountFile)
}
$credential = Import-Clixml -LiteralPath $AccountFile

$action = if ($Remove) { 'A-record verwijderen' } else { 'A-record aanmaken' }
$address = $WebServerIP.ToString()
$selected = @(
    foreach ($name in $siteNames) {
        if ($PSCmdlet.ShouldProcess(('{0}.{1} -> {2} op {3}' -f $name, $ZoneName, $address, $DnsServer), $action)) {
            $name
        }
    }
)

if ($selected.Count -eq 0) {
    $results = @(
        foreach ($name in $siteNames) {
            [PSCustomObject]@{ Name = $name; HostName = '{0}.{1}' -f $name, $ZoneName; Address = $address; Result = 'Gesimuleerd'; Error = $null }
        }
    )
}
else {
    # CertPilot:dnsrecords - draait op DC1.
    $remoteScript = {
        param([string[]]$Names, [string]$Zone, [string]$Address, [bool]$RemoveRecords)

        foreach ($name in $Names) {
            $result = 'Mislukt'
            $problem = $null
            try {
                $existing = @(Get-DnsServerResourceRecord -ZoneName $Zone -Name $name -RRType A -ErrorAction SilentlyContinue)
                $matching = @($existing | Where-Object { $_.RecordData.IPv4Address.ToString() -eq $Address })
                $other = @($existing | Where-Object { $_.RecordData.IPv4Address.ToString() -ne $Address })

                if ($RemoveRecords) {
                    if ($matching.Count -gt 0) {
                        $matching | Remove-DnsServerResourceRecord -ZoneName $Zone -Force -ErrorAction Stop
                        $result = 'Verwijderd'
                    }
                    else {
                        $result = 'Niet gevonden'
                    }
                }
                elseif ($matching.Count -gt 0) {
                    $result = 'Overgeslagen'
                }
                elseif ($other.Count -gt 0) {
                    $result = 'Ander adres'
                    $problem = 'wijst al naar {0}; niet aangepast' -f (($other | ForEach-Object { $_.RecordData.IPv4Address }) -join ', ')
                }
                else {
                    Add-DnsServerResourceRecordA -ZoneName $Zone -Name $name -IPv4Address $Address -ErrorAction Stop
                    $result = 'Aangemaakt'
                }
            }
            catch {
                $problem = $_.Exception.Message
            }
            [PSCustomObject]@{ Name = $name; Result = $result; Error = $problem }
        }
    }

    $remote = @(Invoke-Command -ComputerName $DnsServer -Credential $credential -ScriptBlock $remoteScript `
            -ArgumentList $selected, $ZoneName, $address, $Remove.IsPresent)

    $results = @(
        foreach ($item in $remote) {
            [PSCustomObject]@{
                Name     = $item.Name
                HostName = '{0}.{1}' -f $item.Name, $ZoneName
                Address  = $address
                Result   = $item.Result
                Error    = $item.Error
            }
        }
    )
}

foreach ($label in 'Aangemaakt', 'Overgeslagen', 'Verwijderd', 'Niet gevonden', 'Ander adres', 'Mislukt', 'Gesimuleerd') {
    $count = @($results | Where-Object { $_.Result -eq $label }).Count
    if ($count -gt 0) {
        Write-Information ('{0}: {1}' -f $label, $count) -InformationAction Continue
    }
}

$results
