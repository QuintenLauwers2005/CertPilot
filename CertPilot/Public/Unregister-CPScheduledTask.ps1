function Unregister-CPScheduledTask {
    <#
    .SYNOPSIS
        Verwijdert een geplande taak die met Register-CPScheduledTask gemaakt is.

    .DESCRIPTION
        Verwijdert alleen taken in de map \CertPilot\ van Taakplanner. Bestaat de
        taak niet, dan volgt een waarschuwing en geen fout.

    .PARAMETER TaskName
        De naam van de taak in de map \CertPilot\.

    .EXAMPLE
        Unregister-CPScheduledTask

        Verwijdert de taak "CertPilot vernieuwing".

    .EXAMPLE
        Unregister-CPScheduledTask -TaskName 'CertPilot test' -WhatIf

        Toont welke taak verwijderd zou worden.

    .EXAMPLE
        Get-ScheduledTask -TaskPath '\CertPilot\' | ForEach-Object { Unregister-CPScheduledTask -TaskName $_.TaskName }

        Verwijdert alle taken van CertPilot.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([void])]
    param(
        [ValidateNotNullOrEmpty()]
        [ValidatePattern('^[^\\/:*?"<>|]+$')]
        [string]$TaskName = 'CertPilot vernieuwing'
    )

    $taskPath = '\CertPilot\'
    $task = Get-ScheduledTask -TaskPath $taskPath -TaskName $TaskName -ErrorAction SilentlyContinue
    if (-not $task) {
        Write-Warning ('De taak {0}{1} bestaat niet.' -f $taskPath, $TaskName)
        return
    }

    if ($PSCmdlet.ShouldProcess(('{0}{1}' -f $taskPath, $TaskName), 'Geplande taak verwijderen')) {
        Unregister-ScheduledTask -TaskPath $taskPath -TaskName $TaskName -Confirm:$false -ErrorAction Stop
        Write-CPLog -Message ('Geplande taak {0}{1} verwijderd' -f $taskPath, $TaskName)
    }
}
