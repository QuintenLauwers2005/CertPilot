<#
    Target: IIS op een Windows-server, via PowerShell remoting.

    Afspraak voor elk doel in deze map, zodat er later een ander doel bij kan
    (bijvoorbeeld RDP) zonder dat Install-CPCertificate verandert. Elk doel heeft
    twee vaste functies, die werken in een bestaande sessie naar de server:

      Get-CP<Naam>Binding -Session <sessie> [-Thumbprint <thumbprint>]
          Geeft de bindings die een certificaat gebruiken, als CertPilot.Binding.
          Met -Thumbprint alleen die van dat ene certificaat.

      Set-CP<Naam>Binding -Session <sessie> -OldThumbprint <oud> -NewThumbprint <nieuw>
          Zet elke binding van het oude certificaat om naar het nieuwe, in een keer.
          Geeft de omgezette bindings terug, als CertPilot.Binding.

    -Session heeft bewust geen type: zo kunnen de tests een nagebootste sessie
    meegeven. Install-CPCertificate geeft altijd een echte PSSession.
#>

function Get-CPIisBinding {
    <#
    .SYNOPSIS
        Geeft de IIS-bindings die een certificaat gebruiken.
    .PARAMETER Session
        Een PSSession naar de IIS-server.
    .PARAMETER Thumbprint
        Alleen de bindings van dit certificaat.
    .OUTPUTS
        CertPilot.Binding
    #>
    [CmdletBinding()]
    [OutputType('CertPilot.Binding')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object]$Session,

        [ValidatePattern('^[0-9A-Fa-f]{40}$')]
        [string]$Thumbprint
    )

    # Draait op de server, dus alleen syntax voor Windows PowerShell 5.1.
    $scriptBlock = {
        # CertPilot:get-binding
        param($thumbprint)
        $ErrorActionPreference = 'Stop'
        Import-Module -Name 'IISAdministration'

        foreach ($site in (Get-IISServerManager).Sites) {
            foreach ($binding in $site.Bindings) {
                if (-not $binding.CertificateHash) { continue }
                $hash = [System.BitConverter]::ToString($binding.CertificateHash) -replace '-', ''
                if ($thumbprint -and $hash -ne $thumbprint) { continue }

                $address = '*'; $port = 443; $hostName = ''
                if ($binding.BindingInformation -match '^(?<address>.*):(?<port>\d+):(?<host>[^:]*)$') {
                    $address = $Matches['address']; $port = [int]$Matches['port']; $hostName = $Matches['host']
                }
                [PSCustomObject]@{
                    SiteName           = $site.Name
                    Protocol           = $binding.Protocol
                    BindingInformation = $binding.BindingInformation
                    Address            = $address
                    Port               = $port
                    HostName           = $hostName
                    Thumbprint         = $hash
                }
            }
        }
    }

    $filter = if ($Thumbprint) { $Thumbprint.ToUpperInvariant() } else { $null }
    Invoke-Command -Session $Session -ScriptBlock $scriptBlock -ArgumentList $filter -ErrorAction Stop |
        ConvertTo-CPBinding -ComputerName $Session.ComputerName
}

function Set-CPIisBinding {
    <#
    .SYNOPSIS
        Zet elke HTTPS-binding van het oude certificaat om naar het nieuwe.
    .DESCRIPTION
        Gebruikt de ServerManager van IIS: alle bindings veranderen samen in een
        CommitChanges. Een binding verdwijnt dus nooit, ook niet even. Wordt er
        niets gevonden, dan wordt er ook niets bewaard.

        Om terug te zetten roep je dezelfde functie aan met de thumbprints omgedraaid.
    .PARAMETER Session
        Een PSSession naar de IIS-server.
    .PARAMETER OldThumbprint
        Het certificaat dat de bindings nu gebruiken.
    .PARAMETER NewThumbprint
        Het certificaat dat ze moeten gebruiken. Het moet al in LocalMachine\My staan.
    .OUTPUTS
        CertPilot.Binding, voor elke binding die omgezet is.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('CertPilot.Binding')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object]$Session,

        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9A-Fa-f]{40}$')]
        [string]$OldThumbprint,

        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9A-Fa-f]{40}$')]
        [string]$NewThumbprint
    )

    # Draait op de server, dus alleen syntax voor Windows PowerShell 5.1.
    $scriptBlock = {
        # CertPilot:set-binding
        param($fromThumbprint, $toThumbprint)
        $ErrorActionPreference = 'Stop'
        Import-Module -Name 'IISAdministration'

        $toHash = New-Object byte[] ($toThumbprint.Length / 2)
        for ($i = 0; $i -lt $toHash.Length; $i++) {
            $toHash[$i] = [Convert]::ToByte($toThumbprint.Substring($i * 2, 2), 16)
        }

        $manager = Get-IISServerManager
        $changed = foreach ($site in $manager.Sites) {
            foreach ($binding in $site.Bindings) {
                if ($binding.Protocol -ne 'https' -or -not $binding.CertificateHash) { continue }
                $current = [System.BitConverter]::ToString($binding.CertificateHash) -replace '-', ''
                if ($current -ne $fromThumbprint) { continue }

                $binding.CertificateHash = $toHash
                $binding.CertificateStoreName = 'My'

                $address = '*'; $port = 443; $hostName = ''
                if ($binding.BindingInformation -match '^(?<address>.*):(?<port>\d+):(?<host>[^:]*)$') {
                    $address = $Matches['address']; $port = [int]$Matches['port']; $hostName = $Matches['host']
                }
                [PSCustomObject]@{
                    SiteName           = $site.Name
                    Protocol           = $binding.Protocol
                    BindingInformation = $binding.BindingInformation
                    Address            = $address
                    Port               = $port
                    HostName           = $hostName
                    Thumbprint         = $toThumbprint
                }
            }
        }
        if (@($changed).Count -gt 0) {
            $manager.CommitChanges()
        }
        $changed
    }

    $from = $OldThumbprint.ToUpperInvariant()
    $to = $NewThumbprint.ToUpperInvariant()
    if (-not $PSCmdlet.ShouldProcess($Session.ComputerName, ('HTTPS-bindings van {0} omzetten naar {1}' -f $from, $to))) {
        return
    }

    Invoke-Command -Session $Session -ScriptBlock $scriptBlock -ArgumentList $from, $to -ErrorAction Stop |
        ConvertTo-CPBinding -ComputerName $Session.ComputerName
}
