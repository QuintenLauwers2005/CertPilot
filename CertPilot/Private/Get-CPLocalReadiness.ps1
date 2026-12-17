function Get-CPLocalReadiness {
    <#
    .SYNOPSIS
        Kijkt zonder remoting na of deze pc klaar is om als server (localhost) te dienen.
    .DESCRIPTION
        Voor wie CertPilot zonder labo gebruikt. Drie dingen, die het venster toont
        zodra localhost in de lijst met servers staat:

          - IsAdmin: draait deze PowerShell als administrator? Nodig om via remoting
            de certificaten van deze pc te lezen en te installeren;
          - Remoting: antwoordt WinRM op poort 5985 van deze pc?
          - IIS: staat IIS (de dienst W3SVC) op deze pc? Zonder IIS zijn er geen websites.

        Er wordt niets veranderd, en er is geen adminrecht voor nodig.
    .OUTPUTS
        PSCustomObject met IsAdmin, Remoting en IIS.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param()

    $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    [PSCustomObject]@{
        PSTypeName = 'CertPilot.LocalReadiness'
        IsAdmin    = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        Remoting   = Test-CPTcpPort -ComputerName 'localhost' -Port 5985 -TimeoutMilliseconds 1000
        IIS        = $null -ne (Get-Service -Name 'W3SVC' -ErrorAction SilentlyContinue)
    }
}

function Enable-CPLocalRemoting {
    <#
    .SYNOPSIS
        Zet PowerShell-remoting aan op deze pc, na de vraag van Windows om toestemming (UAC).
    .DESCRIPTION
        Start Windows PowerShell als administrator met Enable-PSRemoting
        -SkipNetworkProfileCheck -Force. Bewust Windows PowerShell: Invoke-Command
        zonder ConfigurationName verbindt met het eindpunt Microsoft.PowerShell, en
        dat is Windows PowerShell 5.1, net zoals op de servers.

        Wat Enable-PSRemoting verandert: de dienst WinRM start, en start voortaan
        automatisch; er komt een listener op poort 5985 en een regel in de firewall
        (op een openbaar netwerk alleen voor het eigen subnet); en op Windows 10 en 11
        zet het LocalAccountTokenFilterPolicy op 1. De README legt uit hoe je dat
        terugdraait.

        Weigert de gebruiker de vraag van Windows, dan verandert er niets.
    .OUTPUTS
        PSCustomObject met Success en Message.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([PSCustomObject])]
    param()

    $result = [PSCustomObject]@{
        PSTypeName = 'CertPilot.LocalRemotingResult'
        Success    = $false
        Message    = ''
    }
    if (-not $PSCmdlet.ShouldProcess('deze pc', 'Remoting aanzetten met Enable-PSRemoting')) {
        $result.Message = 'Niets veranderd.'
        return $result
    }

    # Gecodeerd meegeven, zodat er geen aanhalingstekens tussen twee shells moeten.
    $command = 'try { Enable-PSRemoting -SkipNetworkProfileCheck -Force -ErrorAction Stop; exit 0 } catch { exit 1 }'
    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($command))
    try {
        $process = Start-Process -FilePath 'powershell.exe' -Verb RunAs -WindowStyle Hidden -Wait -PassThru -ErrorAction Stop `
            -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $encoded
    }
    catch {
        if (Test-CPUserCancelled -Exception $_.Exception) {
            $result.Message = 'Geannuleerd: Windows kreeg geen toestemming. Er is niets veranderd.'
        }
        else {
            $result.Message = 'Remoting aanzetten lukte niet: {0}' -f $_.Exception.Message
            Write-CPLog -Level Warning -Message $result.Message
        }
        return $result
    }

    if ($process.ExitCode -eq 0) {
        $result.Success = $true
        $result.Message = 'Remoting staat aan op deze pc.'
        Write-CPLog -Level Info -Message 'Remoting aangezet op deze pc (Enable-PSRemoting).'
    }
    else {
        $result.Message = 'Enable-PSRemoting gaf een fout (code {0}). Voer het zelf uit in Windows PowerShell als administrator, dan zie je de melding.' -f $process.ExitCode
        Write-CPLog -Level Warning -Message $result.Message
    }
    $result
}

function Test-CPUserCancelled {
    <#
    .SYNOPSIS
        Geeft aan of een fout van Start-Process -Verb RunAs betekent dat de gebruiker de vraag van Windows (UAC) weigerde.
    .PARAMETER Exception
        De fout. De oorzaak kan dieper zitten, in InnerException.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [System.Exception]$Exception
    )

    $current = $Exception
    while ($current) {
        # 1223 is ERROR_CANCELLED: de gebruiker koos Nee.
        if ($current -is [System.ComponentModel.Win32Exception] -and $current.NativeErrorCode -eq 1223) {
            return $true
        }
        $current = $current.InnerException
    }
    $Exception.Message -match 'canceled by the user|geannuleerd door de gebruiker'
}
