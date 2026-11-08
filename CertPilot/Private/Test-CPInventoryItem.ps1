function Test-CPInventoryItem {
    <#
    .SYNOPSIS
        Controleert met het PSTypeName of een object uit Get-CPCertificateInventory komt.
    .DESCRIPTION
        Geeft $true terug voor een CertPilot.CertificateInventoryItem, ook als het via
        Export-Clixml en Import-Clixml is bewaard (dan begint het type met Deserialized.).
        Geeft anders een fout die alleen dit object overslaat, en $false.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$InputObject
    )

    $typeNames = @()
    if ($null -ne $InputObject) {
        $typeNames = @($InputObject.PSObject.TypeNames)
    }
    if ($typeNames -contains 'CertPilot.CertificateInventoryItem' -or
        $typeNames -contains 'Deserialized.CertPilot.CertificateInventoryItem') {
        return $true
    }

    $actualType = if ($typeNames) { $typeNames[0] } else { 'null' }
    $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
            [System.ArgumentException]::new(
                ('Invoer van het type {0} wordt overgeslagen. Verwacht een CertPilot.CertificateInventoryItem, zoals Get-CPCertificateInventory het teruggeeft.' -f $actualType)
            ),
            'CertPilot.WrongInputType',
            [System.Management.Automation.ErrorCategory]::InvalidArgument,
            $InputObject
        ))
    $false
}
