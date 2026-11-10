function ConvertTo-CPBinding {
    <#
    .SYNOPSIS
        Maakt van een binding die een target teruggeeft een CertPilot.Binding.
    .DESCRIPTION
        Elke target geeft zijn bindings via deze functie terug, zodat
        Install-CPCertificate altijd hetzelfde soort object krijgt, voor elk doel.
        De eigenschappen die remoting toevoegt (PSComputerName, RunspaceId) vallen weg.
    #>
    [CmdletBinding()]
    [OutputType('CertPilot.Binding')]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$ComputerName
    )

    process {
        [PSCustomObject]@{
            PSTypeName         = 'CertPilot.Binding'
            ComputerName       = $ComputerName
            SiteName           = $InputObject.SiteName
            Protocol           = $InputObject.Protocol
            BindingInformation = $InputObject.BindingInformation
            Address            = $InputObject.Address
            Port               = [int]$InputObject.Port
            HostName           = $InputObject.HostName
            Thumbprint         = $InputObject.Thumbprint
        }
    }
}
