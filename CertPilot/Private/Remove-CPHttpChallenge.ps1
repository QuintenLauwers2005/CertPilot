function Remove-CPHttpChallenge {
    <#
    .SYNOPSIS
        Verwijdert het bestand van een HTTP-01-challenge van een IIS-webserver.
    .DESCRIPTION
        Verwijdert .well-known\acme-challenge\<token> uit de map van de site met een
        http-binding op poort 80 voor deze naam. Blijft er daarna in acme-challenge
        alleen de web.config van CertPilot over, dan verdwijnt die map ook, en
        daarna .well-known als die leeg is. Een web.config die niet van CertPilot
        komt, of andere bestanden, blijven staan.

        Deze functie dient om op te ruimen, vaak in een finally-blok na een fout.
        Daarom gooit ze zelf geen fout: een bestand dat er niet meer is, is in orde,
        en een mislukte verwijdering geeft een waarschuwing en een regel in het log.
        Zo verbergt het opruimen nooit de oorspronkelijke fout.
    .PARAMETER ComputerName
        De webserver, bijvoorbeeld 192.168.56.20.
    .PARAMETER DnsName
        De naam waarvoor het certificaat is, bijvoorbeeld kritiek-01.certpilot.local.
    .PARAMETER Token
        Het token van de challenge, dus de bestandsnaam.
    .PARAMETER Credential
        Een account met adminrechten op de webserver.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$DnsName,

        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z0-9_-]+$')]
        [string]$Token,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty
    )

    # CertPilot:httpchallenge-remove - draait op de webserver, dus alleen syntax voor Windows PowerShell 5.1.
    $scriptBlock = {
        param($hostName, $fileName)
        $ErrorActionPreference = 'Stop'
        Import-Module -Name 'IISAdministration'

        $pattern = '^[^:]*:80:' + [regex]::Escape($hostName) + '$'
        $site = @(Get-IISSite | Where-Object {
                @($_.Bindings | Where-Object { $_.Protocol -eq 'http' -and $_.BindingInformation -match $pattern }).Count -gt 0
            }) | Select-Object -First 1
        if (-not $site) {
            return 'geen site gevonden, niets te doen'
        }

        $root = [Environment]::ExpandEnvironmentVariables($site.Applications['/'].VirtualDirectories['/'].PhysicalPath)
        $wellKnown = Join-Path -Path $root -ChildPath '.well-known'
        $folder = Join-Path -Path $wellKnown -ChildPath 'acme-challenge'
        $file = Join-Path -Path $folder -ChildPath $fileName

        if (-not (Test-Path -LiteralPath $file)) {
            return 'bestand bestond niet meer'
        }
        Remove-Item -LiteralPath $file -Force

        # Opruimen van wat Add-CPHttpChallenge aanmaakte, maar alleen als er niets anders staat.
        $configPath = Join-Path -Path $folder -ChildPath 'web.config'
        $others = @(Get-ChildItem -LiteralPath $folder -Force | Where-Object { $_.Name -ne 'web.config' })
        $ours = (Test-Path -LiteralPath $configPath) -and ((Get-Content -LiteralPath $configPath -Raw) -match 'CertPilot: voor HTTP-01')
        if ($others.Count -eq 0 -and ($ours -or -not (Test-Path -LiteralPath $configPath))) {
            Remove-Item -LiteralPath $folder -Recurse -Force
            if (@(Get-ChildItem -LiteralPath $wellKnown -Force).Count -eq 0) {
                Remove-Item -LiteralPath $wellKnown -Force
            }
            return 'verwijderd, met de map'
        }
        'verwijderd'
    }

    if (-not $PSCmdlet.ShouldProcess(('{0} op {1}' -f $DnsName, $ComputerName), 'HTTP-01-challenge verwijderen')) {
        return
    }

    $invokeParameters = @{
        ComputerName = $ComputerName
        ScriptBlock  = $scriptBlock
        ArgumentList = $DnsName, $Token
        ErrorAction  = 'Stop'
    }
    if ($Credential -ne [System.Management.Automation.PSCredential]::Empty) {
        $invokeParameters.Credential = $Credential
    }

    try {
        $outcome = Invoke-Command @invokeParameters | Select-Object -Last 1
        Write-CPLog -Level Info -Message ('HTTP-01-challenge voor {0} op {1}: {2}' -f $DnsName, $ComputerName, $outcome)
    }
    catch {
        # TrimEnd: de foutmelding van Windows eindigt vaak al op een punt.
        $message = 'HTTP-01-challenge voor {0} kon niet verwijderd worden van {1}: {2}. Verwijder .well-known\acme-challenge\{3} met de hand.' -f `
            $DnsName, $ComputerName, $_.Exception.Message.TrimEnd('.'), $Token
        Write-CPLog -Level Warning -Message $message
        Write-Warning $message
    }
}
