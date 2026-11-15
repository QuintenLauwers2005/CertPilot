function Test-CPInventoryItem {
    <#
    .SYNOPSIS
        Controleert met het PSTypeName of een object uit Get-CPCertificateInventory komt.
    .DESCRIPTION
        Geeft $true terug voor een CertPilot.CertificateInventoryItem, ook als het via
        Export-Clixml en Import-Clixml is bewaard (dan begint het type met Deserialized.).
        Geeft anders een fout die alleen dit object overslaat, en $false.
    .PARAMETER TypeName
        De toegelaten types. Standaard alleen CertPilot.CertificateInventoryItem.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$InputObject,

        [ValidateNotNullOrEmpty()]
        [string[]]$TypeName = @('CertPilot.CertificateInventoryItem')
    )

    $typeNames = @()
    if ($null -ne $InputObject) {
        $typeNames = @($InputObject.PSObject.TypeNames)
    }
    foreach ($name in $TypeName) {
        if ($typeNames -contains $name -or $typeNames -contains ('Deserialized.' + $name)) {
            return $true
        }
    }

    $actualType = if ($typeNames) { $typeNames[0] } else { 'null' }
    $expected = if ($TypeName.Count -eq 1 -and $TypeName[0] -eq 'CertPilot.CertificateInventoryItem') {
        'een CertPilot.CertificateInventoryItem, zoals Get-CPCertificateInventory het teruggeeft'
    }
    else {
        'een ' + ($TypeName -join ' of een ')
    }
    $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
            [System.ArgumentException]::new(
                ('Invoer van het type {0} wordt overgeslagen. Verwacht {1}.' -f $actualType, $expected)
            ),
            'CertPilot.WrongInputType',
            [System.Management.Automation.ErrorCategory]::InvalidArgument,
            $InputObject
        ))
    $false
}
