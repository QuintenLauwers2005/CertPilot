BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'Register-CPScheduledTask' {
    BeforeEach {
        $script:accountFile = Join-Path $TestDrive 'account.xml'
        New-Object System.Management.Automation.PSCredential ('CERTPILOT\admin', (ConvertTo-SecureString 'x' -AsPlainText -Force)) |
            Export-Clixml -Path $accountFile
        $script:existing = $null

        # New-ScheduledTaskAction, -Trigger, -Principal en -SettingsSet draaien echt: ze maken
        # alleen objecten in het geheugen. Alleen wat Taakplanner zelf aanraakt, is een mock.
        Mock Write-CPLog -ModuleName CertPilot { }
        Mock Get-ScheduledTask -ModuleName CertPilot { $script:existing }
        Mock Register-ScheduledTask -ModuleName CertPilot {
            [PSCustomObject]@{ TaskName = $TaskName; TaskPath = $TaskPath; Action = $Action; Trigger = $Trigger; Principal = $Principal; Settings = $Settings; Force = [bool]$Force }
        }
    }

    It 'is een publieke functie met help en voorbeelden' {
        @((Get-Help Register-CPScheduledTask).Examples.Example).Count | Should -BeGreaterOrEqual 3
    }

    It 'maakt de taak in de map \CertPilot\, elke dag om 07:00' {
        $task = Register-CPScheduledTask -AccountFile $accountFile
        $task.TaskPath | Should -Be '\CertPilot\'
        $task.TaskName | Should -Be 'CertPilot vernieuwing'
        $task.Trigger.DaysInterval | Should -Be 1
        $task.Trigger.StartBoundary | Should -BeLike '*T07:00:00'
    }

    It 'gebruikt lokale tijd, zodat de taak zomer en winter om hetzelfde uur draait' {
        # PowerShell 7 geeft standaard UTC met een Z; dan zou de taak in de zomertijd een uur verschuiven.
        $task = Register-CPScheduledTask -AccountFile $accountFile
        $task.Trigger.StartBoundary | Should -Not -BeLike '*Z'
    }

    It 'draait als de huidige gebruiker, alleen als die aangemeld is, zonder verhoogde rechten' {
        $task = Register-CPScheduledTask -AccountFile $accountFile
        $task.Principal.UserId | Should -Be ('{0}\{1}' -f $env:USERDOMAIN, $env:USERNAME)
        $task.Principal.LogonType | Should -Be 'Interactive'
        $task.Principal.RunLevel | Should -Be 'Limited'
    }

    It 'haalt een gemiste uitvoering in, draait nooit twee keer tegelijk en stopt na een uur' {
        $task = Register-CPScheduledTask -AccountFile $accountFile
        $task.Settings.StartWhenAvailable | Should -BeTrue
        $task.Settings.MultipleInstances | Should -Be 'IgnoreNew'
        $task.Settings.ExecutionTimeLimit | Should -Be 'PT1H'
    }

    It 'start en loopt door op batterij, voor een laptop' {
        $task = Register-CPScheduledTask -AccountFile $accountFile
        $task.Settings.DisallowStartIfOnBatteries | Should -BeFalse
        $task.Settings.StopIfGoingOnBatteries | Should -BeFalse
    }

    Context 'de opdracht van de taak' {
        It 'start pwsh.exe zonder venster, zonder profiel en zonder vragen' {
            $task = Register-CPScheduledTask -AccountFile $accountFile
            $task.Action.Execute | Should -BeLike '*\System32\conhost.exe'
            $task.Action.Arguments | Should -BeLike ('--headless "{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "*"' -f (Join-Path $PSHOME 'pwsh.exe'))
        }

        It 'laadt de module en roept Invoke-CPAutoRenewal aan met het volledige pad van het accountbestand' {
            $task = Register-CPScheduledTask -AccountFile $accountFile -RemoveOldCertificate
            $task.Action.Arguments | Should -BeLike "*Import-Module '*\CertPilot.psd1'*"
            $task.Action.Arguments | Should -BeLike "*Invoke-CPAutoRenewal -AccountFile '$accountFile' -Status 'Kritiek','Vervallen' -RemoveOldCertificate*"
        }

        It 'geeft exit code 1 bij een mislukt certificaat en 2 als alles stopt' {
            $task = Register-CPScheduledTask -AccountFile $accountFile
            $task.Action.Arguments | Should -BeLike '*if (-not $result.Success) { exit 1 }*catch { exit 2 }*'
        }

        It 'is geldige PowerShell, ook met een apostrof in het pad' {
            $odd = Join-Path $TestDrive "it's account.xml"
            Copy-Item -LiteralPath $accountFile -Destination $odd
            $task = Register-CPScheduledTask -AccountFile $odd -ConfigurationPath 'C:\test.psd1'
            $command = [regex]::Match($task.Action.Arguments, '-Command "(.*)"$').Groups[1].Value
            $errors = $null
            [void][System.Management.Automation.Language.Parser]::ParseInput($command, [ref]$null, [ref]$errors)
            $errors | Should -HaveCount 0
            $command | Should -BeLike "*it''s account.xml*"
            $command | Should -BeLike "*-ConfigurationPath 'C:\test.psd1'*"
        }
    }

    Context 'controles' {
        It 'weigert een accountbestand dat niet bestaat, voor er een taak gemaakt wordt' {
            { Register-CPScheduledTask -AccountFile (Join-Path $TestDrive 'weg.xml') } | Should -Throw -ExpectedMessage 'Accountbestand niet gevonden*'
            Should -Invoke Register-ScheduledTask -ModuleName CertPilot -Times 0
        }

        It 'weigert een bestand zonder account' {
            $other = Join-Path $TestDrive 'geen-account.xml'
            'tekst' | Export-Clixml -Path $other
            { Register-CPScheduledTask -AccountFile $other } | Should -Throw -ExpectedMessage '*bevat geen account*'
        }

        It 'overschrijft een bestaande taak niet zonder -Force' {
            $script:existing = [PSCustomObject]@{ TaskName = 'CertPilot vernieuwing' }
            { Register-CPScheduledTask -AccountFile $accountFile } | Should -Throw -ExpectedMessage '*bestaat al. Gebruik -Force*'
            Should -Invoke Register-ScheduledTask -ModuleName CertPilot -Times 0
        }

        It 'werkt een bestaande taak bij met -Force' {
            $script:existing = [PSCustomObject]@{ TaskName = 'CertPilot vernieuwing' }
            $task = Register-CPScheduledTask -AccountFile $accountFile -At '22:30' -Force
            $task.Force | Should -BeTrue
            $task.Trigger.StartBoundary | Should -BeLike '*T22:30:00'
            Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -like '*bijgewerkt*22:30*' }
        }

        It 'weigert een taaknaam met een backslash' {
            { Register-CPScheduledTask -AccountFile $accountFile -TaskName 'map\naam' } | Should -Throw
        }
    }

    It 'maakt niets met -WhatIf' {
        Register-CPScheduledTask -AccountFile $accountFile -WhatIf
        Should -Invoke Register-ScheduledTask -ModuleName CertPilot -Times 0
    }
}

Describe 'Unregister-CPScheduledTask' {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
        Mock Get-ScheduledTask -ModuleName CertPilot { [PSCustomObject]@{ TaskName = $TaskName } }
        Mock Unregister-ScheduledTask -ModuleName CertPilot { }
    }

    It 'verwijdert de taak uit de map \CertPilot\, zonder extra vraag' {
        Unregister-CPScheduledTask
        Should -Invoke Unregister-ScheduledTask -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
            $TaskPath -eq '\CertPilot\' -and $TaskName -eq 'CertPilot vernieuwing' -and $Confirm -eq $false
        }
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly
    }

    It 'waarschuwt als de taak niet bestaat, zonder fout' {
        Mock Get-ScheduledTask -ModuleName CertPilot { }
        { Unregister-CPScheduledTask -WarningVariable warnings -WarningAction SilentlyContinue } | Should -Not -Throw
        Should -Invoke Unregister-ScheduledTask -ModuleName CertPilot -Times 0
    }

    It 'verwijdert niets met -WhatIf' {
        Unregister-CPScheduledTask -WhatIf
        Should -Invoke Unregister-ScheduledTask -ModuleName CertPilot -Times 0
    }
}
