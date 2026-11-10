function Import-CPRemoteCertificate {
    <#
    .SYNOPSIS
        Importeert een PFX op een Windows-server: het certificaat in LocalMachine\My,
        de tussenliggende CA in LocalMachine\CA.
    .DESCRIPTION
        Het PFX gaat als bytes mee met Invoke-Command, versleuteld door de
        WinRM-sessie, en wordt op de server in het geheugen geimporteerd. Er komt
        dus nooit een PFX-bestand met een privesleutel op de schijf van de server.

        Voor er iets in een store komt, wordt gecontroleerd of het PFX precies een
        certificaat met sleutel bevat, met de verwachte thumbprint.

        De sleutel wordt niet exporteerbaar opgeslagen: ze kan van de server niet
        meer gekopieerd worden.
    .PARAMETER Session
        Een PSSession naar de server.
    .PARAMETER PfxPath
        Het PFX-bestand op deze pc, met de volledige keten.
    .PARAMETER PfxPassword
        Het wachtwoord van het PFX-bestand.
    .PARAMETER Thumbprint
        De thumbprint die het certificaat in het PFX moet hebben.
    .OUTPUTS
        Het aantal tussenliggende CA's dat geimporteerd werd.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object]$Session,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$PfxPath,

        [Parameter(Mandatory)]
        [securestring]$PfxPassword,

        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9A-Fa-f]{40}$')]
        [string]$Thumbprint
    )

    if (-not (Test-Path -LiteralPath $PfxPath -PathType Leaf)) {
        throw ('PFX-bestand niet gevonden: {0}' -f $PfxPath)
    }

    # Draait op de server, dus alleen syntax voor Windows PowerShell 5.1.
    $scriptBlock = {
        # CertPilot:import
        param([byte[]]$pfxBytes, [securestring]$password, $expectedThumbprint)
        $ErrorActionPreference = 'Stop'

        $plain = (New-Object System.Management.Automation.PSCredential ('pfx', $password)).GetNetworkCredential().Password
        # MachineKeySet: de sleutel hoort bij de computer, zodat IIS ze kan gebruiken.
        # PersistKeySet: de sleutel blijft bewaard. Niet Exportable: ze kan er niet meer uit.
        $flags = [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]'MachineKeySet, PersistKeySet'
        $collection = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2Collection
        $collection.Import($pfxBytes, $plain, $flags)

        $leaf = @($collection | Where-Object { $_.HasPrivateKey })
        if ($leaf.Count -ne 1) {
            throw ('Het PFX-bestand bevat {0} certificaten met een sleutel in plaats van 1.' -f $leaf.Count)
        }
        if ($leaf[0].Thumbprint -ne $expectedThumbprint) {
            throw ('Het PFX-bestand bevat {0} in plaats van {1}.' -f $leaf[0].Thumbprint, $expectedThumbprint)
        }

        $myStore = New-Object System.Security.Cryptography.X509Certificates.X509Store ('My', 'LocalMachine')
        $myStore.Open('ReadWrite')
        try { $myStore.Add($leaf[0]) } finally { $myStore.Close() }

        # Tussenliggende CA's (niet zelf ondertekend) naar Intermediate Certification Authorities.
        $intermediates = @($collection | Where-Object { -not $_.HasPrivateKey -and $_.Subject -ne $_.Issuer })
        $caStore = New-Object System.Security.Cryptography.X509Certificates.X509Store ('CA', 'LocalMachine')
        $caStore.Open('ReadWrite')
        try { foreach ($intermediate in $intermediates) { $caStore.Add($intermediate) } } finally { $caStore.Close() }

        $intermediates.Count
    }

    $pfxBytes = [System.IO.File]::ReadAllBytes($PfxPath)
    Invoke-Command -Session $Session -ScriptBlock $scriptBlock -ArgumentList $pfxBytes, $PfxPassword, $Thumbprint.ToUpperInvariant() -ErrorAction Stop
}
