function Add-CPHttpChallenge {
    <#
    .SYNOPSIS
        Zet het bestand voor een HTTP-01-challenge op een IIS-webserver.
    .DESCRIPTION
        Zoekt op de webserver de site met een http-binding op poort 80 voor deze naam,
        en zet in de map van die site het bestand .well-known\acme-challenge\<token>
        met de waarde als inhoud. De CA haalt het op via
        http://<naam>/.well-known/acme-challenge/<token>.

        In dezelfde map komt een web.config, als die er nog niet is. Zonder dat
        bestand geeft IIS een 404 voor een bestand zonder extensie. De regel
        <remove fileExtension="." /> voorkomt een fout 500 als de site zelf al een
        mimeMap voor "." heeft.

        Het token mag alleen de tekens van base64url bevatten (A-Z, a-z, 0-9, - en _),
        zoals ACME voorschrijft. Zo kan een token nooit naar een bestand buiten de
        map wijzen. De waarde komt nooit in het log.
    .PARAMETER ComputerName
        De webserver, bijvoorbeeld 192.168.56.20.
    .PARAMETER DnsName
        De naam waarvoor het certificaat is, bijvoorbeeld kritiek-01.certpilot.local.
    .PARAMETER Token
        Het token van de challenge; het wordt de bestandsnaam.
    .PARAMETER Value
        De key authorization; die komt in het bestand.
    .PARAMETER Credential
        Een account met adminrechten op de webserver.
    .OUTPUTS
        Niets. Bij een fout volgt een duidelijke fout, en een regel in het log.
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

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Value,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential = [System.Management.Automation.PSCredential]::Empty
    )

    # CertPilot:httpchallenge-add - draait op de webserver, dus alleen syntax voor Windows PowerShell 5.1.
    $scriptBlock = {
        param($hostName, $fileName, $content)
        $ErrorActionPreference = 'Stop'
        Import-Module -Name 'IISAdministration'

        $pattern = '^[^:]*:80:' + [regex]::Escape($hostName) + '$'
        $site = @(Get-IISSite | Where-Object {
                @($_.Bindings | Where-Object { $_.Protocol -eq 'http' -and $_.BindingInformation -match $pattern }).Count -gt 0
            }) | Select-Object -First 1
        if (-not $site) {
            throw ('geen site met een http-binding op poort 80 voor {0}' -f $hostName)
        }

        $root = [Environment]::ExpandEnvironmentVariables($site.Applications['/'].VirtualDirectories['/'].PhysicalPath)
        $folder = Join-Path -Path $root -ChildPath '.well-known\acme-challenge'
        $null = New-Item -Path $folder -ItemType Directory -Force

        $configPath = Join-Path -Path $folder -ChildPath 'web.config'
        if (-not (Test-Path -LiteralPath $configPath)) {
            # De opmerking CertPilot laat Remove-CPHttpChallenge zien dat dit bestand van ons is.
            $config = @'
<?xml version="1.0" encoding="UTF-8"?>
<!-- CertPilot: voor HTTP-01, mag weg na de aanvraag -->
<configuration>
  <system.webServer>
    <staticContent>
      <remove fileExtension="." />
      <mimeMap fileExtension="." mimeType="text/plain" />
    </staticContent>
  </system.webServer>
</configuration>
'@
            [System.IO.File]::WriteAllText($configPath, $config)
        }

        # WriteAllText schrijft UTF-8 zonder BOM en zonder regeleinde: de CA vergelijkt exact.
        [System.IO.File]::WriteAllText((Join-Path -Path $folder -ChildPath $fileName), $content)
        $site.Name
    }

    if (-not $PSCmdlet.ShouldProcess(('{0} op {1}' -f $DnsName, $ComputerName), 'HTTP-01-challenge plaatsen')) {
        return
    }

    $invokeParameters = @{
        ComputerName = $ComputerName
        ScriptBlock  = $scriptBlock
        ArgumentList = $DnsName, $Token, $Value
        ErrorAction  = 'Stop'
    }
    if ($Credential -ne [System.Management.Automation.PSCredential]::Empty) {
        $invokeParameters.Credential = $Credential
    }

    try {
        $siteName = Invoke-Command @invokeParameters | Select-Object -Last 1
    }
    catch {
        $message = 'HTTP-01-challenge voor {0} kon niet geplaatst worden op {1}: {2}' -f $DnsName, $ComputerName, $_.Exception.Message
        Write-CPLog -Level Error -Message $message
        throw $message
    }

    Write-CPLog -Level Info -Message ('HTTP-01-challenge voor {0} geplaatst op {1}, in site {2}' -f $DnsName, $ComputerName, $siteName)
}
