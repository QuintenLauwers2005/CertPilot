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

    .PARAMETER Credential
        Account om mee aan te melden op de servers. Zonder deze parameter wordt het
        huidige account gebruikt.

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
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('Name', 'DNSHostName')]
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty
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
