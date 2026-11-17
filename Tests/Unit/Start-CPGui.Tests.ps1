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
