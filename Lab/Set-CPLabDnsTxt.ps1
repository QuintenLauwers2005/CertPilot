#Requires -Version 5.1
<#
.SYNOPSIS
    Maakt of verwijdert een TXT-record op DC1, voor DNS-01 met simple-acme (fase C).

.DESCRIPTION
    simple-acme roept dit script aan met zijn standaardargumenten:
        create {Identifier} {RecordName} {Token}
        delete {Identifier} {RecordName} {Token}

    Het script maakt het record aan op DC1 via Invoke-Command, omdat er op deze pc
    geen RSAT (module DnsServer) is. Bij delete verwijdert het alleen het record met
    deze waarde, zodat een andere lopende aanvraag niet gestoord wordt.

    Het account voor DC1 komt uit een bestand dat met Export-Clixml is gemaakt.
    Windows versleutelt het wachtwoord daarin met DPAPI: alleen dezelfde gebruiker
    op dezelfde pc kan het weer lezen.

    Dit is een hulpscript voor het labo, geen onderdeel van de module CertPilot.

.PARAMETER Action
    create of delete.

.PARAMETER Identifier
    De naam waarvoor het certificaat is, bijvoorbeeld wacs-test.certpilot.local.

.PARAMETER RecordName
    De volledige naam van het TXT-record, bijvoorbeeld _acme-challenge.wacs-test.certpilot.local.

.PARAMETER Token
    De waarde die in het TXT-record moet komen.

.PARAMETER ZoneName
    De DNS-zone op DC1.

.PARAMETER DnsServer
    De DNS-server waarop het record komt.

.PARAMETER AccountFile
    Het bestand met het account voor DC1, gemaakt met Export-Clixml.

.EXAMPLE
    .\Set-CPLabDnsTxt.ps1 create wacs-test.certpilot.local _acme-challenge.wacs-test.certpilot.local abc123

    Maakt het TXT-record aan, zoals simple-acme het zou aanroepen.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)]
    [ValidateSet('create', 'delete')]
    [string]$Action,

    [Parameter(Mandatory, Position = 1)]
    [string]$Identifier,

    [Parameter(Mandatory, Position = 2)]
    [string]$RecordName,

    [Parameter(Mandatory, Position = 3)]
    [string]$Token,

    [string]$ZoneName = 'certpilot.local',

    [string]$DnsServer = '192.168.56.10',

    [string]$AccountFile = (Join-Path -Path $env:LOCALAPPDATA -ChildPath 'CertPilot-lab\dc1-credential.xml')
)

$ErrorActionPreference = 'Stop'

try {
    $suffix = '.' + $ZoneName
    if (-not $RecordName.EndsWith($suffix, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw ('{0} valt niet onder de zone {1}.' -f $RecordName, $ZoneName)
    }
    # In de zone staat het record zonder de zonenaam erachter.
    $nodeName = $RecordName.Substring(0, $RecordName.Length - $suffix.Length)

    if (-not (Test-Path -LiteralPath $AccountFile -PathType Leaf)) {
        throw ('Accountbestand niet gevonden: {0}. Maak het aan met Get-Credential | Export-Clixml.' -f $AccountFile)
    }
    $credential = Import-Clixml -LiteralPath $AccountFile

    Write-Output ('{0} TXT {1} voor {2} op {3}' -f $Action, $RecordName, $Identifier, $DnsServer)

    # PSScriptAnalyzer ziet $using:Token niet als gebruik van de parameter.
    $txtValue = $Token

    Invoke-Command -ComputerName $DnsServer -Credential $credential -ScriptBlock {
        $ErrorActionPreference = 'Stop'
        if ($using:Action -eq 'create') {
            Add-DnsServerResourceRecord -ZoneName $using:ZoneName -Txt -Name $using:nodeName -DescriptiveText $using:txtValue `
                -TimeToLive ([timespan]::FromSeconds(10))
        }
        else {
            $zone = $using:ZoneName
            $value = $using:txtValue
            Get-DnsServerResourceRecord -ZoneName $zone -Name $using:nodeName -RRType Txt -ErrorAction SilentlyContinue |
                Where-Object { $_.RecordData.DescriptiveText -eq $value } |
                Remove-DnsServerResourceRecord -ZoneName $zone -Force
        }
    }

    Write-Output 'Klaar.'
    exit 0
}
catch {
    # Een exit code verschillend van 0 vertelt simple-acme dat het script mislukte.
    Write-Error -Message ('Set-CPLabDnsTxt mislukt: {0}' -f $_.Exception.Message) -ErrorAction Continue
    exit 1
}
