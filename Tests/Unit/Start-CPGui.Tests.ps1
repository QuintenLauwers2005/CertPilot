BeforeDiscovery {
    # Het venster zelf kan alleen getest worden op Windows, in een STA-thread.
    $script:canShowWpf = $IsWindows -and [System.Threading.Thread]::CurrentThread.GetApartmentState() -eq 'STA'
}

BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force

    function New-StatusItem {
        param(
            [string]$Name,
            [int]$DaysRemaining,
            [string]$Status,
            [string]$Issuer = 'CN=CertPilot-Lab-CA Intermediate CA, O=CertPilot-Lab-CA',
            [string[]]$Sites = @($Name),
            [string]$Computer = 'WEB1'
        )
        [PSCustomObject]@{
            PSTypeName    = 'CertPilot.CertificateInventoryItem'
            ComputerName  = $Computer
            Thumbprint    = ('{0:X40}' -f [math]::Abs($DaysRemaining + 1000))
            Subject       = "CN=$Name.certpilot.local"
            Issuer        = $Issuer
            DnsNames      = @("$Name.certpilot.local")
            NotAfter      = [datetime]'2027-01-02'
            DaysRemaining = $DaysRemaining
            Sites         = $Sites
            Status        = $Status
        }
    }
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'Get-CPIssuerName' {
    It 'geeft <Expected> voor <Issuer>' -TestCases @(
        @{ Issuer = 'CN=CertPilot-Lab-AD-CA, DC=certpilot, DC=local'; Subject = 'CN=web.certpilot.local'; Expected = 'CertPilot-Lab-AD-CA' }
        @{ Issuer = 'CN=web.certpilot.local'; Subject = 'CN=web.certpilot.local'; Expected = 'Self-signed' }
        @{ Issuer = 'O=Zonder CN'; Subject = 'CN=web.certpilot.local'; Expected = 'O=Zonder CN' }
        @{ Issuer = ''; Subject = 'CN=web.certpilot.local'; Expected = 'Onbekend' }
    ) {
        InModuleScope CertPilot -Parameters @{ Issuer = $Issuer; Subject = $Subject } {
            param($Issuer, $Subject)
            Get-CPIssuerName -Issuer $Issuer -Subject $Subject
        } | Should -Be $Expected
    }
}

Describe 'ConvertTo-CPGuiRow' {
    It 'zet een item om naar een rij met tekst voor de tabel' {
        $item = New-StatusItem -Name 'kritiek-01' -DaysRemaining 3 -Status 'Kritiek' -Sites 'kritiek-01', 'extra'
        $row = InModuleScope CertPilot -Parameters @{ Item = $item } { param($Item) $Item | ConvertTo-CPGuiRow }

        $row.Name | Should -Be 'kritiek-01.certpilot.local'
        $row.Status | Should -Be 'Kritiek'
        $row.StatusOrder | Should -Be 1
        $row.Sites | Should -Be 'kritiek-01, extra'
        $row.DaysRemaining | Should -Be 3
        $row.NotAfter | Should -Be '2027-01-02'
        $row.Issuer | Should -Be 'CertPilot-Lab-CA Intermediate CA'
        $row.Item | Should -Be $item
        $row.Selected | Should -BeFalse
    }

    It 'neemt de CN als er geen DNS-namen zijn' {
        $item = New-StatusItem -Name 'oud' -DaysRemaining 10 -Status 'Waarschuwing'
        $item.DnsNames = @()
        $row = InModuleScope CertPilot -Parameters @{ Item = $item } { param($Item) $Item | ConvertTo-CPGuiRow }
        $row.Name | Should -Be 'oud.certpilot.local'
    }

    It 'sorteert de status van ernstig naar OK' {
        $items = 'OK', 'Vervallen', 'Waarschuwing', 'Kritiek', 'Onbekend' | ForEach-Object { New-StatusItem -Name $_ -DaysRemaining 1 -Status $_ }
        $rows = InModuleScope CertPilot -Parameters @{ Items = $items } { param($Items) $Items | ConvertTo-CPGuiRow }
        ($rows | Sort-Object StatusOrder).Status | Should -Be @('Vervallen', 'Kritiek', 'Waarschuwing', 'OK', 'Onbekend')
    }

    It 'slaat null over en laat een lege vervaldatum leeg' {
        $item = New-StatusItem -Name 'x' -DaysRemaining 1 -Status 'OK'
        $item.NotAfter = $null
        $rows = @(InModuleScope CertPilot -Parameters @{ Item = $item } { param($Item) $null, $Item | ConvertTo-CPGuiRow })
        $rows.Count | Should -Be 1
        $rows[0].NotAfter | Should -Be ''
    }
}

Describe 'Get-CPGuiSummary' {
    It 'telt per status en in totaal' {
        $items = @(
            New-StatusItem -Name 'a' -DaysRemaining 1 -Status 'OK'
            New-StatusItem -Name 'b' -DaysRemaining 1 -Status 'OK'
            New-StatusItem -Name 'c' -DaysRemaining 1 -Status 'Kritiek'
            New-StatusItem -Name 'd' -DaysRemaining 1 -Status 'Totaal'
            $null
        )
        $summary = InModuleScope CertPilot -Parameters @{ Items = $items } { param($Items) Get-CPGuiSummary -InputObject $Items }
        $summary.OK | Should -Be 2
        $summary.Kritiek | Should -Be 1
        $summary.Vervallen | Should -Be 0
        $summary.Totaal | Should -Be 4
    }

    It 'geeft nullen zonder items' {
        $summary = InModuleScope CertPilot { Get-CPGuiSummary }
        $summary.Totaal | Should -Be 0
        $summary.Waarschuwing | Should -Be 0
    }
}

Describe 'Get-CPGuiRenewalSummary' {
    It 'telt per resultaat en geeft een regel per certificaat dat niet geinstalleerd werd' {
        $results = @(
            [PSCustomObject]@{ Subject = 'CN=a.certpilot.local'; ComputerName = 'WEB1'; Result = 'Geinstalleerd'; Message = $null }
            [PSCustomObject]@{ Subject = 'CN=b.certpilot.local, O=Lab'; ComputerName = 'WEB1'; Result = 'Mislukt'; Message = 'De CA antwoordde niet.' }
            [PSCustomObject]@{ Subject = 'c.certpilot.local'; ComputerName = 'WEB2'; Result = 'Overgeslagen'; Message = '' }
            $null
        )
        $summary = InModuleScope CertPilot -Parameters @{ Results = $results } { param($Results) Get-CPGuiRenewalSummary -InputObject $Results }
        $summary.Text | Should -Be '1 Geinstalleerd, 1 Mislukt, 1 Overgeslagen'
        $summary.Lines | Should -Be @('b.certpilot.local op WEB1: Mislukt. De CA antwoordde niet.', 'c.certpilot.local op WEB2: Overgeslagen')
        $summary.Success | Should -BeFalse
    }

    It 'is geslaagd als alles geinstalleerd werd' {
        $results = @([PSCustomObject]@{ Subject = 'CN=a'; ComputerName = 'WEB1'; Result = 'Geinstalleerd'; Message = $null })
        $summary = InModuleScope CertPilot -Parameters @{ Results = $results } { param($Results) Get-CPGuiRenewalSummary -InputObject $Results }
        $summary.Text | Should -Be '1 Geinstalleerd'
        $summary.Lines | Should -BeNullOrEmpty
        $summary.Success | Should -BeTrue
    }

    It 'is niet geslaagd zonder resultaten' {
        $summary = InModuleScope CertPilot { Get-CPGuiRenewalSummary }
        $summary.Text | Should -Be 'niets vernieuwd'
        $summary.Success | Should -BeFalse
    }
}

Describe 'Test-CPGuiRowFilter' {
    BeforeAll {
        $script:row = [PSCustomObject]@{
            Name = 'kritiek-01.certpilot.local'; ComputerName = 'WEB1'; Sites = 'kritiek-01'
            Issuer = 'CertPilot-Lab-AD-CA'; Status = 'Kritiek'; Thumbprint = 'ABCDEF'
        }
    }

    It 'geeft <Expected> voor "<Text>"' -TestCases @(
        @{ Text = ''; Expected = $true }
        @{ Text = '   '; Expected = $true }
        @{ Text = 'KRITIEK'; Expected = $true }
        @{ Text = 'web1 ad-ca'; Expected = $true }
        @{ Text = 'web1 ok'; Expected = $false }
        @{ Text = 'abcdef'; Expected = $true }
        @{ Text = 'web2'; Expected = $false }
    ) {
        InModuleScope CertPilot -Parameters @{ Row = $script:row; Text = $Text } {
            param($Row, $Text)
            Test-CPGuiRowFilter -Row $Row -Text $Text
        } | Should -Be $Expected
    }
}

Describe 'Get-CPGuiLogText' {
    It 'geeft de laatste regels van het logbestand van die dag' {
        $folder = Join-Path $TestDrive 'logs'
        $null = New-Item -ItemType Directory -Path $folder
        1..5 | ForEach-Object { "regel $_" } | Set-Content -LiteralPath (Join-Path $folder 'certpilot-2026-11-17.log')

        $log = InModuleScope CertPilot -Parameters @{ Folder = $folder } {
            param($Folder)
            Get-CPGuiLogText -Directory $Folder -Date ([datetime]'2026-11-17') -Tail 2
        }
        $log.Path | Should -Be (Join-Path $folder 'certpilot-2026-11-17.log')
        $log.Text | Should -Be ("regel 4{0}regel 5" -f [Environment]::NewLine)
    }

    It 'zegt het als er nog geen logbestand is' {
        $log = InModuleScope CertPilot -Parameters @{ Folder = $TestDrive } {
            param($Folder)
            Get-CPGuiLogText -Directory $Folder -Date ([datetime]'2000-01-01')
        }
        $log.Text | Should -Be 'Er is vandaag nog geen logbestand.'
    }
}

Describe 'Invoke-CPGuiJob en Complete-CPGuiJob' -Skip:(-not $script:canShowWpf) {
    BeforeAll {
        Add-Type -AssemblyName WindowsBase
    }

    It 'voert het scriptblok uit met CertPilot geladen, en geeft resultaat en waarschuwingen door' {
        $result = InModuleScope CertPilot {
            $script:CPGui = @{ Job = $null }
            $script:received = $null
            Invoke-CPGuiJob -ScriptBlock {
                param($Value)
                (Get-Command -Name Get-CPCertificateInventory).Name
                $Value
                Write-Warning 'let op'
                Write-Error 'een fout'
            } -Parameters @{ Value = 42 } -OnComplete {
                param($result, $messages)
                $script:received = @{ Result = $result; Messages = $messages }
            }
            $deadline = (Get-Date).AddSeconds(60)
            while (-not $script:CPGui.Job.Handle.IsCompleted -and (Get-Date) -lt $deadline) {
                Start-Sleep -Milliseconds 50
            }
            Complete-CPGuiJob
            $script:received.Cleared = $null -eq $script:CPGui.Job
            $script:received
        }
        $result.Result | Should -Be @('Get-CPCertificateInventory', 42)
        $result.Messages | Should -Be @('let op', 'een fout')
        $result.Cleared | Should -BeTrue -Because 'de taak is afgerond en uit de toestand gehaald'
    }

    It 'geeft een fout die de taak stopt door als bericht' {
        $received = InModuleScope CertPilot {
            $script:CPGui = @{ Job = $null }
            $script:received = $null
            Invoke-CPGuiJob -ScriptBlock { throw 'de server antwoordt niet' } -OnComplete {
                param($result, $messages)
                $script:received = @{ Result = $result; Messages = $messages }
            }
            while (-not $script:CPGui.Job.Handle.IsCompleted) { Start-Sleep -Milliseconds 50 }
            Complete-CPGuiJob
            $script:received
        }
        @($received.Result).Count | Should -Be 0
        $received.Messages | Should -Contain 'de server antwoordt niet'
    }

    It 'doet niets zolang de taak loopt, en Stop-CPGuiJob stopt ze' {
        $state = InModuleScope CertPilot {
            $script:CPGui = @{ Job = $null }
            $script:called = $false
            Invoke-CPGuiJob -ScriptBlock { Start-Sleep -Seconds 30 } -OnComplete { $script:called = $true }
            Complete-CPGuiJob
            $running = $null -ne $script:CPGui.Job
            Stop-CPGuiJob
            Stop-CPGuiJob
            @{ Running = $running; Called = $script:called; Job = $script:CPGui.Job }
        }
        $state.Running | Should -BeTrue
        $state.Called | Should -BeFalse
        $state.Job | Should -BeNullOrEmpty
    }

    It 'toont de voortgang van een lopende taak in de statusbalk' {
        $text = InModuleScope CertPilot {
            $status = [PSCustomObject]@{ Text = '' }
            $script:CPGui = @{ Job = $null; Controls = @{ StatusText = $status } }
            $progress = [hashtable]::Synchronized(@{ Text = '' })
            Invoke-CPGuiJob -Kind Renewal -Progress $progress -ScriptBlock {
                param($Progress)
                $Progress.Text = 'Aanvragen 1 van 2: a.certpilot.local'
                Start-Sleep -Seconds 30
            } -Parameters @{ Progress = $progress } -OnComplete { }
            $deadline = (Get-Date).AddSeconds(60)
            while (-not $progress.Text -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 50 }
            Complete-CPGuiJob
            $kind = $script:CPGui.Job.Kind
            Stop-CPGuiJob
            @{ Text = $status.Text; Kind = $kind }
        }
        $text.Text | Should -Be 'Aanvragen 1 van 2: a.certpilot.local'
        $text.Kind | Should -Be 'Renewal'
    }
}

Describe 'Test-CPGuiCanClose' {
    BeforeEach {
        Mock Show-CPGuiMessageBox -ModuleName CertPilot { 'OK' }
    }

    It 'houdt het venster open zolang er een vernieuwing loopt' {
        InModuleScope CertPilot { $script:CPGui = @{ Job = @{ Kind = 'Renewal' } }; Test-CPGuiCanClose } | Should -BeFalse
        Should -Invoke Show-CPGuiMessageBox -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Text -like 'Er loopt nog een vernieuwing*' }
    }

    It 'laat het venster sluiten tijdens een inventaris of zonder taak' {
        InModuleScope CertPilot { $script:CPGui = @{ Job = @{ Kind = 'Read' } }; Test-CPGuiCanClose } | Should -BeTrue
        InModuleScope CertPilot { $script:CPGui = @{ Job = $null }; Test-CPGuiCanClose } | Should -BeTrue
        Should -Invoke Show-CPGuiMessageBox -ModuleName CertPilot -Times 0 -Exactly
    }
}

Describe 'Het venster' -Skip:(-not $script:canShowWpf) {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
        Mock Invoke-Item -ModuleName CertPilot { }
        # De taak loopt meteen, zonder runspace: het resultaat komt uit $script:jobResult.
        Mock Invoke-CPGuiJob -ModuleName CertPilot {
            $script:jobParameters = $Parameters
            & $OnComplete $script:jobResult $script:jobMessages
        }
        $script:jobResult = @(
            New-StatusItem -Name 'ok-01' -DaysRemaining 200 -Status 'OK'
            New-StatusItem -Name 'kritiek-01' -DaysRemaining 3 -Status 'Kritiek'
            New-StatusItem -Name 'adcs-01' -DaysRemaining 20 -Status 'Waarschuwing' -Issuer 'CN=CertPilot-Lab-AD-CA, DC=certpilot, DC=local'
        )
        $script:jobMessages = @('WEB2: geen verbinding', 'WEB2: geen verbinding')
        $script:jobParameters = $null
        $script:configuration = [PSCustomObject]@{ Servers = @('WEB1', 'WEB2'); Discovery = $null }

        InModuleScope CertPilot -Parameters @{ Configuration = $script:configuration } {
            param($Configuration)
            Initialize-CPGui -Window (Import-CPGuiWindow) -Configuration $Configuration -ConfigurationPath 'C:\test.psd1'
        }
        $script:gui = InModuleScope CertPilot { $script:CPGui }
        $script:click = {
            param($button)
            $button.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
        }
    }

    It 'bevat elk element dat de code gebruikt' {
        $names = InModuleScope CertPilot { $script:CPGuiControlNames }
        $names.Count | Should -BeGreaterThan 10
        foreach ($name in $names) {
            $script:gui.Controls[$name] | Should -Not -BeNullOrEmpty -Because $name
        }
    }

    It 'toont de servers en schakelt het dashboard uit zonder inventaris' {
        $script:gui.Controls.SubtitleText.Text | Should -Be 'Servers: WEB1, WEB2'
        $script:gui.Controls.DashboardButton.IsEnabled | Should -BeFalse
        $script:gui.Controls.StatusText.Text | Should -Be 'Klaar.'
    }

    It 'vult tabel, tegels en waarschuwingen na Opnieuw laden' {
        & $script:click $script:gui.Controls.ReloadButton

        @($script:gui.Rows).Name | Should -Be @('kritiek-01.certpilot.local', 'adcs-01.certpilot.local', 'ok-01.certpilot.local')
        $script:gui.Controls.TileOK.Text | Should -Be '1'
        $script:gui.Controls.TileKritiek.Text | Should -Be '1'
        $script:gui.Controls.TileVervallen.Text | Should -Be '0'
        $script:gui.Controls.TileTotaal.Text | Should -Be '3'
        $script:gui.Controls.WarningText.Text | Should -Be 'WEB2: geen verbinding'
        $script:gui.Controls.WarningPanel.Visibility | Should -Be 'Visible'
        $script:gui.Controls.StatusText.Text | Should -BeLike '3 certificaten, bijgewerkt om *'
        $script:gui.Controls.DashboardButton.IsEnabled | Should -BeTrue
        $script:gui.Controls.ReloadButton.IsEnabled | Should -BeTrue
        $script:jobParameters.ConfigurationPath | Should -Be 'C:\test.psd1'
    }

    It 'zegt het als er geen certificaten zijn, en verbergt de waarschuwingen zonder berichten' {
        $script:jobResult = @()
        $script:jobMessages = @()
        & $script:click $script:gui.Controls.ReloadButton

        $script:gui.Controls.StatusText.Text | Should -Be 'Er werden geen certificaten gevonden. Kijk de waarschuwingen na.'
        $script:gui.Controls.WarningPanel.Visibility | Should -Be 'Collapsed'
        $script:gui.Controls.DashboardButton.IsEnabled | Should -BeFalse
    }

    It 'filtert de tabel met het zoekveld' {
        & $script:click $script:gui.Controls.ReloadButton
        $script:gui.Controls.SearchBox.Text = 'ad-ca'
        @($script:gui.View).Name | Should -Be @('adcs-01.certpilot.local')
        $script:gui.Controls.SearchBox.Text = ''
        @($script:gui.View).Count | Should -Be 3
    }

    It 'sorteert de kolom Status van ernstig naar OK' {
        $script:jobResult += New-StatusItem -Name 'vervallen-01' -DaysRemaining 300 -Status 'Vervallen'
        & $script:click $script:gui.Controls.ReloadButton
        $script:gui.View.SortDescriptions.Add([System.ComponentModel.SortDescription]::new('StatusOrder', 'Ascending'))
        @($script:gui.View).Status | Should -Be @('Vervallen', 'Kritiek', 'Waarschuwing', 'OK')
    }

    It 'start niets nieuws zolang er een taak loopt' {
        InModuleScope CertPilot { $script:CPGui.Busy = $true }
        & $script:click $script:gui.Controls.ReloadButton
        InModuleScope CertPilot { Invoke-CPGuiDashboard }
        Should -Invoke Invoke-CPGuiJob -ModuleName CertPilot -Times 0 -Exactly
    }

    It 'laadt opnieuw met F5' {
        $key =[System.Windows.Input.KeyEventArgs]::new([System.Windows.Input.Keyboard]::PrimaryDevice,
            [System.Windows.Interop.HwndSource]::new(0, 0, 0, 0, 0, 'test', [IntPtr]::Zero), 0, [System.Windows.Input.Key]::F5)
        $key.RoutedEvent = [System.Windows.Input.Keyboard]::KeyDownEvent
        $script:gui.Window.RaiseEvent($key)
        Should -Invoke Invoke-CPGuiJob -ModuleName CertPilot -Times 1 -Exactly
    }

    It 'schrijft het dashboard met de getoonde inventaris en opent het' {
        & $script:click $script:gui.Controls.ReloadButton
        $script:jobResult = @([PSCustomObject]@{ FullName = 'C:\rapporten\certpilot-dashboard.html' })
        & $script:click $script:gui.Controls.DashboardButton

        $script:jobParameters.Items.Count | Should -Be 3
        $script:jobParameters.Scan | Should -BeFalse
        $script:gui.Controls.StatusText.Text | Should -Be 'Dashboard geschreven: C:\rapporten\certpilot-dashboard.html'
        Should -Invoke Invoke-Item -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'C:\rapporten\certpilot-dashboard.html' }
    }

    It 'scant eerst het netwerk met een blok Discovery' {
        & $script:click $script:gui.Controls.ReloadButton
        InModuleScope CertPilot { $script:CPGui.Configuration = [PSCustomObject]@{ Servers = @('WEB1'); Discovery = @{ Range = '192.168.56.0/24' } } }
        $script:jobResult = @([PSCustomObject]@{ FullName = 'C:\rapporten\certpilot-dashboard.html' })
        & $script:click $script:gui.Controls.DashboardButton
        $script:jobParameters.Scan | Should -BeTrue
    }

    It 'toont de fout als het dashboard niet geschreven werd' {
        & $script:click $script:gui.Controls.ReloadButton
        $script:jobResult = @()
        $script:jobMessages = @('schijf vol')
        & $script:click $script:gui.Controls.DashboardButton

        $script:gui.Controls.StatusText.Text | Should -Be 'Het dashboard werd niet geschreven: schijf vol'
        Should -Invoke Invoke-Item -ModuleName CertPilot -Times 0 -Exactly
    }

    It 'laadt het log in het tabblad Log' {
        Mock Get-CPGuiLogText -ModuleName CertPilot { [PSCustomObject]@{ Path = 'C:\logs\certpilot-2026-11-17.log'; Text = "regel 1`r`nregel 2" } }
        $script:gui.Controls.Tabs.SelectedItem = $script:gui.Controls.LogTab
        $script:gui.Controls.LogPathText.Text | Should -Be 'C:\logs\certpilot-2026-11-17.log'
        $script:gui.Controls.LogBox.Text | Should -Be "regel 1`r`nregel 2"

        & $script:click $script:gui.Controls.LogReloadButton
        Should -Invoke Get-CPGuiLogText -ModuleName CertPilot -Times 2 -Exactly
    }

    It 'meldt een venster zonder een verwacht element' {
        $missing = [System.Windows.Window]::new()
        { InModuleScope CertPilot -Parameters @{ Window = $missing } {
                param($Window)
                Initialize-CPGui -Window $Window -Configuration ([PSCustomObject]@{ Servers = @('WEB1') })
            } } | Should -Throw -ExpectedMessage 'Het venster mist het element SubtitleText. Kijk CertPilot.xaml na.'
    }
}

Describe 'Vernieuwen vanuit het venster' -Skip:(-not $script:canShowWpf) {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
        Mock Show-CPGuiMessageBox -ModuleName CertPilot { $script:answer }
        # Taken lopen meteen, zonder runspace. Een vernieuwing geeft $script:renewResult,
        # een inventaris $script:jobResult.
        # Met $PesterBoundParameters: in de inventaris die de vernieuwing daarna start,
        # zou $Kind anders nog de waarde van de vernieuwing hebben.
        Mock Invoke-CPGuiJob -ModuleName CertPilot {
            if ($PesterBoundParameters.Kind -eq 'Renewal') {
                $script:renewCall = @{ Parameters = $Parameters; ScriptBlock = $ScriptBlock; Progress = $Progress }
                & $OnComplete $script:renewResult $script:renewMessages
                return
            }
            & $OnComplete $script:jobResult @()
        }
        $script:answer = 'Yes'
        $script:renewCall = $null
        $script:jobResult = @(
            New-StatusItem -Name 'ok-01' -DaysRemaining 200 -Status 'OK'
            New-StatusItem -Name 'kritiek-01' -DaysRemaining 3 -Status 'Kritiek'
            New-StatusItem -Name 'waarschuwing-01' -DaysRemaining 20 -Status 'Waarschuwing'
        )
        $script:renewResult = @(
            [PSCustomObject]@{ Subject = 'CN=kritiek-01.certpilot.local'; ComputerName = 'WEB1'; Result = 'Geinstalleerd'; Message = $null }
            [PSCustomObject]@{ Subject = 'CN=waarschuwing-01.certpilot.local'; ComputerName = 'WEB1'; Result = 'Mislukt'; Message = 'De CA antwoordde niet.' }
        )
        $script:renewMessages = @()

        InModuleScope CertPilot {
            Initialize-CPGui -Window (Import-CPGuiWindow) -Configuration ([PSCustomObject]@{ Servers = @('WEB1') }) -ConfigurationPath 'C:\test.psd1'
            Invoke-CPGuiInventory
        }
        $script:gui = InModuleScope CertPilot { $script:CPGui }
        $script:click = {
            param($button)
            $button.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
        }
        $script:rowNamed = { param($name) @($script:gui.Rows | Where-Object { $_.Name -eq "$name.certpilot.local" })[0] }
    }

    It 'kan pas vernieuwen als er iets geselecteerd is' {
        $script:gui.Controls.RenewButton.IsEnabled | Should -BeFalse
        $script:gui.Controls.ClearSelectionButton.IsEnabled | Should -BeFalse
        $script:gui.Controls.SelectAttentionButton.IsEnabled | Should -BeTrue
        $script:gui.Controls.RenewButton.Content | Should -Be 'Geselecteerde vernieuwen'
        InModuleScope CertPilot { Invoke-CPGuiRenewal }
        Should -Invoke Show-CPGuiMessageBox -ModuleName CertPilot -Times 0 -Exactly
    }

    It 'selecteert wat aandacht vraagt, en wist de selectie' {
        & $script:click $script:gui.Controls.SelectAttentionButton
        @($script:gui.Rows | Where-Object Selected).Status | Should -Be @('Kritiek', 'Waarschuwing')
        $script:gui.Controls.RenewButton.Content | Should -Be 'Geselecteerde vernieuwen (2)'
        $script:gui.Controls.RenewButton.IsEnabled | Should -BeTrue

        & $script:click $script:gui.Controls.ClearSelectionButton
        @($script:gui.Rows | Where-Object Selected).Count | Should -Be 0
        $script:gui.Controls.RenewButton.IsEnabled | Should -BeFalse
    }

    It 'volgt een vinkje in de tabel' {
        $row = & $script:rowNamed 'ok-01'
        $checkBox = [System.Windows.Controls.CheckBox]::new()
        $checkBox.DataContext = $row
        $checkBox.IsChecked = $true
        $script:gui.Controls.InventoryGrid.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ToggleButton]::CheckedEvent, $checkBox))
        $row.Selected | Should -BeTrue
        $script:gui.Controls.RenewButton.Content | Should -Be 'Geselecteerde vernieuwen (1)'

        $checkBox.IsChecked = $false
        $script:gui.Controls.InventoryGrid.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ToggleButton]::UncheckedEvent, $checkBox))
        $row.Selected | Should -BeFalse
    }

    It 'verandert niets als je niet bevestigt' {
        $script:answer = 'No'
        (& $script:rowNamed 'kritiek-01').Selected = $true
        & $script:click $script:gui.Controls.RenewButton

        $script:renewCall | Should -BeNullOrEmpty
        $script:gui.Controls.StatusText.Text | Should -Be 'Niets veranderd.'
        Should -Invoke Show-CPGuiMessageBox -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
            $Buttons -eq 'YesNo' -and $Text -like '*1 certificaat/certificaten*kritiek-01.certpilot.local op WEB1 (Kritiek, 3 dagen)*Doorgaan?'
        }
    }

    It 'vernieuwt de selectie, ook een certificaat dat OK is, toont het resultaat en laadt opnieuw' {
        (& $script:rowNamed 'kritiek-01').Selected = $true
        (& $script:rowNamed 'ok-01').Selected = $true
        & $script:click $script:gui.Controls.RenewButton

        @($script:renewCall.Parameters.Items).Subject | Should -Be @('CN=kritiek-01.certpilot.local', 'CN=ok-01.certpilot.local')
        $script:renewCall.Parameters.ConfigurationPath | Should -Be 'C:\test.psd1'
        $script:gui.Controls.ResultPanel.Visibility | Should -Be 'Visible'
        $script:gui.Controls.ResultTitle.Text | Should -Be 'Vernieuwing klaar: 1 Geinstalleerd, 1 Mislukt'
        $script:gui.Controls.ResultText.Text | Should -Be 'waarschuwing-01.certpilot.local op WEB1: Mislukt. De CA antwoordde niet.'
        # Na de vernieuwing een nieuwe inventaris, zonder vinkjes.
        Should -Invoke Invoke-CPGuiJob -ModuleName CertPilot -Times 2 -Exactly -ParameterFilter { -not $Progress }
        @($script:gui.Rows | Where-Object Selected).Count | Should -Be 0
        $script:gui.Busy | Should -BeFalse
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Venster: vernieuwing gestart voor 2 certificaat/certificaten' }
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Venster: vernieuwing klaar: 1 Geinstalleerd, 1 Mislukt' }
    }

    It 'toont een geslaagde vernieuwing zonder regels, en Sluiten verbergt het paneel' {
        $script:renewResult = @($script:renewResult[0])
        (& $script:rowNamed 'kritiek-01').Selected = $true
        & $script:click $script:gui.Controls.RenewButton

        $script:gui.Controls.ResultTitle.Text | Should -Be 'Vernieuwing klaar: 1 Geinstalleerd'
        $script:gui.Controls.ResultText.Visibility | Should -Be 'Collapsed'
        $script:gui.Controls.ResultPanel.Background.ToString() | Should -Be '#FFEBFBEE'

        & $script:click $script:gui.Controls.ResultCloseButton
        $script:gui.Controls.ResultPanel.Visibility | Should -Be 'Collapsed'
    }

    It 'toont een fout van de taak in het resultaat' {
        $script:renewResult = @()
        $script:renewMessages = @('De module kon niet laden.')
        (& $script:rowNamed 'kritiek-01').Selected = $true
        & $script:click $script:gui.Controls.RenewButton

        $script:gui.Controls.ResultTitle.Text | Should -Be 'Vernieuwing klaar: niets vernieuwd'
        $script:gui.Controls.ResultText.Text | Should -Be 'De module kon niet laden.'
        $script:gui.Controls.ResultPanel.Background.ToString() | Should -Be '#FFFFF5F5'
    }

    Context 'het scriptblok van de taak' {
        BeforeEach {
            Mock Invoke-CPCertificateRenewal -ModuleName CertPilot {
                $name = $InputObject.DnsNames[0]
                $result = if ($name -like 'kritiek*') { 'Aangevraagd' } else { 'Mislukt' }
                [PSCustomObject]@{ Subject = $InputObject.Subject; ComputerName = 'WEB1'; Result = $result; Message = $null; Configuration = $ConfigurationPath }
            }
            Mock Install-CPCertificate -ModuleName CertPilot {
                [PSCustomObject]@{ Subject = $InputObject.Subject; ComputerName = 'WEB1'; Result = 'Geinstalleerd'; Removed = [bool]$RemoveOldCertificate }
            }
            (& $script:rowNamed 'kritiek-01').Selected = $true
            (& $script:rowNamed 'ok-01').Selected = $true
            & $script:click $script:gui.Controls.RenewButton
        }

        It 'vraagt eerst alles aan, installeert wat aangevraagd is, en meldt de voortgang' {
            $call = $script:renewCall
            $results = InModuleScope CertPilot -Parameters @{ Call = $call } {
                param($Call)
                $parameters = $Call.Parameters
                & $Call.ScriptBlock -Items $parameters.Items -Credential $parameters.Credential -ConfigurationPath $parameters.ConfigurationPath -Progress $parameters.Progress
            }

            @($results).Result | Should -Be @('Mislukt', 'Geinstalleerd')
            @($results)[0].Subject | Should -Be 'CN=ok-01.certpilot.local'
            @($results)[0].Configuration | Should -Be 'C:\test.psd1'
            @($results)[1].Removed | Should -BeTrue
            $call.Progress.Text | Should -Be 'Installeren 1 van 1: kritiek-01.certpilot.local op WEB1'
            Should -Invoke Invoke-CPCertificateRenewal -ModuleName CertPilot -Times 2 -Exactly
            Should -Invoke Install-CPCertificate -ModuleName CertPilot -Times 1 -Exactly
        }
    }
}

Describe 'Get-CPGuiDiscoveryText' {
    It 'beschrijft <Case>' -TestCases @(
        @{ Case = 'geen blok'; Discovery = $null; Expected = 'Er is geen blok Discovery in de configuratie. Zet er een in om het netwerk te scannen (zie CertPilot.example.psd1).' }
        @{ Case = 'een zone met twee poorten'; Discovery = [PSCustomObject]@{ ZoneName = 'certpilot.local'; DnsServer = '192.168.56.10'; Subnet = @(); Port = @(443, 3389) }; Expected = 'Bron: DNS-zone certpilot.local via 192.168.56.10, poorten 443, 3389.' }
        @{ Case = 'een subnet zonder poorten'; Discovery = [PSCustomObject]@{ ZoneName = $null; DnsServer = $null; Subnet = @('192.168.56.0/24'); Port = @() }; Expected = 'Bron: subnet 192.168.56.0/24, poort 443.' }
        @{ Case = 'zone en subnetten'; Discovery = [PSCustomObject]@{ ZoneName = 'lab'; DnsServer = 'dc1'; Subnet = @('10.0.0.0/30', '10.0.1.0/30'); Port = @(8443) }; Expected = 'Bron: DNS-zone lab via dc1 en subnet 10.0.0.0/30, 10.0.1.0/30, poort 8443.' }
    ) {
        InModuleScope CertPilot -Parameters @{ Discovery = $Discovery } { param($Discovery) Get-CPGuiDiscoveryText -Discovery $Discovery } |
            Should -Be $Expected
    }
}

Describe 'ConvertTo-CPGuiScanRow' {
    It 'vat samen wat aandacht vraagt' {
        $endpoint = [PSCustomObject]@{
            ComputerName = 'printer.certpilot.local'; Address = '192.168.56.30'; Port = 443
            Subject = 'CN=printer'; DnsNames = @('printer.certpilot.local', 'printer'); Issuer = 'CN=printer'; SelfSigned = $true
            Thumbprint = 'AB'; DaysRemaining = -3; Status = 'Vervallen'; Problem = 'TLS 1.0'; InConfiguration = $false
        }
        $row = InModuleScope CertPilot -Parameters @{ Endpoint = $endpoint } { param($Endpoint) $null, $Endpoint | ConvertTo-CPGuiScanRow }
        $row.Name | Should -Be 'printer.certpilot.local, printer'
        $row.Issuer | Should -Be 'Self-signed'
        $row.Remark | Should -Be 'niet in Servers; self-signed; TLS 1.0'
        $row.StatusOrder | Should -Be 0
        $row.Port | Should -Be 443
        $row.Item | Should -Be $endpoint
    }

    It 'laat de opmerking leeg voor een beheerd certificaat, en de uitgever leeg zonder certificaat' {
        $managed = [PSCustomObject]@{ ComputerName = 'web1'; Subject = 'CN=web1.certpilot.local'; DnsNames = @(); Issuer = 'CN=Lab CA'; SelfSigned = $false; Status = 'OK'; InConfiguration = $true }
        $empty = [PSCustomObject]@{ ComputerName = 'x'; Subject = $null; DnsNames = @(); Issuer = $null; Status = $null; InConfiguration = $null; Problem = 'Geen TLS' }
        $rows = InModuleScope CertPilot -Parameters @{ Items = @($managed, $empty) } { param($Items) $Items | ConvertTo-CPGuiScanRow }
        $rows[0].Name | Should -Be 'web1.certpilot.local'
        $rows[0].Issuer | Should -Be 'Lab CA'
        $rows[0].Remark | Should -Be ''
        $rows[1].Issuer | Should -Be ''
        $rows[1].Remark | Should -Be 'Geen TLS'
        $rows[1].StatusOrder | Should -Be 4
    }
}

Describe 'De netwerkscan in het venster' -Skip:(-not $script:canShowWpf) {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
        Mock Invoke-Item -ModuleName CertPilot { }
        Mock Invoke-CPGuiJob -ModuleName CertPilot {
            $script:jobParameters = $Parameters
            $script:jobScript = $ScriptBlock
            & $OnComplete $script:jobResult $script:jobMessages
        }
        $script:jobMessages = @()
        $script:jobResult = @(New-StatusItem -Name 'ok-01' -DaysRemaining 200 -Status 'OK')
        $script:endpoints = @(
            [PSCustomObject]@{ ComputerName = 'web1.certpilot.local'; Address = '192.168.56.20'; Port = 443; Subject = 'CN=web1'; DnsNames = @('web1.certpilot.local'); Issuer = 'CN=Lab CA'; SelfSigned = $false; DaysRemaining = 200; Status = 'OK'; InConfiguration = $true }
            [PSCustomObject]@{ ComputerName = 'dc1.certpilot.local'; Address = '192.168.56.10'; Port = 3389; Subject = 'CN=dc1'; DnsNames = @('dc1.certpilot.local'); Issuer = 'CN=dc1'; SelfSigned = $true; DaysRemaining = 5; Status = 'Kritiek'; InConfiguration = $false }
        )
        $script:click = {
            param($button)
            $button.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
        }
        $script:open = {
            param($Discovery)
            InModuleScope CertPilot -Parameters @{ Discovery = $Discovery } {
                param($Discovery)
                Initialize-CPGui -Window (Import-CPGuiWindow) -Configuration ([PSCustomObject]@{ Servers = @('WEB1'); Discovery = $Discovery })
                Invoke-CPGuiInventory
            }
            InModuleScope CertPilot { $script:CPGui }
        }
        $script:discovery = [PSCustomObject]@{ ZoneName = 'certpilot.local'; DnsServer = '192.168.56.10'; Subnet = @(); Port = @(443, 3389) }
    }

    It 'kan niet scannen zonder blok Discovery, en zegt waarom' {
        $gui = & $script:open $null
        $gui.Controls.ScanButton.IsEnabled | Should -BeFalse
        $gui.Controls.ScanSourceText.Text | Should -BeLike 'Er is geen blok Discovery*'
        InModuleScope CertPilot { Invoke-CPGuiScan }
        Should -Invoke Invoke-CPGuiJob -ModuleName CertPilot -Times 1 -Exactly -Because 'alleen de inventaris liep'
    }

    It 'scant, vult de tabel en vat samen' {
        $gui = & $script:open $script:discovery
        $gui.Controls.ScanButton.IsEnabled | Should -BeTrue
        $gui.Controls.ScanSourceText.Text | Should -Be 'Bron: DNS-zone certpilot.local via 192.168.56.10, poorten 443, 3389.'
        $script:jobResult = $script:endpoints
        $script:jobMessages = @('192.168.56.99: time-out')
        & $script:click $gui.Controls.ScanButton

        @($gui.ScanRows).ComputerName | Should -Be @('dc1.certpilot.local', 'web1.certpilot.local')
        $gui.Controls.ScanSummaryText.Text | Should -BeLike ("2 certificaat/certificaten gevonden: 1 op een server die niet in Servers staat, 1 self-signed. Gescand om *{0}192.168.56.99: time-out" -f [Environment]::NewLine)
        $gui.Controls.StatusText.Text | Should -Be 'Netwerkscan klaar: 2 certificaat/certificaten.'
        @($gui.Scan).Count | Should -Be 2
    }

    It 'zegt het als er niets gevonden is' {
        $gui = & $script:open $script:discovery
        $script:jobResult = @()
        & $script:click $gui.Controls.ScanButton
        $gui.Controls.ScanSummaryText.Text | Should -Be 'Geen certificaten gevonden.'
    }

    It 'roept Find-CPTlsEndpoint aan in de taak' {
        Mock Find-CPTlsEndpoint -ModuleName CertPilot { 'gescand' }
        $null = & $script:open $script:discovery
        $script:jobResult = @()
        InModuleScope CertPilot { Invoke-CPGuiScan }
        $call = @{ ScriptBlock = $script:jobScript; Parameters = $script:jobParameters }
        InModuleScope CertPilot -Parameters @{ Call = $call } {
            param($Call)
            & $Call.ScriptBlock -Credential $Call.Parameters.Credential -ConfigurationPath ''
        } | Should -Be 'gescand'
    }

    It 'gebruikt de scan van het tabblad voor het dashboard, in plaats van opnieuw te scannen' {
        $gui = & $script:open $script:discovery
        $script:jobResult = $script:endpoints
        & $script:click $gui.Controls.ScanButton
        $script:jobResult = @([PSCustomObject]@{ FullName = 'C:\rapporten\certpilot-dashboard.html' })
        & $script:click $gui.Controls.DashboardButton

        $script:jobParameters.Scan | Should -BeFalse
        @($script:jobParameters.Scanned).Count | Should -Be 2
        $gui.Controls.StatusText.Text | Should -Be 'Dashboard geschreven: C:\rapporten\certpilot-dashboard.html'
    }

    It 'geeft een bewaarde scan door aan Export-CPDashboard' {
        Mock Export-CPDashboard -ModuleName CertPilot { $script:dashboardScan = $Scan; [PSCustomObject]@{ FullName = 'x' } }
        Mock Find-CPTlsEndpoint -ModuleName CertPilot { throw 'mag niet opnieuw scannen' }
        $gui = & $script:open $script:discovery
        $script:jobResult = $script:endpoints
        & $script:click $gui.Controls.ScanButton
        $script:jobResult = @([PSCustomObject]@{ FullName = 'x' })
        & $script:click $gui.Controls.DashboardButton
        $call = @{ ScriptBlock = $script:jobScript; Parameters = $script:jobParameters }
        $null = InModuleScope CertPilot -Parameters @{ Call = $call } {
            param($Call)
            $p = $Call.Parameters
            & $Call.ScriptBlock -Items $p.Items -Credential $p.Credential -ConfigurationPath '' -Scan $p.Scan -Scanned $p.Scanned
        }
        @($script:dashboardScan).Count | Should -Be 2
    }
}

Describe 'Start-CPGui' {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
        Mock Import-CPConfiguration -ModuleName CertPilot { [PSCustomObject]@{ Servers = @('WEB1') } }
        Mock Initialize-CPGui -ModuleName CertPilot { }
        Mock Import-CPGuiWindow -ModuleName CertPilot {
            $window = [PSCustomObject]@{ Shown = $false }
            $window | Add-Member -MemberType ScriptMethod -Name ShowDialog -Value { $this.Shown = $true; $true }
            $script:window = $window
            $window
        }
        Mock Get-Credential -ModuleName CertPilot { [System.Management.Automation.PSCredential]::new('lab\admin', (ConvertTo-SecureString 'x' -AsPlainText -Force)) }
    }

    It 'vraagt een account, toont het venster en logt start en einde' -Skip:(-not $script:canShowWpf) {
        Start-CPGui
        $script:window.Shown | Should -BeTrue
        Should -Invoke Get-Credential -ModuleName CertPilot -Times 1 -Exactly
        Should -Invoke Initialize-CPGui -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'lab\admin' }
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Venster gestart' }
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Venster gesloten' }
        InModuleScope CertPilot { $script:CPGui } | Should -BeNullOrEmpty
    }

    It 'gebruikt een meegegeven account en configuratie' -Skip:(-not $script:canShowWpf) {
        $credential = [System.Management.Automation.PSCredential]::new('lab\ander', (ConvertTo-SecureString 'x' -AsPlainText -Force))
        Start-CPGui -Credential $credential -ConfigurationPath 'C:\test.psd1'
        Should -Invoke Get-Credential -ModuleName CertPilot -Times 0 -Exactly
        Should -Invoke Import-CPConfiguration -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Path -eq 'C:\test.psd1' }
        Should -Invoke Initialize-CPGui -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $ConfigurationPath -eq 'C:\test.psd1' -and $Credential.UserName -eq 'lab\ander' }
    }

    It 'opent geen venster als de configuratie fout is' {
        Mock Import-CPConfiguration -ModuleName CertPilot { throw 'Servers ontbreekt' }
        { Start-CPGui } | Should -Throw -ExpectedMessage 'Servers ontbreekt'
        Should -Invoke Import-CPGuiWindow -ModuleName CertPilot -Times 0 -Exactly
    }
}
