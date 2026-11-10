function Get-CPCertificateInventory {
    <#
    .SYNOPSIS
        Maakt een inventaris van de certificaten op een of meer servers, met de IIS-sites die ze gebruiken.

    .DESCRIPTION
        Haalt via PowerShell remoting de certificaten uit Cert:\LocalMachine\My en de
        IIS-bindings op, en koppelt ze aan elkaar op thumbprint. Alle servers worden in
        een keer en dus parallel bevraagd, ook als ze via de pipeline binnenkomen.

        Per certificaat volgt een object van het type CertPilot.CertificateInventoryItem.
        Een certificaat zonder binding heeft een lege lijst bij Sites: het wordt door
        geen enkele site gebruikt. Een server die niet bereikbaar is, houdt de andere
        niet tegen; ze wordt gemeld en gelogd.

    .PARAMETER ComputerName
        Een of meer servers om te inventariseren. Aanvaardt ook pipeline-invoer, en
        objecten met een eigenschap Name of DNSHostName, zoals die van Get-ADComputer.
        Zonder deze parameter komen de servers uit Servers in de configuratie.

    .PARAMETER Credential
        Account om mee aan te melden op de servers. Zonder deze parameter wordt het
        huidige account gebruikt.

    .PARAMETER ConfigurationPath
        Een configuratiebestand, voor Servers als -ComputerName ontbreekt.
        Standaard Config\CertPilot.psd1 in de module.

    .EXAMPLE
        Get-CPCertificateInventory -Credential $cred

        Inventariseert de servers uit de configuratie.

    .EXAMPLE
        Get-CPCertificateInventory -ComputerName WEB1

        Toont de certificaten op WEB1 en de sites die ze gebruiken.

    .EXAMPLE
        'WEB1', 'WEB2' | Get-CPCertificateInventory -Credential (Get-Credential)

        Bevraagt WEB1 en WEB2 tegelijk, met een ander account.

    .EXAMPLE
        Get-CPCertificateInventory -ComputerName WEB1 | Where-Object { $_.Sites.Count -eq 0 }

        Toont de certificaten die door geen enkele site gebruikt worden.

    .OUTPUTS
        CertPilot.CertificateInventoryItem

    .NOTES
        Vereist op de servers: PowerShell remoting (WinRM), een account met adminrechten
        en voor de bindings de module IISAdministration. Zonder IIS volgen alleen de
        certificaten, met lege Sites.
    #>
    [CmdletBinding()]
    [OutputType('CertPilot.CertificateInventoryItem')]
    param(
        [Parameter(Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('Name', 'DNSHostName')]
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty,

        [ValidateNotNullOrEmpty()]
        [string]$ConfigurationPath
    )

    begin {
        $servers = New-Object -TypeName 'System.Collections.Generic.List[string]'
    }

    process {
        # Alleen verzamelen: zo gaan alle servers samen naar Invoke-Command en worden
        # ze parallel bevraagd in plaats van een voor een.
        foreach ($name in $ComputerName) {
            $servers.Add($name)
        }
    }

    end {
        if ($servers.Count -eq 0) {
            # Een lege pipeline, bijvoorbeeld een filter dat niets overhield, mag niet
            # stilletjes alle servers uit de configuratie bevragen.
            if ($MyInvocation.ExpectingInput) {
                Write-Warning 'Geen servers ontvangen via de pipeline; er is niets geinventariseerd.'
                return
            }

            $configurationParameters = @{}
            if ($PSBoundParameters.ContainsKey('ConfigurationPath')) {
                $configurationParameters.Path = $ConfigurationPath
            }
            try {
                $configuration = Import-CPConfiguration @configurationParameters
            }
            catch {
                throw ('Geef -ComputerName op, of zet Servers in de configuratie. {0}' -f $_.Exception.Message)
            }
            Write-Verbose ('Servers uit {0}' -f $configuration.Path)
            foreach ($name in $configuration.Servers) {
                $servers.Add($name)
            }
        }

        $targets = @($servers | Sort-Object -Unique)
        Write-CPLog -Message ('Inventaris gestart voor {0} server(s): {1}' -f $targets.Count, ($targets -join ', '))

        $remoteParameters = @{ ComputerName = $targets }
        if ($Credential -ne [System.Management.Automation.PSCredential]::Empty) {
            $remoteParameters.Credential = $Credential
        }

        $records = @(Get-CPRemoteCertificateData @remoteParameters)

        # Eerst opvangen en dan teruggeven: in een pipeline met ForEach-Object komen de
        # waarschuwingen van Join-CPCertificateBinding niet in -WarningVariable terecht.
        $items = Join-CPCertificateBinding -InputObject $records
        $count = @($items).Count

        Write-CPLog -Message ('Inventaris klaar: {0} certificaat/certificaten gevonden.' -f $count)
        foreach ($item in $items) {
            $item
        }
    }
}
