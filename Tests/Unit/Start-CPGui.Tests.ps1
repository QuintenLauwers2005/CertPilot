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
        Mock Get-Credential -ModuleName CertPilot { throw 'het venster vraagt geen account in de console' }
        $script:existing = Join-Path $TestDrive 'CertPilot.psd1'
        Set-Content -LiteralPath $script:existing -Value '@{}'
    }

    It 'toont het venster met het eigen Windows-account, en logt start en einde' -Skip:(-not $script:canShowWpf) {
        Start-CPGui -ConfigurationPath $script:existing
        $script:window.Shown | Should -BeTrue
        Should -Invoke Get-Credential -ModuleName CertPilot -Times 0 -Exactly
        Should -Invoke Initialize-CPGui -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
            $Credential -eq [System.Management.Automation.PSCredential]::Empty -and -not $FirstRun -and $ConfigurationFile -eq $script:existing
        }
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Venster gestart' }
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Message -eq 'Venster gesloten' }
        InModuleScope CertPilot { $script:CPGui } | Should -BeNullOrEmpty
    }

    It 'gebruikt een meegegeven account en configuratie' -Skip:(-not $script:canShowWpf) {
        $credential = [System.Management.Automation.PSCredential]::new('lab\ander', (ConvertTo-SecureString 'x' -AsPlainText -Force))
        Start-CPGui -Credential $credential -ConfigurationPath $script:existing
        Should -Invoke Import-CPConfiguration -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Path -eq $script:existing }
        Should -Invoke Initialize-CPGui -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $ConfigurationPath -eq $script:existing -and $Credential.UserName -eq 'lab\ander' }
    }

    It 'opent zonder configuratiebestand op Instellingen, met een lege configuratie' -Skip:(-not $script:canShowWpf) {
        $missing = Join-Path $TestDrive 'Nieuw\CertPilot.psd1'
        Start-CPGui -ConfigurationPath $missing
        Should -Invoke Import-CPConfiguration -ModuleName CertPilot -Times 0 -Exactly
        Should -Invoke Initialize-CPGui -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
            $FirstRun -and $ConfigurationFile -eq $missing -and @($Configuration.Servers).Count -eq 0 -and $Configuration.WarningDays -eq 16
        }
        Test-Path -LiteralPath $missing | Should -BeFalse
    }

    It 'opent geen venster als de configuratie fout is' {
        Mock Import-CPConfiguration -ModuleName CertPilot { throw 'Servers ontbreekt' }
        { Start-CPGui -ConfigurationPath $script:existing } | Should -Throw -ExpectedMessage 'Servers ontbreekt'
        Should -Invoke Import-CPGuiWindow -ModuleName CertPilot -Times 0 -Exactly
    }
}

Describe 'Get-CPGuiDefaultConfiguration' {
    It 'heeft geen servers, de standaarddrempels, en de mappen naast de map van het bestand' {
        $file = Join-Path $TestDrive 'Module\Config\CertPilot.psd1'
        $configuration = InModuleScope CertPilot -Parameters @{ File = $file } { param($File) Get-CPGuiDefaultConfiguration -Path $File }
        @($configuration.Servers).Count | Should -Be 0
        $configuration.CriticalDays | Should -Be 7
        $configuration.WarningDays | Should -Be 16
        $configuration.LogPath | Should -Be (Join-Path $TestDrive 'Module\logs')
        $configuration.ReportPath | Should -Be (Join-Path $TestDrive 'Module\reports')
        $configuration.Discovery | Should -BeNullOrEmpty
    }

    It 'is hetzelfde standaardbestand als dat van Import-CPConfiguration' {
        InModuleScope CertPilot { Get-CPGuiDefaultConfigurationPath } |
            Should -Be (Join-Path -Path (Get-Module CertPilot).ModuleBase -ChildPath 'Config\CertPilot.psd1')
    }
}

Describe 'Get-CPGuiTaskStatus' {
    BeforeEach {
        $script:task = [PSCustomObject]@{ State = 'Ready'; Triggers = @([PSCustomObject]@{ StartBoundary = '2026-11-18T07:00:00' }) }
        $script:info = [PSCustomObject]@{ LastRunTime = [datetime]'2026-11-18 07:00:12'; LastTaskResult = 0 }
        Mock Get-ScheduledTask -ModuleName CertPilot { $script:task }
        Mock Get-ScheduledTaskInfo -ModuleName CertPilot { $script:info }
        Mock Get-CPAutoRenewalOutcome -ModuleName CertPilot { }
    }

    It 'zegt dat er geen taak is' {
        Mock Get-ScheduledTask -ModuleName CertPilot { }
        $status = InModuleScope CertPilot { Get-CPGuiTaskStatus }
        $status.Exists | Should -BeFalse
        $status.Text | Should -Be 'Er is nog geen geplande taak.'
    }

    It 'beschrijft de taak, het uur en de laatste uitvoering: <Name>' -ForEach @(
        @{ Name = 'code 0 zonder samenvatting in het log'; Result = 0; Expected = 'De taak bestaat: elke dag om 07:00. Laatste uitvoering: 18/11 07:00, geen samenvatting in het log gevonden; kijk het log van die dag na.' }
        @{ Name = 'niet alles gelukt'; Result = 1; Expected = '*18/11 07:00, niet alles gelukt (zie het log).' }
        @{ Name = 'gestopt'; Result = 2; Expected = '*gestopt door een fout (zie het log).' }
        @{ Name = 'een andere code'; Result = 2147942402; Expected = '*code 2147942402.' }
    ) {
        $script:info.LastTaskResult = $Result
        $status = InModuleScope CertPilot { Get-CPGuiTaskStatus }
        $status.Exists | Should -BeTrue
        $status.At | Should -Be '07:00'
        $status.Text | Should -BeLike $Expected
        Should -Invoke Get-ScheduledTask -ModuleName CertPilot -ParameterFilter { $TaskPath -eq '\CertPilot\' -and $TaskName -eq 'CertPilot vernieuwing' }
    }

    It 'leest het resultaat uit het log, ook als Taakplanner 0 zegt: <Name>' -ForEach @(
        @{ Name = 'gelukt'; Run = @{ Success = $true; Stopped = $false; Detail = '15 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt' }
            Expected = '*18/11 07:00, geslaagd (15 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt).' }
        @{ Name = 'onbereikbaar'; Run = @{ Success = $false; Stopped = $false; Detail = '0 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt, 1 server(s) niet bereikbaar: WEB1' }
            Expected = '*18/11 07:00, niet alles gelukt: 0 certificaten, 0 te vernieuwen, 0 geinstalleerd, 0 mislukt, 1 server(s) niet bereikbaar: WEB1.' }
        @{ Name = 'gestopt'; Run = @{ Success = $false; Stopped = $true; Detail = 'Accountbestand niet gevonden' }
            Expected = '*18/11 07:00, gestopt door een fout: Accountbestand niet gevonden.' }
    ) {
        $script:run = [PSCustomObject]$Run
        Mock Get-CPAutoRenewalOutcome -ModuleName CertPilot { $script:run }
        (InModuleScope CertPilot { Get-CPGuiTaskStatus }).Text | Should -BeLike $Expected
        Should -Invoke Get-CPAutoRenewalOutcome -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Since -eq [datetime]'2026-11-18 07:00:12' }
    }

    It 'kijkt niet in het log als de taak nu loopt' {
        $script:info.LastTaskResult = 267009
        (InModuleScope CertPilot { Get-CPGuiTaskStatus }).Text | Should -BeLike '*18/11 07:00, loopt nu.'
        Should -Invoke Get-CPAutoRenewalOutcome -ModuleName CertPilot -Times 0 -Exactly
    }

    It 'valt terug op de code als het log niet te lezen is' {
        Mock Get-CPAutoRenewalOutcome -ModuleName CertPilot { throw 'geen toegang' }
        $script:info.LastTaskResult = 1
        (InModuleScope CertPilot { Get-CPGuiTaskStatus }).Text | Should -BeLike '*niet alles gelukt (zie het log).'
    }

    It 'zegt het als de taak nog nooit liep, of uit staat' {
        $script:info.LastRunTime = [datetime]'1999-11-30'
        $script:task.State = 'Disabled'
        (InModuleScope CertPilot { Get-CPGuiTaskStatus }).Text | Should -Be 'De taak bestaat: elke dag om 07:00. Laatste uitvoering: nog niet uitgevoerd. De taak staat uit.'
    }
}

Describe 'Instellingen in het venster' -Skip:(-not $script:canShowWpf) {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
        Mock Invoke-Item -ModuleName CertPilot { }
        Mock Get-CPGuiTaskStatus -ModuleName CertPilot { [PSCustomObject]@{ Exists = $script:taskExists; At = '06:30'; Text = 'taakstatus' } }
        Mock Show-CPGuiMessageBox -ModuleName CertPilot { $script:messageText = $Text; $script:answer }
        Mock Invoke-CPGuiJob -ModuleName CertPilot {
            $script:jobScript = $ScriptBlock
            $script:jobParameters = $Parameters
            $script:jobCount++
            & $OnComplete $script:jobResult $script:jobMessages
        }
        $script:taskExists = $false
        $script:answer = 'Yes'
        $script:messageText = $null
        $script:jobCount = 0
        $script:jobResult = @()
        $script:jobMessages = @()
        $script:file = Join-Path $TestDrive 'Config\CertPilot.psd1'
        $script:configuration = [PSCustomObject]@{
            Path = $script:file; Servers = [string[]]@('WEB1'); CriticalDays = 7; WarningDays = 16
            LogPath = 'C:\CertPilot\logs'; ReportPath = 'C:\CertPilot\reports'; Discovery = $null
        }
        $script:open = {
            param([switch]$FirstRun)
            InModuleScope CertPilot -Parameters @{ Configuration = $script:configuration; File = $script:file; FirstRun = [bool]$FirstRun } {
                param($Configuration, $File, $FirstRun)
                Initialize-CPGui -Window (Import-CPGuiWindow) -Configuration $Configuration -ConfigurationFile $File -FirstRun:$FirstRun
            }
            InModuleScope CertPilot { $script:CPGui }
        }
        $script:click = {
            param($button)
            $button.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
        }
        $script:gui = & $script:open
    }

    It 'vult het tabblad met de configuratie en het account' {
        $c = $script:gui.Controls
        @($script:gui.ServerItems) | Should -Be @('WEB1')
        $c.CriticalDaysBox.Text | Should -Be '7'
        $c.WarningDaysBox.Text | Should -Be '16'
        $c.LogPathBox.Text | Should -Be 'C:\CertPilot\logs'
        $c.ConfigPathText.Text | Should -BeLike "Configuratiebestand: $($script:file).*"
        $c.WelcomePanel.Visibility | Should -Be 'Collapsed'
        $c.AccountText.Text | Should -BeLike 'Het venster gebruikt je eigen Windows-account*'
        $c.TestConnectionButton.IsEnabled | Should -BeTrue
    }

    It 'toont een welkom bij een eerste start, en start geen inventaris zonder servers' {
        $script:configuration.Servers = [string[]]@()
        $gui = & $script:open -FirstRun
        $gui.Controls.WelcomePanel.Visibility | Should -Be 'Visible'
        $gui.Controls.ConfigPathText.Text | Should -Be "Opslaan maakt het configuratiebestand $($script:file)."
        $gui.Controls.SubtitleText.Text | Should -Be 'Nog geen servers ingesteld'
        $gui.Controls.ReloadButton.IsEnabled | Should -BeFalse
        $gui.Controls.TestConnectionButton.IsEnabled | Should -BeFalse
        InModuleScope CertPilot { Invoke-CPGuiInventory }
        $script:jobCount | Should -Be 0
        $gui.Controls.StatusText.Text | Should -Be 'Er zijn nog geen servers. Voeg ze toe bij Instellingen, en klik op Opslaan.'
    }

    Context 'servers' {
        It 'voegt een server toe met de knop, en maakt het veld leeg' {
            $script:gui.Controls.ServerBox.Text = ' web2.contoso.local '
            & $script:click $script:gui.Controls.AddServerButton
            @($script:gui.ServerItems) | Should -Be @('WEB1', 'web2.contoso.local')
            $script:gui.Controls.ServerBox.Text | Should -Be ''
            $script:gui.Controls.StatusText.Text | Should -Be 'web2.contoso.local toegevoegd. Test de verbinding, en klik op Opslaan.'
        }

        It 'voegt een server toe met Enter' {
            $script:gui.Controls.ServerBox.Text = '10.0.0.5'
            $key = [System.Windows.Input.KeyEventArgs]::new([System.Windows.Input.Keyboard]::PrimaryDevice,
                [System.Windows.Interop.HwndSource]::new(0, 0, 0, 0, 0, 'test', [IntPtr]::Zero), 0, [System.Windows.Input.Key]::Return)
            $key.RoutedEvent = [System.Windows.Input.Keyboard]::KeyDownEvent
            $script:gui.Controls.ServerBox.RaiseEvent($key)
            @($script:gui.ServerItems) | Should -Contain '10.0.0.5'
        }

        It 'voegt deze pc toe als localhost' {
            & $script:click $script:gui.Controls.LocalhostButton
            @($script:gui.ServerItems) | Should -Be @('WEB1', 'localhost')
        }

        It 'weigert <Name>' -ForEach @(
            @{ Name = 'een leeg veld'; Text = '  '; Expected = 'Typ eerst de naam of het IP-adres van een server.' }
            @{ Name = 'een naam met een spatie'; Text = 'web 1'; Expected = '"web 1" is geen geldige servernaam*' }
            @{ Name = 'een server die er al staat'; Text = 'web1'; Expected = 'web1 staat al in de lijst.' }
        ) {
            $script:gui.Controls.ServerBox.Text = $Text
            & $script:click $script:gui.Controls.AddServerButton
            @($script:gui.ServerItems) | Should -Be @('WEB1')
            $script:gui.Controls.StatusText.Text | Should -BeLike $Expected
        }

        It 'verwijdert de geselecteerde servers' {
            & $script:click $script:gui.Controls.LocalhostButton
            $script:gui.Controls.ServerList.SelectedItems.Add('WEB1')
            & $script:click $script:gui.Controls.RemoveServerButton
            @($script:gui.ServerItems) | Should -Be @('localhost')
        }
    }

    Context 'verbinding testen' {
        It 'test de servers uit de lijst, ook als ze nog niet opgeslagen zijn, en toont de uitleg' {
            & $script:click $script:gui.Controls.LocalhostButton
            $script:jobResult = @(
                [PSCustomObject]@{ ComputerName = 'WEB1'; Status = 'OK'; Message = 'Verbonden als administrator. IIS draait.' }
                [PSCustomObject]@{ ComputerName = 'localhost'; Status = 'Fout'; Message = 'Remoting staat niet aan op deze pc.' }
            )
            & $script:click $script:gui.Controls.TestConnectionButton
            $script:jobParameters.ComputerName | Should -Be @('WEB1', 'localhost')
            $script:gui.ConnectionRows.Count | Should -Be 2
            $script:gui.Controls.ConnectionGrid.Visibility | Should -Be 'Visible'
            $script:gui.Controls.StatusText.Text | Should -Be 'Verbinding in orde met 1 van 2 server(s). De uitleg staat in de tabel.'
        }

        It 'zegt het als alles in orde is' {
            $script:jobResult = @([PSCustomObject]@{ ComputerName = 'WEB1'; Status = 'OK'; Message = 'ok' })
            & $script:click $script:gui.Controls.TestConnectionButton
            $script:gui.Controls.StatusText.Text | Should -Be 'Verbinding in orde met alle 1 server(s).'
        }

        It 'toont een fout van de taak zelf' {
            $script:jobMessages = @('runspace kapot')
            & $script:click $script:gui.Controls.TestConnectionButton
            $script:gui.Controls.ConnectionGrid.Visibility | Should -Be 'Collapsed'
            $script:gui.Controls.StatusText.Text | Should -Be 'De verbindingstest gaf geen resultaat: runspace kapot'
        }

        It 'roept Test-CPServerConnection aan in de taak, met het account' {
            Mock Test-CPServerConnection -ModuleName CertPilot { "getest: $($ComputerName -join ',') als $($Credential.UserName)" }
            InModuleScope CertPilot { $script:CPGui.Credential = [System.Management.Automation.PSCredential]::new('lab\admin', (ConvertTo-SecureString 'x' -AsPlainText -Force)) }
            & $script:click $script:gui.Controls.TestConnectionButton
            $call = @{ ScriptBlock = $script:jobScript; Parameters = $script:jobParameters }
            InModuleScope CertPilot -Parameters @{ Call = $call } {
                param($Call)
                & $Call.ScriptBlock -ComputerName $Call.Parameters.ComputerName -Credential $Call.Parameters.Credential
            } | Should -Be 'getest: WEB1 als lab\admin'
        }
    }

    Context 'opslaan' {
        BeforeEach {
            Mock Save-CPConfiguration -ModuleName CertPilot {
                $script:saved = $Value
                [PSCustomObject]@{ Path = $Path; Servers = [string[]]$Value.Servers; CriticalDays = 5; WarningDays = 30; LogPath = 'C:\CertPilot\logs'; ReportPath = 'C:\CertPilot\reports'; Discovery = $null }
            }
            $script:saved = $null
        }

        It 'schrijft servers en drempels, laat een ongewijzigde map weg, en laadt de inventaris opnieuw' {
            & $script:click $script:gui.Controls.LocalhostButton
            $script:gui.Controls.CriticalDaysBox.Text = '5'
            $script:gui.Controls.WarningDaysBox.Text = ' 30 '
            & $script:click $script:gui.Controls.SaveSettingsButton

            Should -Invoke Save-CPConfiguration -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Path -eq $script:file }
            $script:saved.Servers | Should -Be @('WEB1', 'localhost')
            $script:saved.CriticalDays | Should -Be 5
            $script:saved.WarningDays | Should -Be 30
            $script:saved.ContainsKey('LogPath') | Should -BeFalse
            $script:gui = InModuleScope CertPilot { $script:CPGui }
            $script:gui.Configuration.CriticalDays | Should -Be 5
            $script:gui.Controls.SubtitleText.Text | Should -Be 'Servers: WEB1, localhost'
            $script:gui.Controls.SettingsErrorText.Visibility | Should -Be 'Collapsed'
            $script:jobCount | Should -Be 1
        }

        It 'schrijft een map als ze veranderd is' {
            $script:gui.Controls.ReportPathBox.Text = 'D:\rapporten'
            & $script:click $script:gui.Controls.SaveSettingsButton
            $script:saved.ReportPath | Should -Be 'D:\rapporten'
        }

        It 'na een eerste start: geen welkom meer' {
            $script:configuration.Servers = [string[]]@()
            $gui = & $script:open -FirstRun
            & $script:click $gui.Controls.LocalhostButton
            & $script:click $gui.Controls.SaveSettingsButton
            $gui = InModuleScope CertPilot { $script:CPGui }
            $gui.FirstRun | Should -BeFalse
            $gui.Controls.WelcomePanel.Visibility | Should -Be 'Collapsed'
        }

        It 'slaat niet op en toont de problemen: <Name>' -ForEach @(
            @{ Name = 'geen servers'; Servers = @(); Critical = '7'; Warning = '16'; Expected = '*Voeg minstens een server toe*' }
            @{ Name = 'geen getal'; Servers = @('WEB1'); Critical = 'zeven'; Warning = '16'; Expected = 'Kritiek: geef een aantal dagen tussen 1 en 3650.' }
            @{ Name = 'buiten de grenzen'; Servers = @('WEB1'); Critical = '7'; Warning = '4000'; Expected = 'Waarschuwing: geef een aantal dagen tussen 1 en 3650.' }
            @{ Name = 'Kritiek niet kleiner'; Servers = @('WEB1'); Critical = '20'; Warning = '16'; Expected = 'Kritiek moet minder dagen zijn dan Waarschuwing.' }
        ) {
            $script:gui.ServerItems.Clear()
            foreach ($server in $Servers) { $script:gui.ServerItems.Add($server) }
            $script:gui.Controls.CriticalDaysBox.Text = $Critical
            $script:gui.Controls.WarningDaysBox.Text = $Warning
            & $script:click $script:gui.Controls.SaveSettingsButton
            Should -Invoke Save-CPConfiguration -ModuleName CertPilot -Times 0 -Exactly
            $script:gui.Controls.SettingsErrorText.Visibility | Should -Be 'Visible'
            $script:gui.Controls.SettingsErrorText.Text | Should -BeLike $Expected
        }

        It 'toont een fout van Save-CPConfiguration, en houdt de oude configuratie' {
            Mock Save-CPConfiguration -ModuleName CertPilot { throw 'Toegang tot het bestand geweigerd' }
            & $script:click $script:gui.Controls.SaveSettingsButton
            $script:gui.Controls.SettingsErrorText.Text | Should -Be 'Toegang tot het bestand geweigerd'
            (InModuleScope CertPilot { $script:CPGui.Configuration }).WarningDays | Should -Be 16
            $script:jobCount | Should -Be 0
        }
    }

    Context 'account' {
        It 'gebruikt het ingevulde account, en maakt het wachtwoordveld leeg' {
            $script:gui.Controls.AccountUserBox.Text = ' CONTOSO\admin '
            $script:gui.Controls.AccountPasswordBox.Password = 'geheim'
            & $script:click $script:gui.Controls.AccountUseButton
            $credential = InModuleScope CertPilot { $script:CPGui.Credential }
            $credential.UserName | Should -Be 'CONTOSO\admin'
            $credential.GetNetworkCredential().Password | Should -Be 'geheim'
            $script:gui.Controls.AccountPasswordBox.Password | Should -Be ''
            $script:gui.Controls.AccountText.Text | Should -BeLike 'Het venster gebruikt het account CONTOSO\admin.*'
        }

        It 'vraagt gebruiker en wachtwoord als er een ontbreekt' {
            $script:gui.Controls.AccountUserBox.Text = 'CONTOSO\admin'
            & $script:click $script:gui.Controls.AccountUseButton
            InModuleScope CertPilot { $script:CPGui.Credential } | Should -Be ([System.Management.Automation.PSCredential]::Empty)
            $script:gui.Controls.StatusText.Text | Should -BeLike 'Vul een gebruiker en een wachtwoord in*'
        }

        It 'gaat terug naar het eigen Windows-account' {
            InModuleScope CertPilot { $script:CPGui.Credential = [System.Management.Automation.PSCredential]::new('lab\admin', (ConvertTo-SecureString 'x' -AsPlainText -Force)) }
            & $script:click $script:gui.Controls.AccountWindowsButton
            InModuleScope CertPilot { $script:CPGui.Credential } | Should -Be ([System.Management.Automation.PSCredential]::Empty)
            $script:gui.Controls.AccountText.Text | Should -BeLike 'Het venster gebruikt je eigen Windows-account*'
        }
    }

    Context 'rapport' {
        BeforeEach {
            $script:jobResult = @(New-StatusItem -Name 'ok-01' -DaysRemaining 200 -Status 'OK')
            & $script:click $script:gui.Controls.ReloadButton
        }

        It 'maakt het rapport, toont beide bestanden met knoppen, en opent zelf niets' {
            Mock Export-CPReport -ModuleName CertPilot { [System.IO.FileInfo]'C:\r\r.csv'; [System.IO.FileInfo]'C:\r\r.html' }
            $script:gui.Controls.ReportButton.IsEnabled | Should -BeTrue
            & $script:click $script:gui.Controls.ReportButton
            $c = $script:gui.Controls
            Should -Invoke Export-CPReport -ModuleName CertPilot -Times 1 -Exactly
            Should -Invoke Invoke-Item -ModuleName CertPilot -Times 0 -Exactly
            $c.ResultPanel.Visibility | Should -Be 'Visible'
            $c.ResultTitle.Text | Should -Be 'Rapport geschreven: 1 certificaten'
            $c.ResultText.Text | Should -Be ("HTML (om te lezen of af te drukken): C:\r\r.html{0}CSV (voor Excel): C:\r\r.csv" -f [Environment]::NewLine)
            $c.ReportActions.Visibility | Should -Be 'Visible'
            $c.StatusText.Text | Should -Be 'Rapport geschreven in HTML en CSV.'
        }

        It 'opent het HTML-bestand, het CSV-bestand of de map met de knoppen' {
            Mock Export-CPReport -ModuleName CertPilot { [System.IO.FileInfo]'C:\r\r.csv'; [System.IO.FileInfo]'C:\r\r.html' }
            Mock Start-Process -ModuleName CertPilot { }
            & $script:click $script:gui.Controls.ReportButton
            & $script:click $script:gui.Controls.OpenHtmlButton
            & $script:click $script:gui.Controls.OpenCsvButton
            & $script:click $script:gui.Controls.OpenFolderButton
            Should -Invoke Invoke-Item -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'C:\r\r.html' }
            Should -Invoke Invoke-Item -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'C:\r\r.csv' }
            Should -Invoke Start-Process -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $FilePath -eq 'explorer.exe' -and ($ArgumentList -join ' ') -eq '/select,"C:\r\r.csv"'
            }
        }

        It 'verbergt de knoppen van het rapport bij het resultaat van een vernieuwing' {
            Mock Export-CPReport -ModuleName CertPilot { [System.IO.FileInfo]'C:\r\r.csv'; [System.IO.FileInfo]'C:\r\r.html' }
            & $script:click $script:gui.Controls.ReportButton
            InModuleScope CertPilot { Show-CPGuiResult -Summary ([PSCustomObject]@{ Text = '1 Geinstalleerd'; Lines = @(); Success = $true }) }
            $script:gui.Controls.ReportActions.Visibility | Should -Be 'Collapsed'
        }

        It 'toont een fout van het rapport' {
            Mock Export-CPReport -ModuleName CertPilot { throw 'schijf vol' }
            & $script:click $script:gui.Controls.ReportButton
            $script:gui.Controls.StatusText.Text | Should -Be 'Het rapport werd niet geschreven: schijf vol'
            Should -Invoke Invoke-Item -ModuleName CertPilot -Times 0 -Exactly
        }
    }

    It 'wijst bij een onbereikbare server naar Verbinding testen' {
        $script:jobMessages = @('Server WEB1 mislukt: Access is denied.')
        & $script:click $script:gui.Controls.ReloadButton
        $script:gui.Controls.WarningText.Text | Should -BeLike '*Tip: bij Instellingen test "Verbinding testen" elke server*'
    }

    Context 'geplande taak' {
        BeforeEach {
            Mock Register-CPScheduledTask -ModuleName CertPilot { }
            Mock Unregister-CPScheduledTask -ModuleName CertPilot { }
            # TestDrive blijft binnen een Context bestaan: elke test een eigen bestand.
            $script:accountFile = Join-Path $TestDrive ('Account\{0}.xml' -f [guid]::NewGuid().ToString('N'))
            $script:register = {
                InModuleScope CertPilot -Parameters @{ File = $script:accountFile } { param($File) Invoke-CPGuiTaskRegistration -AccountFile $File }
            }
            InModuleScope CertPilot { $script:CPGui.Credential = [System.Management.Automation.PSCredential]::new('lab\admin', (ConvertTo-SecureString 'geheim' -AsPlainText -Force)) }
        }

        It 'toont de toestand van de taak als het tabblad opent' {
            $script:taskExists = $true
            $script:gui.Controls.Tabs.SelectedItem = $script:gui.Controls.SettingsTab
            $script:gui.Controls.TaskStatusText.Text | Should -Be 'taakstatus'
            $script:gui.Controls.TaskTimeBox.Text | Should -Be '06:30'
            $script:gui.Controls.TaskRegisterButton.Content | Should -Be 'Taak bijwerken'
            $script:gui.Controls.TaskRemoveButton.IsEnabled | Should -BeTrue
        }

        It 'bewaart het account versleuteld en maakt de taak, na een bevestiging' {
            $script:gui.Controls.TaskTimeBox.Text = '6:15'
            $script:gui.Controls.TaskWarningCheck.IsChecked = $true
            & $script:register
            $script:messageText | Should -BeLike '*elke dag om 06:15 vernieuwt wat waarschuwing, kritiek, vervallen is*met het account lab\admin*'
            (Import-Clixml -LiteralPath $script:accountFile).GetNetworkCredential().Password | Should -Be 'geheim'
            Should -Invoke Register-CPScheduledTask -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $AccountFile -eq $script:accountFile -and $At.ToString('HH:mm') -eq '06:15' -and $RemoveOldCertificate -and $Force -and
                ($Status -join ',') -eq 'Waarschuwing,Kritiek,Vervallen' -and -not $PesterBoundParameters.ContainsKey('ConfigurationPath')
            }
            $script:gui.Controls.StatusText.Text | Should -Be 'De geplande taak draait elke dag om 06:15.'
        }

        It 'doet niets als het antwoord nee is' {
            $script:answer = 'No'
            & $script:register
            Should -Invoke Register-CPScheduledTask -ModuleName CertPilot -Times 0 -Exactly
            Test-Path -LiteralPath $script:accountFile | Should -BeFalse
        }

        It 'vraagt een account als het venster het Windows-account gebruikt' {
            InModuleScope CertPilot { $script:CPGui.Credential = [System.Management.Automation.PSCredential]::Empty }
            & $script:register
            $script:messageText | Should -BeLike 'De geplande taak heeft een account nodig*'
            Should -Invoke Register-CPScheduledTask -ModuleName CertPilot -Times 0 -Exactly
        }

        It 'weigert een uur dat geen uur is' {
            $script:gui.Controls.TaskTimeBox.Text = '25:00'
            & $script:register
            $script:gui.Controls.StatusText.Text | Should -Be '"25:00" is geen uur. Schrijf het als 07:00.'
            Should -Invoke Show-CPGuiMessageBox -ModuleName CertPilot -Times 0 -Exactly
        }

        It 'toont een fout van Register-CPScheduledTask' {
            Mock Register-CPScheduledTask -ModuleName CertPilot { throw 'Toegang geweigerd' }
            & $script:register
            $script:gui.Controls.StatusText.Text | Should -Be 'De taak werd niet gemaakt: Toegang geweigerd'
        }

        It 'verwijdert de taak na een bevestiging' {
            $script:taskExists = $true
            & $script:click $script:gui.Controls.TaskRemoveButton
            Should -Invoke Unregister-CPScheduledTask -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $TaskName -eq 'CertPilot vernieuwing' }
            $script:gui.Controls.StatusText.Text | Should -Be 'De geplande taak is verwijderd.'
        }
    }
}

Describe 'Meldingen in het venster' -Skip:(-not $script:canShowWpf) {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
        Mock Show-CPGuiMessageBox -ModuleName CertPilot { $script:messageText = $Text; $script:answer }
        Mock Invoke-CPGuiJob -ModuleName CertPilot {
            $script:jobScript = $ScriptBlock
            $script:jobParameters = $Parameters
            & $OnComplete $script:jobResult $script:jobMessages
        }
        Mock Save-CPConfiguration -ModuleName CertPilot {
            $script:saved = $Value
            $notification = if ($Value.Notification) {
                [PSCustomObject]@{ TeamsWebhookFile = [Environment]::ExpandEnvironmentVariables($Value.Notification.TeamsWebhookFile); When = $Value.Notification.When }
            }
            [PSCustomObject]@{ Path = $Path; Servers = [string[]]@('WEB1'); CriticalDays = 7; WarningDays = 16; Notification = $notification; Discovery = $null }
        }
        $script:answer = 'Yes'
        $script:saved = $null
        $script:jobResult = @($true)
        $script:jobMessages = @()
        $script:folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:webhookFile = Join-Path $script:folder 'teams-webhook.txt'
        $script:url = 'https://example.invalid/workflows/abc?sig=geheim'
        $script:open = {
            param($Notification)
            $configuration = [PSCustomObject]@{
                Path = 'C:\test.psd1'; Servers = [string[]]@('WEB1'); CriticalDays = 7; WarningDays = 16; Notification = $Notification; Discovery = $null
            }
            InModuleScope CertPilot -Parameters @{ Configuration = $configuration; Default = (Join-Path $script:folder 'standaard\teams-webhook.txt') } {
                param($Configuration, $Default)
                $script:CPGuiWebhookFile = $Default
                Initialize-CPGui -Window (Import-CPGuiWindow) -Configuration $Configuration -ConfigurationFile 'C:\test.psd1'
            }
            InModuleScope CertPilot { $script:CPGui }
        }
        $script:click = {
            param($button)
            $button.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
        }
    }

    AfterEach {
        InModuleScope CertPilot { $script:CPGuiWebhookFile = '%LOCALAPPDATA%\CertPilot\teams-webhook.txt' }
    }

    It 'zegt dat meldingen uit staan, en kiest standaard "als er iets vernieuwd werd of misliep"' {
        $gui = & $script:open $null
        $gui.Controls.NotificationStatusText.Text | Should -Be 'Meldingen staan uit.'
        $gui.Controls.NotificationWhenBox.SelectedItem.Tag | Should -Be 'OnChange'
        $gui.Controls.NotificationOffButton.IsEnabled | Should -BeFalse
    }

    It 'toont aan, wanneer en het bestand, maar nooit het adres' {
        $null = New-Item -Path $script:webhookFile -ItemType File -Force -Value $script:url
        $gui = & $script:open ([PSCustomObject]@{ TeamsWebhookFile = $script:webhookFile; When = 'Always' })
        $gui.Controls.NotificationStatusText.Text | Should -Be ("Meldingen staan aan: na elke uitvoering. Het adres staat in $($script:webhookFile); vul een nieuw adres in om het te vervangen.")
        $gui.Controls.NotificationWhenBox.SelectedItem.Tag | Should -Be 'Always'
        $gui.Controls.NotificationUrlBox.Password | Should -Be ''
        $gui.Controls.NotificationOffButton.IsEnabled | Should -BeTrue
    }

    It 'waarschuwt als het bestand met het adres ontbreekt' {
        $gui = & $script:open ([PSCustomObject]@{ TeamsWebhookFile = $script:webhookFile; When = 'OnChange' })
        $gui.Controls.NotificationStatusText.Text | Should -BeLike '*Let op: dat bestand bestaat niet; plak het adres opnieuw.'
    }

    It 'bewaart een nieuw adres buiten de configuratie, en zet het blok Notification met het pad' {
        $gui = & $script:open $null
        $gui.Controls.NotificationUrlBox.Password = $script:url
        $gui.Controls.NotificationWhenBox.SelectedIndex = 1
        & $script:click $gui.Controls.NotificationSaveButton
        $default = Join-Path $script:folder 'standaard\teams-webhook.txt'
        Get-Content -LiteralPath $default -Raw | Should -BeExactly $script:url
        $script:saved.Notification.TeamsWebhookFile | Should -Be $default
        $script:saved.Notification.When | Should -Be 'OnFailure'
        $gui.Controls.NotificationUrlBox.Password | Should -Be ''
        $gui.Controls.StatusText.Text | Should -Be 'Meldingen in Teams staan aan: alleen als er iets misliep.'
        Should -Invoke Write-CPLog -ModuleName CertPilot -Times 0 -ParameterFilter { $Message -like '*example.invalid*' }
    }

    It 'past alleen Wanneer aan zonder nieuw adres, en houdt het bestaande bestand' {
        $null = New-Item -Path $script:webhookFile -ItemType File -Force -Value $script:url
        $gui = & $script:open ([PSCustomObject]@{ TeamsWebhookFile = $script:webhookFile; When = 'OnChange' })
        $gui.Controls.NotificationWhenBox.SelectedIndex = 2
        & $script:click $gui.Controls.NotificationSaveButton
        $script:saved.Notification.TeamsWebhookFile | Should -Be $script:webhookFile
        $script:saved.Notification.When | Should -Be 'Always'
        Get-Content -LiteralPath $script:webhookFile -Raw | Should -BeExactly $script:url
    }

    It 'weigert <Name>' -ForEach @(
        @{ Name = 'opslaan zonder adres'; Url = ''; Expected = 'Plak eerst het webhook-adres uit de workflow in Teams.' }
        @{ Name = 'een adres zonder https'; Url = 'http://example.invalid/x'; Expected = 'Dat is geen webhook-adres*' }
    ) {
        $gui = & $script:open $null
        $gui.Controls.NotificationUrlBox.Password = $Url
        & $script:click $gui.Controls.NotificationSaveButton
        $gui.Controls.StatusText.Text | Should -BeLike $Expected
        Should -Invoke Save-CPConfiguration -ModuleName CertPilot -Times 0 -Exactly
    }

    It 'vraagt eerst de servers op te slaan bij een eerste start' {
        $gui = & $script:open $null
        InModuleScope CertPilot { $script:CPGui.FirstRun = $true }
        $gui.Controls.NotificationUrlBox.Password = $script:url
        & $script:click $gui.Controls.NotificationSaveButton
        $gui.Controls.StatusText.Text | Should -BeLike 'Sla eerst de servers op*'
        Should -Invoke Save-CPConfiguration -ModuleName CertPilot -Times 0 -Exactly
    }

    It 'zet meldingen uit na een bevestiging, en laat het bestand staan' {
        $null = New-Item -Path $script:webhookFile -ItemType File -Force -Value $script:url
        $gui = & $script:open ([PSCustomObject]@{ TeamsWebhookFile = $script:webhookFile; When = 'OnChange' })
        & $script:click $gui.Controls.NotificationOffButton
        $script:messageText | Should -BeLike "Meldingen in Teams uitzetten?*$($script:webhookFile)*"
        $script:saved.ContainsKey('Notification') | Should -BeTrue
        $script:saved.Notification | Should -BeNullOrEmpty
        $gui.Controls.NotificationStatusText.Text | Should -Be 'Meldingen staan uit.'
        Test-Path -LiteralPath $script:webhookFile | Should -BeTrue
    }

    It 'zet niets uit als het antwoord nee is' {
        $script:answer = 'No'
        $gui = & $script:open ([PSCustomObject]@{ TeamsWebhookFile = $script:webhookFile; When = 'OnChange' })
        & $script:click $gui.Controls.NotificationOffButton
        Should -Invoke Save-CPConfiguration -ModuleName CertPilot -Times 0 -Exactly
    }

    It 'toont een fout van Save-CPConfiguration' {
        Mock Save-CPConfiguration -ModuleName CertPilot { throw 'bestand is alleen-lezen' }
        $gui = & $script:open $null
        $gui.Controls.NotificationUrlBox.Password = $script:url
        & $script:click $gui.Controls.NotificationSaveButton
        $gui.Controls.SettingsErrorText.Text | Should -Be 'bestand is alleen-lezen'
        $gui.Controls.StatusText.Text | Should -Be 'Meldingen niet opgeslagen: kijk de rode melding na.'
    }

    Context 'testmelding' {
        It 'test een ingevuld adres voor het opgeslagen is' {
            $gui = & $script:open $null
            $gui.Controls.NotificationUrlBox.Password = $script:url
            & $script:click $gui.Controls.NotificationTestButton
            $script:jobParameters.Url | Should -Be $script:url
            $script:jobParameters.WebhookFile | Should -Be ''
            $gui.Controls.StatusText.Text | Should -Be 'Testmelding verstuurd. Kijk in het Teams-kanaal; het kan een minuut duren.'
        }

        It 'gebruikt anders het bewaarde adres' {
            $gui = & $script:open ([PSCustomObject]@{ TeamsWebhookFile = $script:webhookFile; When = 'OnChange' })
            & $script:click $gui.Controls.NotificationTestButton
            $script:jobParameters.Url | Should -Be ''
            $script:jobParameters.WebhookFile | Should -Be $script:webhookFile
        }

        It 'toont waarom de testmelding niet vertrok' {
            $script:jobResult = @($false)
            $script:jobMessages = @('Teams-melding niet verstuurd: 404 Not Found')
            $gui = & $script:open ([PSCustomObject]@{ TeamsWebhookFile = $script:webhookFile; When = 'OnChange' })
            & $script:click $gui.Controls.NotificationTestButton
            $gui.Controls.StatusText.Text | Should -Be 'Testmelding niet verstuurd: Teams-melding niet verstuurd: 404 Not Found'
        }

        It 'vraagt een adres als er niets is' {
            $gui = & $script:open $null
            & $script:click $gui.Controls.NotificationTestButton
            $gui.Controls.StatusText.Text | Should -Be 'Plak eerst het webhook-adres uit de workflow in Teams.'
            Should -Invoke Invoke-CPGuiJob -ModuleName CertPilot -Times 0 -Exactly
        }

        It 'stuurt in de taak via een tijdelijk bestand, en ruimt het op' {
            Mock Send-CPTeamsNotification -ModuleName CertPilot {
                $script:sentFile = $WebhookFile
                $script:sentUrl = Get-Content -LiteralPath $WebhookFile -Raw
                $script:sentTitle = $Title
                $true
            }
            $gui = & $script:open $null
            $gui.Controls.NotificationUrlBox.Password = $script:url
            & $script:click $gui.Controls.NotificationTestButton
            $call = @{ ScriptBlock = $script:jobScript; Parameters = $script:jobParameters }
            InModuleScope CertPilot -Parameters @{ Call = $call } {
                param($Call)
                & $Call.ScriptBlock -Url $Call.Parameters.Url -WebhookFile $Call.Parameters.WebhookFile
            } | Should -BeTrue
            $script:sentUrl | Should -BeExactly $script:url
            $script:sentTitle | Should -Be 'CertPilot: testmelding'
            Test-Path -LiteralPath $script:sentFile | Should -BeFalse
        }
    }
}

Describe 'Get-CPGuiLocalText' {
    It 'zegt wat er ontbreekt, met de knop die het oplost' {
        $text = InModuleScope CertPilot { Get-CPGuiLocalText -Readiness ([PSCustomObject]@{ IsAdmin = $false; Remoting = $false; IIS = $false }) }
        $lines = $text -split [Environment]::NewLine
        $lines.Count | Should -Be 3
        $lines[0] | Should -BeLike '*niet als administrator*"Opnieuw openen als administrator"*'
        $lines[1] | Should -BeLike '*Remoting staat uit*"Remoting aanzetten"*'
        $lines[2] | Should -BeLike '*IIS staat niet op deze pc*Aan de slag zonder labo*'
    }

    It 'zegt dat de pc klaar is als alles in orde is' {
        $text = InModuleScope CertPilot { Get-CPGuiLocalText -Readiness ([PSCustomObject]@{ IsAdmin = $true; Remoting = $true; IIS = $true }) }
        ($text -split [Environment]::NewLine)[0] | Should -Be 'Deze pc is klaar. Klik op Verbinding testen om het na te kijken.'
        $text | Should -BeLike '*- PowerShell draait als administrator.*- Remoting staat aan.*- IIS staat aan.'
    }
}

Describe 'Get-CPGuiAdminCommand' {
    It 'laadt de module en opent het venster met hetzelfde bestand, ook met een apostrof in het pad' {
        $command = InModuleScope CertPilot { Get-CPGuiAdminCommand -ModulePath "C:\it's\CertPilot.psd1" -ConfigurationPath 'C:\a b\CertPilot.psd1' }
        $command | Should -BeLike "*Import-Module -Name 'C:\it''s\CertPilot.psd1' -Force*Start-CPGui -ConfigurationPath 'C:\a b\CertPilot.psd1'*"
        $errors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseInput($command, [ref]$null, [ref]$errors)
        $errors | Should -BeNullOrEmpty
    }
}

Describe 'Deze pc in het venster' -Skip:(-not $script:canShowWpf) {
    BeforeEach {
        Mock Write-CPLog -ModuleName CertPilot { }
        Mock Show-CPGuiMessageBox -ModuleName CertPilot { $script:messageText = $Text; $script:answer }
        Mock Get-CPLocalReadiness -ModuleName CertPilot { $script:readiness }
        Mock Invoke-CPGuiJob -ModuleName CertPilot {
            # De taak echt uitvoeren, in dit proces, zodat de mocks gelden.
            & $OnComplete (& $ScriptBlock @Parameters) @()
        }
        Mock Stop-CPGuiJob -ModuleName CertPilot { }
        $script:answer = 'Yes'
        $script:readiness = [PSCustomObject]@{ IsAdmin = $false; Remoting = $false; IIS = $true }
        $script:open = {
            param([string[]]$Servers)
            $configuration = [PSCustomObject]@{
                Path = 'C:\test.psd1'; Servers = $Servers; CriticalDays = 7; WarningDays = 16; Notification = $null; Discovery = $null
            }
            InModuleScope CertPilot -Parameters @{ Configuration = $configuration } {
                param($Configuration)
                Initialize-CPGui -Window (Import-CPGuiWindow) -Configuration $Configuration -ConfigurationFile 'C:\test.psd1'
            }
            InModuleScope CertPilot { $script:CPGui }
        }
        $script:click = {
            param($button)
            $button.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
        }
    }

    It 'verbergt het paneel zonder deze pc in de lijst' {
        $gui = & $script:open @('WEB1')
        $gui.Controls.LocalPanel.Visibility | Should -Be 'Collapsed'
        Should -Invoke Get-CPLocalReadiness -ModuleName CertPilot -Times 0 -Exactly
    }

    It 'toont het paneel voor <Name>, met de knoppen die nodig zijn' -ForEach @(
        @{ Name = 'localhost' }
        @{ Name = '127.0.0.1' }
        @{ Name = [Environment]::MachineName }
    ) {
        $gui = & $script:open @('WEB1', $Name)
        $gui.Controls.LocalPanel.Visibility | Should -Be 'Visible'
        $gui.Controls.LocalText.Text | Should -BeLike '*niet als administrator*Remoting staat uit*IIS staat aan.'
        $gui.Controls.LocalRemotingButton.Visibility | Should -Be 'Visible'
        $gui.Controls.LocalAdminButton.Visibility | Should -Be 'Visible'
    }

    It 'verbergt de knoppen als alles in orde is' {
        $script:readiness = [PSCustomObject]@{ IsAdmin = $true; Remoting = $true; IIS = $true }
        $gui = & $script:open @('localhost')
        $gui.Controls.LocalActions.Visibility | Should -Be 'Collapsed'
        $gui.Controls.LocalText.Text | Should -BeLike 'Deze pc is klaar.*'
    }

    It 'verschijnt met "Deze pc toevoegen", verdwijnt bij Verwijderen, en kijkt de pc maar een keer na' {
        $gui = & $script:open @('WEB1')
        & $script:click $gui.Controls.LocalhostButton
        $gui.Controls.LocalPanel.Visibility | Should -Be 'Visible'
        $gui.Controls.ServerBox.Text = 'WEB2'
        & $script:click $gui.Controls.AddServerButton
        Should -Invoke Get-CPLocalReadiness -ModuleName CertPilot -Times 1 -Exactly
        $gui.Controls.ServerList.SelectedItem = 'localhost'
        & $script:click $gui.Controls.RemoveServerButton
        $gui.Controls.LocalPanel.Visibility | Should -Be 'Collapsed'
    }

    Context 'Remoting aanzetten' {
        It 'vraagt eerst, en doet niets bij nee' {
            $script:answer = 'No'
            Mock Enable-CPLocalRemoting -ModuleName CertPilot { }
            $gui = & $script:open @('localhost')
            & $script:click $gui.Controls.LocalRemotingButton
            $script:messageText | Should -BeLike 'Remoting aanzetten op deze pc?*Enable-PSRemoting*poort 5985*LocalAccountTokenFilterPolicy*Aan de slag zonder labo*'
            Should -Invoke Enable-CPLocalRemoting -ModuleName CertPilot -Times 0 -Exactly
            $gui.Controls.StatusText.Text | Should -Be 'Remoting niet aangezet.'
        }

        It 'zet remoting aan, en kijkt de pc daarna opnieuw na' {
            Mock Enable-CPLocalRemoting -ModuleName CertPilot {
                $script:readiness = [PSCustomObject]@{ IsAdmin = $false; Remoting = $true; IIS = $true }
                [PSCustomObject]@{ Success = $true; Message = 'Remoting staat aan op deze pc.' }
            }
            $gui = & $script:open @('localhost')
            & $script:click $gui.Controls.LocalRemotingButton
            Should -Invoke Enable-CPLocalRemoting -ModuleName CertPilot -Times 1 -Exactly
            $gui.Controls.StatusText.Text | Should -Be 'Remoting staat aan op deze pc. Klik op Verbinding testen.'
            $gui.Controls.LocalRemotingButton.Visibility | Should -Be 'Collapsed'
            $gui.Controls.LocalText.Text | Should -BeLike '*Remoting staat aan.*'
            Should -Invoke Get-CPLocalReadiness -ModuleName CertPilot -Times 2 -Exactly
        }

        It 'toont waarom het niet lukte' {
            Mock Enable-CPLocalRemoting -ModuleName CertPilot { [PSCustomObject]@{ Success = $false; Message = 'Geannuleerd: Windows kreeg geen toestemming. Er is niets veranderd.' } }
            $gui = & $script:open @('localhost')
            & $script:click $gui.Controls.LocalRemotingButton
            $gui.Controls.StatusText.Text | Should -Be 'Geannuleerd: Windows kreeg geen toestemming. Er is niets veranderd.'
            $gui.Controls.LocalRemotingButton.Visibility | Should -Be 'Visible'
        }

        It 'meldt een taak zonder resultaat' {
            Mock Invoke-CPGuiJob -ModuleName CertPilot { & $OnComplete @() @('kapot') }
            $gui = & $script:open @('localhost')
            & $script:click $gui.Controls.LocalRemotingButton
            $gui.Controls.StatusText.Text | Should -Be 'Remoting aanzetten gaf geen resultaat: kapot'
        }
    }

    Context 'Opnieuw openen als administrator' {
        It 'vraagt eerst, en doet niets bij nee' {
            $script:answer = 'No'
            Mock Start-Process -ModuleName CertPilot { }
            $gui = & $script:open @('localhost')
            & $script:click $gui.Controls.LocalAdminButton
            $script:messageText | Should -BeLike '*opnieuw openen als administrator?*niet opsloeg*'
            Should -Invoke Start-Process -ModuleName CertPilot -Times 0 -Exactly
        }

        It 'start PowerShell als administrator met hetzelfde bestand, en sluit dit venster' {
            Mock Start-Process -ModuleName CertPilot { }
            $gui = & $script:open @('localhost')
            & $script:click $gui.Controls.LocalAdminButton
            Should -Invoke Start-Process -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter {
                $encoded = $ArgumentList[[array]::IndexOf($ArgumentList, '-EncodedCommand') + 1]
                $command = [System.Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encoded))
                $Verb -eq 'RunAs' -and $FilePath -eq [Environment]::ProcessPath -and '-STA' -in $ArgumentList -and
                $command -like "*CertPilot.psd1'*Start-CPGui -ConfigurationPath 'C:\test.psd1'*"
            }
            Should -Invoke Stop-CPGuiJob -ModuleName CertPilot -Times 1 -Exactly
        }

        It 'blijft open als Windows geen toestemming kreeg' {
            Mock Start-Process -ModuleName CertPilot { throw [System.InvalidOperationException]::new('x', [System.ComponentModel.Win32Exception]::new(1223)) }
            $gui = & $script:open @('localhost')
            & $script:click $gui.Controls.LocalAdminButton
            $gui.Controls.StatusText.Text | Should -Be 'Geannuleerd: het venster blijft open zonder adminrechten.'
            Should -Invoke Stop-CPGuiJob -ModuleName CertPilot -Times 0 -Exactly
        }

        It 'toont een andere fout' {
            Mock Start-Process -ModuleName CertPilot { throw 'pwsh niet gevonden' }
            $gui = & $script:open @('localhost')
            & $script:click $gui.Controls.LocalAdminButton
            $gui.Controls.StatusText.Text | Should -Be 'Opnieuw openen als administrator lukte niet: pwsh niet gevonden'
        }

        It 'start niet opnieuw tijdens een vernieuwing' {
            Mock Start-Process -ModuleName CertPilot { }
            $gui = & $script:open @('localhost')
            InModuleScope CertPilot { $script:CPGui.Job = @{ Kind = 'Renewal' } }
            & $script:click $gui.Controls.LocalAdminButton
            Should -Invoke Start-Process -ModuleName CertPilot -Times 0 -Exactly
            InModuleScope CertPilot { $script:CPGui.Job = $null }
        }
    }
}
