# De private functies achter Start-CPGui.
#
# Afspraak: het venster heeft geen eigen logica voor certificaten. Het roept de publieke
# functies aan, net zoals het menu. Wat het venster toont, komt uit kleine functies
# zonder WPF (ConvertTo-CPGuiRow, Get-CPGuiSummary, Test-CPGuiRowFilter, Get-CPGuiLogText),
# zodat Pester ze kan testen. Langere taken draaien in een eigen runspace
# (Invoke-CPGuiJob), zodat het venster niet bevriest.
#
# De toestand van het venster staat in $script:CPGui. De event handlers lopen pas als
# Initialize-CPGui al klaar is, en vinden daar de controls, de inventaris en de lopende taak.
#
# Het tabblad Netwerkscan doet wat keuze 5 van het menu doet, met het blok Discovery.
# Een scan wordt bewaard: Dashboard openen gebruikt hem, in plaats van opnieuw te scannen.
#
# Vernieuwen gebeurt zoals keuze 3 van het menu: eerst een bevestiging, dan aanvragen
# (Invoke-CPCertificateRenewal) en installeren (Install-CPCertificate), en daarna een
# nieuwe inventaris. Zolang een vernieuwing loopt, kan het venster niet sluiten.
#
# Het tabblad Instellingen schrijft de gewone sleutels van de configuratie (Servers, de
# drempels en de mappen) met Save-CPConfiguration, test de verbinding met elke server
# (Test-CPServerConnection), kiest het account, en beheert de geplande taak. Zonder
# configuratiebestand opent het venster op dit tabblad (eerste start).

# De statussen die keuze 3 van het menu vernieuwt.
$script:CPGuiRenewable = @('Waarschuwing', 'Kritiek', 'Vervallen')

# Elk element uit CertPilot.xaml dat de code gebruikt.
$script:CPGuiControlNames = @(
    'SubtitleText', 'StatusText', 'Progress', 'Tabs', 'InventoryTab', 'LogTab',
    'TileVervallen', 'TileKritiek', 'TileWaarschuwing', 'TileOK', 'TileTotaal',
    'SearchBox', 'ReloadButton', 'DashboardButton', 'WarningPanel', 'WarningText', 'InventoryGrid',
    'ResultPanel', 'ResultTitle', 'ResultText', 'ResultCloseButton',
    'ReportActions', 'OpenHtmlButton', 'OpenCsvButton', 'OpenFolderButton',
    'SelectAttentionButton', 'ClearSelectionButton', 'RenewButton',
    'ScanTab', 'ScanSourceText', 'ScanButton', 'ScanSummaryText', 'ScanGrid',
    'LogPathText', 'LogBox', 'LogReloadButton', 'ReportButton',
    'SettingsTab', 'WelcomePanel', 'SaveSettingsButton', 'SettingsErrorText', 'ConfigPathText',
    'ServerBox', 'AddServerButton', 'ServerList', 'LocalhostButton', 'RemoveServerButton', 'TestConnectionButton', 'ConnectionGrid',
    'LocalPanel', 'LocalText', 'LocalActions', 'LocalRemotingButton', 'LocalAdminButton',
    'AccountText', 'AccountUserBox', 'AccountPasswordBox', 'AccountWindowsButton', 'AccountUseButton',
    'CriticalDaysBox', 'WarningDaysBox', 'LogPathBox', 'ReportPathBox',
    'TaskStatusText', 'TaskTimeBox', 'TaskWarningCheck', 'TaskRemoveButton', 'TaskRegisterButton',
    'NotificationStatusText', 'NotificationUrlBox', 'NotificationWhenBox', 'NotificationTestButton', 'NotificationOffButton', 'NotificationSaveButton'
)

# Waar het venster het webhook-adres bewaart als er nog geen bestand is: buiten de repository.
$script:CPGuiWebhookFile = '%LOCALAPPDATA%\CertPilot\teams-webhook.txt'

# De geplande taak die het venster beheert: de standaard van Register-CPScheduledTask.
$script:CPGuiTaskName = 'CertPilot vernieuwing'

function ConvertTo-CPGuiRow {
    <#
    .SYNOPSIS
        Zet een item van Test-CPCertificateExpiry om naar een rij voor de tabel van het venster.
    .DESCRIPTION
        De rij bevat alleen tekst en getallen, in de vorm waarin de tabel ze toont.
        De naam is de eerste DNS-naam, anders de CN uit het onderwerp. StatusOrder
        sorteert de status van ernstig naar OK. Selected is het vinkje in de tabel.
        Item is het oorspronkelijke object, voor de functies die erna komen.
    .PARAMETER InputObject
        Een item met Status, van Test-CPCertificateExpiry.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowNull()]
        [object]$InputObject
    )

    process {
        if ($null -eq $InputObject) {
            return
        }
        $dnsNames = @($InputObject.DnsNames | Where-Object { $_ })
        $name = if ($dnsNames.Count -gt 0) { [string]$dnsNames[0] }
        elseif ([string]$InputObject.Subject -match 'CN=([^,]+)') { $Matches[1].Trim() }
        else { [string]$InputObject.Subject }

        $order = switch ([string]$InputObject.Status) {
            'Vervallen' { 0 }
            'Kritiek' { 1 }
            'Waarschuwing' { 2 }
            'OK' { 3 }
            default { 4 }
        }

        [PSCustomObject]@{
            PSTypeName    = 'CertPilot.GuiRow'
            Selected      = $false
            Status        = [string]$InputObject.Status
            StatusOrder   = $order
            Name          = $name
            ComputerName  = [string]$InputObject.ComputerName
            Sites         = (@($InputObject.Sites | Where-Object { $_ }) -join ', ')
            DaysRemaining = [int]$InputObject.DaysRemaining
            NotAfter      = if ($InputObject.NotAfter) { ([datetime]$InputObject.NotAfter).ToString('yyyy-MM-dd') } else { '' }
            Issuer        = Get-CPIssuerName -Issuer $InputObject.Issuer -Subject $InputObject.Subject
            Thumbprint    = [string]$InputObject.Thumbprint
            Item          = $InputObject
        }
    }
}

function Get-CPGuiSummary {
    <#
    .SYNOPSIS
        Telt de items per status, voor de tegels bovenaan het venster.
    .PARAMETER InputObject
        Items of rijen met een eigenschap Status.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$InputObject = @()
    )

    $counts = [ordered]@{ Vervallen = 0; Kritiek = 0; Waarschuwing = 0; OK = 0; Totaal = 0 }
    foreach ($item in @($InputObject | Where-Object { $null -ne $_ })) {
        $counts.Totaal++
        $status = [string]$item.Status
        if ($status -ne 'Totaal' -and $counts.Contains($status)) {
            $counts[$status]++
        }
    }
    [PSCustomObject]$counts
}

function Test-CPGuiRowFilter {
    <#
    .SYNOPSIS
        Geeft aan of een rij past bij de zoektekst.
    .DESCRIPTION
        Zoekt in naam, server, sites, uitgever, status en thumbprint, zonder verschil
        tussen hoofdletters en kleine letters. Bij meerdere woorden moet elk woord
        ergens voorkomen. Een lege zoektekst laat alles door.
    .PARAMETER Row
        Een rij van ConvertTo-CPGuiRow.
    .PARAMETER Text
        De zoektekst.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [object]$Row,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$Text
    )

    $words = @(([string]$Text).Split([char[]]@(' ', "`t"), [System.StringSplitOptions]::RemoveEmptyEntries))
    if ($words.Count -eq 0) {
        return $true
    }
    $haystack = @($Row.Name, $Row.ComputerName, $Row.Sites, $Row.Issuer, $Row.Status, $Row.Thumbprint) -join ' '
    foreach ($word in $words) {
        if ($haystack.IndexOf($word, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) {
            return $false
        }
    }
    $true
}

function Get-CPGuiLogText {
    <#
    .SYNOPSIS
        Geeft het pad en de laatste regels van het logbestand van vandaag, voor het tabblad Log.
    .PARAMETER Directory
        De map van de logbestanden. Standaard die van Write-CPLog.
    .PARAMETER Date
        De dag van het logbestand. Standaard vandaag.
    .PARAMETER Tail
        Het aantal regels. Standaard 300.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Directory = (Get-CPLogDirectory),

        [datetime]$Date = (Get-Date),

        [ValidateRange(1, 100000)]
        [int]$Tail = 300
    )

    $file = Join-Path -Path $Directory -ChildPath ('certpilot-{0}.log' -f $Date.ToString('yyyy-MM-dd'))
    $text = if (Test-Path -LiteralPath $file -PathType Leaf) {
        @(Get-Content -LiteralPath $file -Tail $Tail) -join [Environment]::NewLine
    }
    else {
        'Er is vandaag nog geen logbestand.'
    }
    [PSCustomObject]@{ Path = $file; Text = $text }
}

function Import-CPGuiWindow {
    <#
    .SYNOPSIS
        Laadt WPF en maakt het venster uit CertPilot.xaml, zonder het te tonen.
    .PARAMETER Path
        Het XAML-bestand. Standaard CertPilot.xaml naast dit bestand.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Path = (Join-Path -Path $PSScriptRoot -ChildPath 'CertPilot.xaml')
    )

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    $xaml = Get-Content -LiteralPath $Path -Raw
    [System.Windows.Markup.XamlReader]::Parse($xaml)
}

function Initialize-CPGui {
    <#
    .SYNOPSIS
        Zoekt de controls van het venster op, koppelt de knoppen en bewaart de toestand in $script:CPGui.
    .DESCRIPTION
        Na deze functie is het venster klaar om te tonen. Zodra het op het scherm
        staat, start de eerste inventaris vanzelf.
    .PARAMETER Window
        Het venster van Import-CPGuiWindow.
    .PARAMETER Configuration
        De configuratie van Import-CPConfiguration.
    .PARAMETER Credential
        Het account voor de servers.
    .PARAMETER ConfigurationPath
        Het configuratiebestand, als het niet het standaardbestand is. Wordt
        doorgegeven aan de taken.
    .PARAMETER ConfigurationFile
        Het bestand dat Opslaan schrijft. Standaard ConfigurationPath, anders Path
        van de configuratie, anders het standaardbestand.
    .PARAMETER FirstRun
        Er is nog geen configuratiebestand: het venster opent op Instellingen, en er
        start geen inventaris.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [object]$Window,

        [Parameter(Mandatory)]
        [object]$Configuration,

        [System.Management.Automation.PSCredential]
        $Credential = [System.Management.Automation.PSCredential]::Empty,

        [AllowEmptyString()]
        [string]$ConfigurationPath,

        [AllowEmptyString()]
        [string]$ConfigurationFile,

        [switch]$FirstRun
    )

    if (-not $ConfigurationFile) {
        $ConfigurationFile = if ($ConfigurationPath) { $ConfigurationPath }
        elseif ($Configuration.PSObject.Properties['Path'] -and $Configuration.Path) { $Configuration.Path }
        else { Get-CPGuiDefaultConfigurationPath }
    }

    $controls = @{}
    foreach ($name in $script:CPGuiControlNames) {
        $control = $Window.FindName($name)
        if ($null -eq $control) {
            throw ('Het venster mist het element {0}. Kijk CertPilot.xaml na.' -f $name)
        }
        $controls[$name] = $control
    }

    # De tabel toont een view op deze lijst. Sorteren en filteren gebeuren in de view,
    # zodat een nieuwe inventaris de gekozen sortering en zoektekst behoudt.
    $rows = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $controls.InventoryGrid.ItemsSource = $rows
    $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView($rows)
    $view.Filter = [System.Predicate[object]] {
        param($row)
        Test-CPGuiRowFilter -Row $row -Text $script:CPGui.Controls.SearchBox.Text
    }

    $script:CPGui = @{
        Window            = $Window
        Controls          = $controls
        Rows              = $rows
        View              = $view
        Items             = @()
        ScanRows          = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
        Scan              = $null
        Configuration     = $Configuration
        Credential        = $Credential
        ConfigurationPath = $ConfigurationPath
        ConfigurationFile = $ConfigurationFile
        FirstRun          = [bool]$FirstRun
        ServerItems       = [System.Collections.ObjectModel.ObservableCollection[string]]::new()
        ConnectionRows    = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
        Local             = $null
        TaskExists        = $false
        Report            = $null
        Job               = $null
        Busy              = $false
    }

    $controls.ScanGrid.ItemsSource = $script:CPGui.ScanRows
    $controls.ServerList.ItemsSource = $script:CPGui.ServerItems
    $controls.ConnectionGrid.ItemsSource = $script:CPGui.ConnectionRows
    Show-CPGuiConfiguration
    Show-CPGuiSettingForm
    # Staat localhost in de lijst, dan toont het paneel Deze pc wat er nog ontbreekt.
    $script:CPGui.ServerItems.Add_CollectionChanged({ Show-CPGuiLocal })
    $controls.ScanButton.Add_Click({ Invoke-CPGuiScan })
    $controls.ReportButton.Add_Click({ Invoke-CPGuiReport })
    $controls.AddServerButton.Add_Click({ Add-CPGuiServer -Name $script:CPGui.Controls.ServerBox.Text })
    $controls.ServerBox.Add_KeyDown({
            # $args[1] is de KeyEventArgs: Enter voegt de server toe.
            if ($args[1].Key -eq 'Return') {
                Add-CPGuiServer -Name $script:CPGui.Controls.ServerBox.Text
            }
        })
    $controls.LocalhostButton.Add_Click({ Add-CPGuiServer -Name 'localhost' })
    $controls.RemoveServerButton.Add_Click({
            foreach ($server in @($script:CPGui.Controls.ServerList.SelectedItems)) {
                $null = $script:CPGui.ServerItems.Remove($server)
            }
            Show-CPGuiStatus -Busy $false
        })
    $controls.TestConnectionButton.Add_Click({ Invoke-CPGuiConnectionTest })
    $controls.LocalRemotingButton.Add_Click({ Invoke-CPGuiLocalRemoting })
    $controls.LocalAdminButton.Add_Click({ Invoke-CPGuiAdminRestart })
    $controls.SaveSettingsButton.Add_Click({ Invoke-CPGuiSave })
    $controls.AccountUseButton.Add_Click({ Use-CPGuiAccount })
    $controls.AccountWindowsButton.Add_Click({ Use-CPGuiAccount -Windows })
    $controls.TaskRegisterButton.Add_Click({ Invoke-CPGuiTaskRegistration })
    $controls.TaskRemoveButton.Add_Click({ Invoke-CPGuiTaskRegistration -Remove })
    $controls.NotificationSaveButton.Add_Click({ Invoke-CPGuiNotificationSave })
    $controls.NotificationOffButton.Add_Click({ Invoke-CPGuiNotificationSave -Off })
    $controls.NotificationTestButton.Add_Click({ Invoke-CPGuiNotificationTest })
    $controls.ReloadButton.Add_Click({ Invoke-CPGuiInventory })
    $controls.DashboardButton.Add_Click({ Invoke-CPGuiDashboard })
    $controls.SearchBox.Add_TextChanged({ $script:CPGui.View.Refresh() })
    $controls.LogReloadButton.Add_Click({ Show-CPGuiLog })
    $controls.SelectAttentionButton.Add_Click({ Select-CPGuiRow -Status $script:CPGuiRenewable })
    $controls.ClearSelectionButton.Add_Click({ Select-CPGuiRow -None })
    $controls.RenewButton.Add_Click({ Invoke-CPGuiRenewal })
    $controls.ResultCloseButton.Add_Click({ $script:CPGui.Controls.ResultPanel.Visibility = 'Collapsed' })
    $controls.OpenHtmlButton.Add_Click({ Open-CPGuiReport -Kind Html })
    $controls.OpenCsvButton.Add_Click({ Open-CPGuiReport -Kind Csv })
    $controls.OpenFolderButton.Add_Click({ Open-CPGuiReport -Kind Folder })
    # Een vinkje in de tabel: Checked en Unchecked komen van de CheckBox in de rij.
    $onCheck = {
        # $args[1] is de RoutedEventArgs; de bron is de CheckBox, met de rij als DataContext.
        $checkBox = $args[1].OriginalSource
        if ($checkBox -is [System.Windows.Controls.CheckBox] -and $checkBox.DataContext.PSObject.Properties['Selected']) {
            Select-CPGuiRow -Row $checkBox.DataContext -Selected ([bool]$checkBox.IsChecked)
        }
    }
    $controls.InventoryGrid.AddHandler([System.Windows.Controls.Primitives.ToggleButton]::CheckedEvent, [System.Windows.RoutedEventHandler]$onCheck)
    $controls.InventoryGrid.AddHandler([System.Windows.Controls.Primitives.ToggleButton]::UncheckedEvent, [System.Windows.RoutedEventHandler]$onCheck)
    # SelectionChanged komt ook van de tabel binnen het tabblad; alleen de tabbladen zelf tellen.
    $controls.Tabs.Add_SelectionChanged({
            # $args[0] is de TabControl, $args[1] de SelectionChangedEventArgs.
            if ($args[1].OriginalSource -eq $script:CPGui.Controls.Tabs) {
                $selected = $script:CPGui.Controls.Tabs.SelectedItem
                if ($selected -eq $script:CPGui.Controls.LogTab) {
                    Show-CPGuiLog
                }
                elseif ($selected -eq $script:CPGui.Controls.SettingsTab) {
                    Show-CPGuiTaskStatus
                }
            }
        })
    $Window.Add_KeyDown({
            # $args[1] is de KeyEventArgs.
            if ($args[1].Key -eq 'F5') {
                Invoke-CPGuiInventory
            }
        })
    $Window.Add_ContentRendered({
            # Bij een eerste start is er nog niets te inventariseren.
            if ($script:CPGui.FirstRun) {
                $script:CPGui.Controls.Tabs.SelectedItem = $script:CPGui.Controls.SettingsTab
                Show-CPGuiStatus -Busy $false -Message 'Welkom. Voeg een server toe bij Instellingen, en klik op Opslaan.'
            }
            else {
                Invoke-CPGuiInventory
            }
        })
    $Window.Add_Closing({
            # $args[1] is de CancelEventArgs.
            if (-not (Test-CPGuiCanClose)) {
                $args[1].Cancel = $true
            }
        })
    $Window.Add_Closed({ Stop-CPGuiJob })

    Show-CPGuiStatus -Busy $false -Message 'Klaar.'
}

function Show-CPGuiStatus {
    <#
    .SYNOPSIS
        Toont een bericht in de statusbalk, en zet de knoppen en de voortgangsbalk volgens Busy.
    .PARAMETER Busy
        Of er een taak loopt. Dan zijn de knoppen uitgeschakeld.
    .PARAMETER Message
        Het bericht in de statusbalk. Zonder deze parameter blijft het bericht staan.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [bool]$Busy,

        [AllowEmptyString()]
        [string]$Message
    )

    $controls = $script:CPGui.Controls
    $script:CPGui.Busy = $Busy
    $hasItems = @($script:CPGui.Items).Count -gt 0
    $selected = @($script:CPGui.Rows | Where-Object { $_.Selected }).Count
    $hasServers = @($script:CPGui.Configuration.Servers | Where-Object { $_ }).Count -gt 0
    $controls.Progress.Visibility = if ($Busy) { 'Visible' } else { 'Collapsed' }
    $controls.ReloadButton.IsEnabled = (-not $Busy) -and $hasServers
    # Het dashboard, het rapport en de selectie hebben een inventaris nodig.
    $controls.DashboardButton.IsEnabled = (-not $Busy) -and $hasItems
    $controls.ReportButton.IsEnabled = (-not $Busy) -and $hasItems
    $controls.TestConnectionButton.IsEnabled = (-not $Busy) -and @($script:CPGui.ServerItems).Count -gt 0
    $controls.LocalRemotingButton.IsEnabled = -not $Busy
    $controls.LocalAdminButton.IsEnabled = -not $Busy
    $controls.SaveSettingsButton.IsEnabled = -not $Busy
    $controls.TaskRegisterButton.IsEnabled = -not $Busy
    $controls.TaskRemoveButton.IsEnabled = (-not $Busy) -and $script:CPGui.TaskExists
    $hasNotification = [bool]($script:CPGui.Configuration.PSObject.Properties['Notification'] -and $script:CPGui.Configuration.Notification)
    $controls.NotificationSaveButton.IsEnabled = -not $Busy
    $controls.NotificationTestButton.IsEnabled = -not $Busy
    $controls.NotificationOffButton.IsEnabled = (-not $Busy) -and $hasNotification
    $controls.SelectAttentionButton.IsEnabled = (-not $Busy) -and $hasItems
    $controls.ClearSelectionButton.IsEnabled = (-not $Busy) -and $selected -gt 0
    $controls.RenewButton.IsEnabled = (-not $Busy) -and $selected -gt 0
    $controls.ScanButton.IsEnabled = (-not $Busy) -and [bool]$script:CPGui.Configuration.Discovery
    $controls.RenewButton.Content = if ($selected -gt 0) { 'Geselecteerde vernieuwen ({0})' -f $selected } else { 'Geselecteerde vernieuwen' }
    if ($PSBoundParameters.ContainsKey('Message')) {
        $controls.StatusText.Text = $Message
    }
}

function Show-CPGuiInventory {
    <#
    .SYNOPSIS
        Vult de tabel en de tegels met een nieuwe inventaris, en toont de waarschuwingen.
    .PARAMETER InputObject
        De items van Test-CPCertificateExpiry.
    .PARAMETER Message
        Waarschuwingen en fouten van de taak, bijvoorbeeld een server die niet antwoordde.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$InputObject = @(),

        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]]$Message = @()
    )

    $items = @($InputObject | Where-Object { $null -ne $_ })
    $script:CPGui.Items = $items
    $script:CPGui.Rows.Clear()
    foreach ($row in @($items | ConvertTo-CPGuiRow | Sort-Object -Property DaysRemaining, ComputerName, Name)) {
        $script:CPGui.Rows.Add($row)
    }

    $controls = $script:CPGui.Controls
    $summary = Get-CPGuiSummary -InputObject $items
    foreach ($status in 'Vervallen', 'Kritiek', 'Waarschuwing', 'OK', 'Totaal') {
        $controls["Tile$status"].Text = [string]$summary.$status
    }

    $warnings = @($Message | Where-Object { $_ } | Select-Object -Unique)
    if (@($warnings | Where-Object { $_ -like 'Server * mislukt:*' }).Count -gt 0) {
        $warnings += 'Tip: bij Instellingen test "Verbinding testen" elke server, en zegt wat er ontbreekt.'
    }
    $controls.WarningText.Text = $warnings -join [Environment]::NewLine
    $controls.WarningPanel.Visibility = if ($warnings.Count -gt 0) { 'Visible' } else { 'Collapsed' }

    $status = if ($items.Count -eq 0) {
        # Geen certificaten is iets anders dan alles OK: meestal was een server onbereikbaar.
        'Er werden geen certificaten gevonden. Kijk de waarschuwingen na.'
    }
    else {
        '{0} certificaten, bijgewerkt om {1}.' -f $items.Count, (Get-Date -Format 'HH:mm')
    }
    Show-CPGuiStatus -Busy $false -Message $status
}

function Show-CPGuiLog {
    <#
    .SYNOPSIS
        Laadt het logbestand van vandaag in het tabblad Log, en scrolt naar het einde.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    $log = Get-CPGuiLogText
    $controls = $script:CPGui.Controls
    $controls.LogPathText.Text = $log.Path
    $controls.LogBox.Text = $log.Text
    $controls.LogBox.ScrollToEnd()
}

function Invoke-CPGuiJob {
    <#
    .SYNOPSIS
        Voert een scriptblok uit in een eigen runspace met CertPilot, zodat het venster blijft reageren.
    .DESCRIPTION
        Een timer van het venster kijkt elke 200 ms of de taak klaar is. Dan roept
        Complete-CPGuiJob OnComplete aan, op de thread van het venster, met het
        resultaat en de waarschuwingen en fouten als tekst. Er loopt telkens maar een
        taak: de knoppen staan uit zolang Busy waar is.
    .PARAMETER ScriptBlock
        Wat er in de runspace moet gebeuren. Het scriptblok ziet geen variabelen van
        het venster: geef alles mee via Parameters.
    .PARAMETER Parameters
        De parameters voor het scriptblok.
    .PARAMETER OnComplete
        Wordt aangeroepen met twee argumenten: het resultaat en de berichten.
    .PARAMETER Kind
        Het soort taak. Een taak van het soort Renewal houdt het venster open.
    .PARAMETER Progress
        Een gesynchroniseerde hashtable. Wat de taak in Progress.Text zet, verschijnt
        in de statusbalk zolang ze loopt.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [scriptblock]$ScriptBlock,

        [hashtable]$Parameters = @{},

        [Parameter(Mandatory)]
        [scriptblock]$OnComplete,

        [ValidateSet('Read', 'Renewal')]
        [string]$Kind = 'Read',

        [hashtable]$Progress
    )

    $sessionState = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault2()
    $sessionState.ImportPSModule((Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'CertPilot.psd1'))
    $powershell = [powershell]::Create($sessionState)
    $null = $powershell.AddScript($ScriptBlock.ToString()).AddParameters($Parameters)

    $timer = [System.Windows.Threading.DispatcherTimer]::new()
    $timer.Interval = [timespan]::FromMilliseconds(200)
    $timer.Add_Tick({ Complete-CPGuiJob })

    $script:CPGui.Job = @{
        PowerShell = $powershell
        Handle     = $powershell.BeginInvoke()
        OnComplete = $OnComplete
        Timer      = $timer
        Kind       = $Kind
        Progress   = $Progress
    }
    $timer.Start()
}

function Complete-CPGuiJob {
    <#
    .SYNOPSIS
        Rondt de lopende taak af als ze klaar is, en geeft het resultaat aan OnComplete.
    .DESCRIPTION
        Doet niets zolang de taak loopt. Een fout die de taak stopte, komt als bericht
        bij de waarschuwingen en fouten, zodat het venster ze op dezelfde plaats toont.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    $job = $script:CPGui.Job
    if (-not $job) {
        return
    }
    if (-not $job.Handle.IsCompleted) {
        if ($job.Progress -and $job.Progress.Text -and $script:CPGui.Controls) {
            $script:CPGui.Controls.StatusText.Text = $job.Progress.Text
        }
        return
    }
    $job.Timer.Stop()
    $script:CPGui.Job = $null

    $result = @()
    $messages = [System.Collections.Generic.List[string]]::new()
    try {
        $result = @($job.PowerShell.EndInvoke($job.Handle))
    }
    catch {
        $exception = if ($_.Exception.InnerException) { $_.Exception.InnerException } else { $_.Exception }
        $messages.Add($exception.Message)
    }
    foreach ($record in $job.PowerShell.Streams.Warning) {
        $messages.Add($record.Message)
    }
    foreach ($record in $job.PowerShell.Streams.Error) {
        $messages.Add($record.Exception.Message)
    }
    $job.PowerShell.Dispose()

    & $job.OnComplete $result $messages.ToArray()
}

function Stop-CPGuiJob {
    <#
    .SYNOPSIS
        Stopt een taak die nog loopt, als het venster sluit.
    .DESCRIPTION
        Alleen taken die lezen (inventaris, dashboard) kunnen zo gestopt worden:
        Test-CPGuiCanClose houdt het venster open zolang er een vernieuwing loopt.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Stopt alleen een runspace van het eigen venster.')]
    [CmdletBinding()]
    [OutputType([void])]
    param()

    $job = $script:CPGui.Job
    if (-not $job) {
        return
    }
    $job.Timer.Stop()
    $script:CPGui.Job = $null
    $null = $job.PowerShell.BeginStop($null, $null)
}

function Invoke-CPGuiInventory {
    <#
    .SYNOPSIS
        Haalt op de achtergrond de inventaris en de status op, en toont ze daarna.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    if ($script:CPGui.Busy) {
        return
    }
    if (@($script:CPGui.Configuration.Servers | Where-Object { $_ }).Count -eq 0) {
        Show-CPGuiStatus -Busy $false -Message 'Er zijn nog geen servers. Voeg ze toe bij Instellingen, en klik op Opslaan.'
        return
    }
    Show-CPGuiStatus -Busy $true -Message ('Inventaris van {0} ...' -f (@($script:CPGui.Configuration.Servers) -join ', '))
    Invoke-CPGuiJob -ScriptBlock {
        param([System.Management.Automation.PSCredential]$Credential, [string]$ConfigurationPath)
        $configurationParameters = @{}
        if ($ConfigurationPath) {
            $configurationParameters.ConfigurationPath = $ConfigurationPath
        }
        Get-CPCertificateInventory -Credential $Credential @configurationParameters |
            Test-CPCertificateExpiry @configurationParameters
    } -Parameters @{
        Credential        = $script:CPGui.Credential
        ConfigurationPath = $script:CPGui.ConfigurationPath
    } -OnComplete {
        param($result, $messages)
        Show-CPGuiInventory -InputObject $result -Message $messages
    }
}

function Invoke-CPGuiDashboard {
    <#
    .SYNOPSIS
        Werkt het dashboard bij met de getoonde inventaris, en opent het.
    .DESCRIPTION
        Met een blok Discovery in de configuratie komt ook een netwerkscan in het
        dashboard, zoals bij keuze 6 van het menu: de scan van het tabblad Netwerkscan
        als die er is, anders een nieuwe. Dat gebeurt op de achtergrond.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    if ($script:CPGui.Busy -or @($script:CPGui.Items).Count -eq 0) {
        return
    }
    $scanned = @($script:CPGui.Scan | Where-Object { $null -ne $_ })
    $scan = [bool]$script:CPGui.Configuration.Discovery -and $scanned.Count -eq 0
    $message = if ($scan) { 'Netwerk scannen en dashboard bijwerken ...' } else { 'Dashboard bijwerken ...' }
    Show-CPGuiStatus -Busy $true -Message $message
    Invoke-CPGuiJob -ScriptBlock {
        param([object[]]$Items, [System.Management.Automation.PSCredential]$Credential, [string]$ConfigurationPath, [bool]$Scan, [object[]]$Scanned)
        $configurationParameters = @{}
        if ($ConfigurationPath) {
            $configurationParameters.ConfigurationPath = $ConfigurationPath
        }
        $dashboardParameters = @{}
        if ($Scanned) {
            $dashboardParameters.Scan = $Scanned
        }
        elseif ($Scan) {
            $dashboardParameters.Scan = @(Find-CPTlsEndpoint -Credential $Credential @configurationParameters)
        }
        $Items | Export-CPDashboard @configurationParameters @dashboardParameters | Select-Object -Last 1
    } -Parameters @{
        Items             = $script:CPGui.Items
        Credential        = $script:CPGui.Credential
        ConfigurationPath = $script:CPGui.ConfigurationPath
        Scan              = $scan
        Scanned           = $scanned
    } -OnComplete {
        param($result, $messages)
        $file = @($result | Where-Object { $_ }) | Select-Object -Last 1
        if ($file) {
            Show-CPGuiStatus -Busy $false -Message ('Dashboard geschreven: {0}' -f $file.FullName)
            Invoke-Item -LiteralPath $file.FullName
        }
        else {
            Show-CPGuiStatus -Busy $false -Message ('Het dashboard werd niet geschreven: {0}' -f (@($messages) -join ' '))
        }
    }
}

function Select-CPGuiRow {
    <#
    .SYNOPSIS
        Zet vinkjes in de tabel, en past de knoppen aan het aantal geselecteerde rijen aan.
    .PARAMETER Row
        Een rij waarvan het vinkje verandert, met Selected.
    .PARAMETER Selected
        Het nieuwe vinkje van Row.
    .PARAMETER Status
        Vinkt alle rijen met een van deze statussen aan. De andere vinkjes blijven staan.
    .PARAMETER None
        Haalt alle vinkjes weg.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Row')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Row')]
        [object]$Row,

        [Parameter(Mandatory, ParameterSetName = 'Row')]
        [bool]$Selected,

        [Parameter(Mandatory, ParameterSetName = 'Status')]
        [string[]]$Status,

        [Parameter(Mandatory, ParameterSetName = 'None')]
        [switch]$None
    )

    switch ($PSCmdlet.ParameterSetName) {
        'Row' {
            $Row.Selected = $Selected
        }
        'Status' {
            foreach ($candidate in $script:CPGui.Rows) {
                if ($candidate.Status -in $Status) {
                    $candidate.Selected = $true
                }
            }
        }
        'None' {
            foreach ($candidate in $script:CPGui.Rows) {
                $candidate.Selected = -not $None
            }
        }
    }
    # Een vinkje in de rij zelf staat al goed; voor de andere moet de tabel opnieuw tekenen.
    if ($PSCmdlet.ParameterSetName -ne 'Row') {
        $script:CPGui.View.Refresh()
    }
    Show-CPGuiStatus -Busy $script:CPGui.Busy
}

function Get-CPGuiRenewalSummary {
    <#
    .SYNOPSIS
        Vat de resultaten van een vernieuwing samen voor het resultaatpaneel.
    .DESCRIPTION
        Text telt per resultaat, zoals het menu: '2 Geinstalleerd, 1 Mislukt'. Lines
        heeft een regel voor elk certificaat dat niet geinstalleerd werd, met de reden.
        Success is waar als alles geinstalleerd werd.
    .PARAMETER InputObject
        Resultaten van Invoke-CPCertificateRenewal en Install-CPCertificate.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$InputObject = @()
    )

    $results = @($InputObject | Where-Object { $null -ne $_ })
    $parts = @(foreach ($outcome in 'Geinstalleerd', 'Gesimuleerd', 'Mislukt', 'Overgeslagen') {
            $count = @($results | Where-Object { $_.Result -eq $outcome }).Count
            if ($count -gt 0) {
                '{0} {1}' -f $count, $outcome
            }
        })
    $lines = @(foreach ($result in @($results | Where-Object { $_.Result -ne 'Geinstalleerd' })) {
            $name = if ([string]$result.Subject -match 'CN=([^,]+)') { $Matches[1].Trim() } else { [string]$result.Subject }
            $line = '{0} op {1}: {2}' -f $name, $result.ComputerName, $result.Result
            if ($result.Message) {
                $line = '{0}. {1}' -f $line, $result.Message
            }
            $line
        })

    [PSCustomObject]@{
        Text    = if ($parts.Count -gt 0) { $parts -join ', ' } else { 'niets vernieuwd' }
        Lines   = $lines
        Success = $results.Count -gt 0 -and $lines.Count -eq 0
    }
}

function Show-CPGuiMessageBox {
    <#
    .SYNOPSIS
        Toont een melding boven het venster, en geeft de gekozen knop terug als tekst.
    .DESCRIPTION
        Een aparte functie, zodat de tests de vraag kunnen beantwoorden zonder venster.
    .PARAMETER Text
        De tekst van de melding.
    .PARAMETER Buttons
        OK of YesNo.
    .PARAMETER Icon
        Information, Question of Warning.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Text,

        [ValidateSet('OK', 'YesNo')]
        [string]$Buttons = 'OK',

        [ValidateSet('Information', 'Question', 'Warning')]
        [string]$Icon = 'Information'
    )

    [string][System.Windows.MessageBox]::Show($script:CPGui.Window, $Text, 'CertPilot', $Buttons, $Icon)
}

function Test-CPGuiCanClose {
    <#
    .SYNOPSIS
        Geeft aan of het venster mag sluiten: niet zolang er een vernieuwing loopt.
    .DESCRIPTION
        Een vernieuwing die halverwege stopt, kan een nieuw certificaat achterlaten dat
        wel aangevraagd maar niet geinstalleerd is. Daarom blijft het venster open, met
        een melding. Een inventaris of een dashboard mag wel gestopt worden.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $job = $script:CPGui.Job
    if ($job -and $job.Kind -eq 'Renewal') {
        $null = Show-CPGuiMessageBox -Icon Warning -Text 'Er loopt nog een vernieuwing. Wacht tot ze klaar is: anders kan een nieuw certificaat aangevraagd maar niet geinstalleerd blijven.'
        return $false
    }
    $true
}

function Show-CPGuiResult {
    <#
    .SYNOPSIS
        Toont het resultaat van een vernieuwing in het paneel boven de tabel.
    .PARAMETER Summary
        Het resultaat van Get-CPGuiRenewalSummary.
    .PARAMETER Message
        Waarschuwingen en fouten van de taak.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [object]$Summary,

        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]]$Message = @()
    )

    $controls = $script:CPGui.Controls
    $brush = [System.Windows.Media.BrushConverter]::new()
    $lines = @($Summary.Lines) + @($Message | Where-Object { $_ } | Select-Object -Unique)
    $success = $Summary.Success -and @($Message | Where-Object { $_ }).Count -eq 0
    $controls.ResultTitle.Text = 'Vernieuwing klaar: {0}' -f $Summary.Text
    $controls.ResultText.Text = $lines -join [Environment]::NewLine
    $controls.ResultText.Visibility = if ($lines.Count -gt 0) { 'Visible' } else { 'Collapsed' }
    # De knoppen voor een rapport horen niet bij een vernieuwing.
    $controls.ReportActions.Visibility = 'Collapsed'
    if ($success) {
        $controls.ResultPanel.Background = $brush.ConvertFromString('#EBFBEE')
        $controls.ResultPanel.BorderBrush = $brush.ConvertFromString('#8CE99A')
        $controls.ResultTitle.Foreground = $brush.ConvertFromString('#1B5E20')
    }
    else {
        $controls.ResultPanel.Background = $brush.ConvertFromString('#FFF5F5')
        $controls.ResultPanel.BorderBrush = $brush.ConvertFromString('#FFA8A8')
        $controls.ResultTitle.Foreground = $brush.ConvertFromString('#842029')
    }
    $controls.ResultPanel.Visibility = 'Visible'
}

function Invoke-CPGuiRenewal {
    <#
    .SYNOPSIS
        Vernieuwt de aangevinkte certificaten, na een bevestiging, en laadt daarna de inventaris opnieuw.
    .DESCRIPTION
        Doet hetzelfde als keuze 3 van het menu, maar voor de rijen die aangevinkt
        zijn, ook als ze OK zijn. Op de achtergrond, per certificaat: eerst alle
        aanvragen, dan de installatie van wat aangevraagd is, met het oude certificaat
        verwijderd na een geslaagde controle. De statusbalk toont welk certificaat bezig is.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    $rows = @($script:CPGui.Rows | Where-Object { $_.Selected })
    if ($script:CPGui.Busy -or $rows.Count -eq 0) {
        return
    }

    $shown = 15
    $list = @($rows | Select-Object -First $shown | ForEach-Object {
            '- {0} op {1} ({2}, {3} dagen)' -f $_.Name, $_.ComputerName, $_.Status, $_.DaysRemaining
        })
    if ($rows.Count -gt $shown) {
        $list += '- en nog {0} andere' -f ($rows.Count - $shown)
    }
    $question = 'Deze {0} certificaat/certificaten worden aangevraagd en geinstalleerd:{1}{1}{2}{1}{1}Het oude certificaat wordt verwijderd na een geslaagde controle. Doorgaan?' -f
    $rows.Count, [Environment]::NewLine, ($list -join [Environment]::NewLine)
    if ((Show-CPGuiMessageBox -Text $question -Buttons YesNo -Icon Question) -ne 'Yes') {
        Show-CPGuiStatus -Busy $false -Message 'Niets veranderd.'
        return
    }

    Write-CPLog -Message ('Venster: vernieuwing gestart voor {0} certificaat/certificaten' -f $rows.Count)
    $script:CPGui.Controls.ResultPanel.Visibility = 'Collapsed'
    Show-CPGuiStatus -Busy $true -Message ('Vernieuwen van {0} certificaat/certificaten ...' -f $rows.Count)
    $progress = [hashtable]::Synchronized(@{ Text = '' })
    Invoke-CPGuiJob -Kind Renewal -Progress $progress -ScriptBlock {
        param([object[]]$Items, [System.Management.Automation.PSCredential]$Credential, [string]$ConfigurationPath, [hashtable]$Progress)
        $configurationParameters = @{}
        if ($ConfigurationPath) {
            $configurationParameters.ConfigurationPath = $ConfigurationPath
        }
        $nameOf = { param($item) if (@($item.DnsNames).Count -gt 0) { @($item.DnsNames)[0] } else { $item.Subject } }

        # Eerst aanvragen en bewaren, dan installeren wat aangevraagd is, zoals het menu.
        $requested = @()
        $number = 0
        foreach ($item in $Items) {
            $number++
            $Progress.Text = 'Aanvragen {0} van {1}: {2}' -f $number, $Items.Count, (& $nameOf $item)
            $requested += @($item | Invoke-CPCertificateRenewal -Credential $Credential @configurationParameters)
        }
        $todo = @($requested | Where-Object { $_.Result -eq 'Aangevraagd' })
        $installed = @()
        $number = 0
        foreach ($request in $todo) {
            $number++
            $Progress.Text = 'Installeren {0} van {1}: {2} op {3}' -f $number, $todo.Count, ($request.Subject -replace '^CN=([^,]+).*$', '$1'), $request.ComputerName
            $installed += @($request | Install-CPCertificate -Credential $Credential -RemoveOldCertificate)
        }
        @($requested | Where-Object { $_.Result -ne 'Aangevraagd' }) + $installed
    } -Parameters @{
        Items             = @($rows | ForEach-Object { $_.Item })
        Credential        = $script:CPGui.Credential
        ConfigurationPath = $script:CPGui.ConfigurationPath
        Progress          = $progress
    } -OnComplete {
        param($result, $messages)
        $summary = Get-CPGuiRenewalSummary -InputObject $result
        Write-CPLog -Message ('Venster: vernieuwing klaar: {0}' -f $summary.Text)
        Show-CPGuiResult -Summary $summary -Message $messages
        # De inventaris klopt niet meer: meteen een nieuwe ophalen.
        Show-CPGuiStatus -Busy $false
        Invoke-CPGuiInventory
    }
}

function Get-CPGuiDiscoveryText {
    <#
    .SYNOPSIS
        Beschrijft in een zin wat de netwerkscan doorzoekt, voor het tabblad Netwerkscan.
    .PARAMETER Discovery
        Het blok Discovery uit Import-CPConfiguration, of niets.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object]$Discovery
    )

    if (-not $Discovery) {
        return 'Er is geen blok Discovery in de configuratie. Zet er een in om het netwerk te scannen (zie CertPilot.example.psd1).'
    }
    $sources = @()
    if ($Discovery.ZoneName) {
        $sources += 'DNS-zone {0} via {1}' -f $Discovery.ZoneName, $Discovery.DnsServer
    }
    if (@($Discovery.Subnet).Count -gt 0) {
        $sources += 'subnet {0}' -f (@($Discovery.Subnet) -join ', ')
    }
    $ports = @($Discovery.Port)
    if ($ports.Count -eq 0) {
        $ports = @(443)
    }
    $portText = if ($ports.Count -eq 1) { 'poort {0}' -f $ports[0] } else { 'poorten {0}' -f ($ports -join ', ') }
    'Bron: {0}, {1}.' -f ($sources -join ' en '), $portText
}

function ConvertTo-CPGuiScanRow {
    <#
    .SYNOPSIS
        Zet een eindpunt van Find-CPTlsEndpoint om naar een rij voor de tabel van de netwerkscan.
    .DESCRIPTION
        Remark vat samen wat aandacht vraagt: een server die niet in Servers staat,
        een self-signed certificaat, of een probleem met de verbinding.
    .PARAMETER InputObject
        Een eindpunt van Find-CPTlsEndpoint.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowNull()]
        [object]$InputObject
    )

    process {
        if ($null -eq $InputObject) {
            return
        }
        $dnsNames = @($InputObject.DnsNames | Where-Object { $_ })
        $name = if ($dnsNames.Count -gt 0) { $dnsNames -join ', ' }
        elseif ([string]$InputObject.Subject -match 'CN=([^,]+)') { $Matches[1].Trim() }
        else { [string]$InputObject.Subject }

        $remarks = @()
        if ($InputObject.InConfiguration -eq $false) {
            $remarks += 'niet in Servers'
        }
        if ($InputObject.SelfSigned -eq $true) {
            $remarks += 'self-signed'
        }
        if ($InputObject.Problem) {
            $remarks += [string]$InputObject.Problem
        }

        $order = switch ([string]$InputObject.Status) {
            'Vervallen' { 0 }
            'Kritiek' { 1 }
            'Waarschuwing' { 2 }
            'OK' { 3 }
            default { 4 }
        }

        [PSCustomObject]@{
            PSTypeName    = 'CertPilot.GuiScanRow'
            Status        = [string]$InputObject.Status
            StatusOrder   = $order
            ComputerName  = [string]$InputObject.ComputerName
            Address       = [string]$InputObject.Address
            Port          = $InputObject.Port
            Name          = $name
            DaysRemaining = $InputObject.DaysRemaining
            Issuer        = if ($InputObject.Issuer) { Get-CPIssuerName -Issuer $InputObject.Issuer -Subject $InputObject.Subject } else { '' }
            Thumbprint    = [string]$InputObject.Thumbprint
            Remark        = $remarks -join '; '
            Item          = $InputObject
        }
    }
}

function Show-CPGuiScan {
    <#
    .SYNOPSIS
        Vult de tabel van de netwerkscan, met een samenvatting erboven, en bewaart de scan voor het dashboard.
    .PARAMETER InputObject
        De eindpunten van Find-CPTlsEndpoint.
    .PARAMETER Message
        Waarschuwingen en fouten van de taak.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$InputObject = @(),

        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]]$Message = @()
    )

    $endpoints = @($InputObject | Where-Object { $null -ne $_ })
    $script:CPGui.Scan = $endpoints
    $script:CPGui.ScanRows.Clear()
    foreach ($row in @($endpoints | ConvertTo-CPGuiScanRow | Sort-Object -Property StatusOrder, DaysRemaining, ComputerName)) {
        $script:CPGui.ScanRows.Add($row)
    }

    $summary = if ($endpoints.Count -eq 0) {
        'Geen certificaten gevonden.'
    }
    else {
        '{0} certificaat/certificaten gevonden: {1} op een server die niet in Servers staat, {2} self-signed. Gescand om {3}.' -f
        $endpoints.Count,
        @($endpoints | Where-Object { $_.InConfiguration -eq $false }).Count,
        @($endpoints | Where-Object { $_.SelfSigned -eq $true }).Count,
        (Get-Date -Format 'HH:mm')
    }
    $warnings = @($Message | Where-Object { $_ } | Select-Object -Unique)
    if ($warnings.Count -gt 0) {
        $summary = '{0}{1}{2}' -f $summary, [Environment]::NewLine, ($warnings -join [Environment]::NewLine)
    }
    $script:CPGui.Controls.ScanSummaryText.Text = $summary
    Show-CPGuiStatus -Busy $false -Message ('Netwerkscan klaar: {0} certificaat/certificaten.' -f $endpoints.Count)
}

function Invoke-CPGuiScan {
    <#
    .SYNOPSIS
        Scant op de achtergrond het netwerk met het blok Discovery, en toont het resultaat.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    if ($script:CPGui.Busy -or -not $script:CPGui.Configuration.Discovery) {
        return
    }
    Show-CPGuiStatus -Busy $true -Message 'Netwerk scannen ...'
    Invoke-CPGuiJob -ScriptBlock {
        param([System.Management.Automation.PSCredential]$Credential, [string]$ConfigurationPath)
        $configurationParameters = @{}
        if ($ConfigurationPath) {
            $configurationParameters.ConfigurationPath = $ConfigurationPath
        }
        Find-CPTlsEndpoint -Credential $Credential @configurationParameters
    } -Parameters @{
        Credential        = $script:CPGui.Credential
        ConfigurationPath = $script:CPGui.ConfigurationPath
    } -OnComplete {
        param($result, $messages)
        Show-CPGuiScan -InputObject $result -Message $messages
    }
}

function Get-CPGuiDefaultConfigurationPath {
    <#
    .SYNOPSIS
        Geeft het standaard configuratiebestand: Config\CertPilot.psd1 in de module, zoals Import-CPConfiguration.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Config\CertPilot.psd1'
}

function Get-CPGuiDefaultConfiguration {
    <#
    .SYNOPSIS
        Geeft een configuratie zonder servers, voor een eerste start zonder configuratiebestand.
    .DESCRIPTION
        Dezelfde waarden als het bestand dat Save-CPConfiguration maakt: drempels 7 en
        16, en de mappen logs en reports naast de map van het bestand.
    .PARAMETER Path
        Het configuratiebestand dat bij Opslaan gemaakt zal worden.
    #>
    [CmdletBinding()]
    [OutputType('CertPilot.Configuration')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    $fullPath = [System.IO.Path]::GetFullPath($Path)
    $directory = Split-Path -Path $fullPath -Parent
    [PSCustomObject]@{
        PSTypeName   = 'CertPilot.Configuration'
        Path         = $fullPath
        Servers      = [string[]]@()
        CriticalDays = 7
        WarningDays  = 16
        LogPath      = [System.IO.Path]::GetFullPath((Join-Path -Path $directory -ChildPath '..\logs'))
        ReportPath   = [System.IO.Path]::GetFullPath((Join-Path -Path $directory -ChildPath '..\reports'))
        Provider     = $null
        Acme         = $null
        Adcs         = $null
        Notification = $null
        Discovery    = $null
    }
}

function Show-CPGuiConfiguration {
    <#
    .SYNOPSIS
        Toont wat van de configuratie afhangt buiten Instellingen: de servers in de titel, en de bron van de netwerkscan.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    $configuration = $script:CPGui.Configuration
    $controls = $script:CPGui.Controls
    $servers = @($configuration.Servers | Where-Object { $_ })
    $controls.SubtitleText.Text = if ($servers.Count -gt 0) { 'Servers: {0}' -f ($servers -join ', ') } else { 'Nog geen servers ingesteld' }
    $controls.ScanSourceText.Text = Get-CPGuiDiscoveryText -Discovery $configuration.Discovery
}

function Show-CPGuiSettingForm {
    <#
    .SYNOPSIS
        Vult het tabblad Instellingen met de configuratie en het account.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    $configuration = $script:CPGui.Configuration
    $controls = $script:CPGui.Controls
    $script:CPGui.ServerItems.Clear()
    foreach ($server in @($configuration.Servers | Where-Object { $_ })) {
        $script:CPGui.ServerItems.Add([string]$server)
    }
    $property = {
        param($Name, $Default)
        if ($configuration.PSObject.Properties[$Name] -and $null -ne $configuration.$Name) { [string]$configuration.$Name } else { $Default }
    }
    $controls.CriticalDaysBox.Text = & $property 'CriticalDays' '7'
    $controls.WarningDaysBox.Text = & $property 'WarningDays' '16'
    $controls.LogPathBox.Text = & $property 'LogPath' ''
    $controls.ReportPathBox.Text = & $property 'ReportPath' ''
    $controls.ConfigPathText.Text = if ($script:CPGui.FirstRun) {
        'Opslaan maakt het configuratiebestand {0}.' -f $script:CPGui.ConfigurationFile
    }
    else {
        'Configuratiebestand: {0}. Andere instellingen (CA, netwerkscan) staan in dat bestand, met uitleg in CertPilot.example.psd1.' -f $script:CPGui.ConfigurationFile
    }
    $controls.WelcomePanel.Visibility = if ($script:CPGui.FirstRun) { 'Visible' } else { 'Collapsed' }
    $controls.SettingsErrorText.Visibility = 'Collapsed'
    Show-CPGuiAccount
    Show-CPGuiNotification
    Show-CPGuiLocal
}

function Show-CPGuiAccount {
    <#
    .SYNOPSIS
        Toont welk account het venster gebruikt.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    $credential = $script:CPGui.Credential
    $script:CPGui.Controls.AccountText.Text = if ($credential -and $credential -ne [System.Management.Automation.PSCredential]::Empty) {
        'Het venster gebruikt het account {0}. Het moet administrator zijn op de servers.' -f $credential.UserName
    }
    else {
        ('Het venster gebruikt je eigen Windows-account ({0}\{1}). Dat volstaat voor deze pc, als PowerShell als administrator draait, en voor servers waarop jouw account administrator is. Anders: vul een account in.' -f
            [Environment]::UserDomainName, [Environment]::UserName)
    }
}

function Use-CPGuiAccount {
    <#
    .SYNOPSIS
        Kiest het account van het venster: het ingevulde account, of het eigen Windows-account.
    .DESCRIPTION
        Het wachtwoord komt rechtstreeks als SecureString uit het wachtwoordveld, en
        het veld wordt daarna leeggemaakt. Het account blijft alleen in het geheugen,
        tot een geplande taak het bewaart.
    .PARAMETER Windows
        Het eigen Windows-account gebruiken, zonder apart account.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [switch]$Windows
    )

    $controls = $script:CPGui.Controls
    if ($Windows) {
        $script:CPGui.Credential = [System.Management.Automation.PSCredential]::Empty
        $controls.AccountUserBox.Text = ''
        $controls.AccountPasswordBox.Clear()
        Show-CPGuiAccount
        Show-CPGuiStatus -Busy $false -Message 'Het venster gebruikt nu je eigen Windows-account.'
        return
    }

    $user = $controls.AccountUserBox.Text.Trim()
    $password = $controls.AccountPasswordBox.SecurePassword
    if (-not $user -or $password.Length -eq 0) {
        Show-CPGuiStatus -Busy $false -Message 'Vul een gebruiker en een wachtwoord in, bijvoorbeeld CONTOSO\admin.'
        return
    }
    $script:CPGui.Credential = [System.Management.Automation.PSCredential]::new($user, $password.Copy())
    $controls.AccountPasswordBox.Clear()
    Show-CPGuiAccount
    Show-CPGuiStatus -Busy $false -Message ('Het venster gebruikt nu het account {0}. Test de verbinding, of laad de inventaris opnieuw.' -f $user)
}

function Add-CPGuiServer {
    <#
    .SYNOPSIS
        Voegt een server toe aan de lijst op het tabblad Instellingen (nog niet opgeslagen).
    .PARAMETER Name
        De naam of het IP-adres.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Name
    )

    $controls = $script:CPGui.Controls
    $server = ([string]$Name).Trim()
    if (-not $server) {
        Show-CPGuiStatus -Busy $false -Message 'Typ eerst de naam of het IP-adres van een server.'
        return
    }
    if ($server -match '\s|[\\/]') {
        Show-CPGuiStatus -Busy $false -Message ('"{0}" is geen geldige servernaam: gebruik een naam of een IP-adres, zonder spaties.' -f $server)
        return
    }
    if (@($script:CPGui.ServerItems | Where-Object { $_ -eq $server }).Count -gt 0) {
        Show-CPGuiStatus -Busy $false -Message ('{0} staat al in de lijst.' -f $server)
        return
    }
    $script:CPGui.ServerItems.Add($server)
    $controls.ServerBox.Text = ''
    Show-CPGuiStatus -Busy $false -Message ('{0} toegevoegd. Test de verbinding, en klik op Opslaan.' -f $server)
}

function Get-CPGuiSettingsValue {
    <#
    .SYNOPSIS
        Leest het tabblad Instellingen, en geeft de waarden voor Save-CPConfiguration of de problemen.
    .DESCRIPTION
        Een map wordt alleen meegegeven als ze veranderd is: zo blijft een relatief
        pad in het bestand (zoals ..\logs) staan.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $controls = $script:CPGui.Controls
    $configuration = $script:CPGui.Configuration
    $problems = [System.Collections.Generic.List[string]]::new()
    $value = @{}

    $servers = @($script:CPGui.ServerItems | Where-Object { $_ })
    if ($servers.Count -eq 0) {
        $problems.Add('Voeg minstens een server toe. Geen andere server? Kies "Deze pc toevoegen".')
    }
    $value.Servers = [string[]]$servers

    $days = @{}
    foreach ($field in @(
            @{ Key = 'CriticalDays'; Box = 'CriticalDaysBox'; Label = 'Kritiek' }
            @{ Key = 'WarningDays'; Box = 'WarningDaysBox'; Label = 'Waarschuwing' }
        )) {
        $number = 0
        if (-not [int]::TryParse($controls[$field.Box].Text.Trim(), [ref]$number) -or $number -lt 1 -or $number -gt 3650) {
            $problems.Add(('{0}: geef een aantal dagen tussen 1 en 3650.' -f $field.Label))
        }
        else {
            $days[$field.Key] = $number
            $value[$field.Key] = $number
        }
    }
    if ($days.Count -eq 2 -and $days.CriticalDays -ge $days.WarningDays) {
        $problems.Add('Kritiek moet minder dagen zijn dan Waarschuwing.')
    }

    foreach ($field in @(
            @{ Key = 'LogPath'; Box = 'LogPathBox'; Label = 'Log' }
            @{ Key = 'ReportPath'; Box = 'ReportPathBox'; Label = 'Rapporten' }
        )) {
        $text = $controls[$field.Box].Text.Trim()
        if (-not $text) {
            $problems.Add(('{0}: geef een map.' -f $field.Label))
        }
        elseif ($text -ne [string]$configuration.($field.Key)) {
            $value[$field.Key] = $text
        }
    }

    [PSCustomObject]@{ Value = $value; Problems = $problems.ToArray() }
}

function Invoke-CPGuiSave {
    <#
    .SYNOPSIS
        Slaat het tabblad Instellingen op in het configuratiebestand, en laadt daarna de inventaris opnieuw.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    if ($script:CPGui.Busy) {
        return
    }
    $controls = $script:CPGui.Controls
    $settings = Get-CPGuiSettingsValue
    if ($settings.Problems.Count -gt 0) {
        $controls.SettingsErrorText.Text = $settings.Problems -join [Environment]::NewLine
        $controls.SettingsErrorText.Visibility = 'Visible'
        Show-CPGuiStatus -Busy $false -Message 'Niet opgeslagen: kijk de rode meldingen na.'
        return
    }

    try {
        $configuration = Save-CPConfiguration -Path $script:CPGui.ConfigurationFile -Value $settings.Value -Confirm:$false
    }
    catch {
        $controls.SettingsErrorText.Text = $_.Exception.Message
        $controls.SettingsErrorText.Visibility = 'Visible'
        Show-CPGuiStatus -Busy $false -Message 'Niet opgeslagen: kijk de rode melding na.'
        return
    }

    $script:CPGui.Configuration = $configuration
    $script:CPGui.FirstRun = $false
    # Write-CPLog onthoudt de map van het log; die kan veranderd zijn.
    $script:CPLogDirectory = $null
    Show-CPGuiConfiguration
    Show-CPGuiSettingForm
    Show-CPGuiStatus -Busy $false -Message 'Instellingen opgeslagen.'
    Invoke-CPGuiInventory
}

function Invoke-CPGuiConnectionTest {
    <#
    .SYNOPSIS
        Test op de achtergrond de verbinding met de servers in de lijst (ook als ze nog niet opgeslagen zijn).
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    $servers = @($script:CPGui.ServerItems | Where-Object { $_ })
    if ($script:CPGui.Busy -or $servers.Count -eq 0) {
        return
    }
    Show-CPGuiStatus -Busy $true -Message ('Verbinding testen met {0} ...' -f ($servers -join ', '))
    Invoke-CPGuiJob -ScriptBlock {
        param([string[]]$ComputerName, [System.Management.Automation.PSCredential]$Credential)
        # Test-CPServerConnection is privaat: het draait in de module zelf.
        & (Get-Module -Name CertPilot) {
            param([string[]]$ComputerName, [System.Management.Automation.PSCredential]$Credential)
            Test-CPServerConnection -ComputerName $ComputerName -Credential $Credential
        } $ComputerName $Credential
    } -Parameters @{
        ComputerName = [string[]]$servers
        Credential   = $script:CPGui.Credential
    } -OnComplete {
        param($result, $messages)
        Show-CPGuiConnectionResult -InputObject $result -Message $messages
    }
}

function Show-CPGuiConnectionResult {
    <#
    .SYNOPSIS
        Toont het resultaat van de verbindingstest in de tabel onder de servers.
    .PARAMETER InputObject
        De resultaten van Test-CPServerConnection.
    .PARAMETER Message
        Fouten van de taak zelf.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$InputObject = @(),

        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]]$Message = @()
    )

    $results = @($InputObject | Where-Object { $null -ne $_ })
    $script:CPGui.ConnectionRows.Clear()
    foreach ($result in $results) {
        $script:CPGui.ConnectionRows.Add($result)
    }
    $script:CPGui.Controls.ConnectionGrid.Visibility = if ($results.Count -gt 0) { 'Visible' } else { 'Collapsed' }

    $ok = @($results | Where-Object { $_.Status -eq 'OK' }).Count
    $status = if ($results.Count -eq 0) {
        'De verbindingstest gaf geen resultaat: {0}' -f (@($Message | Where-Object { $_ }) -join ' ')
    }
    elseif ($ok -eq $results.Count) {
        'Verbinding in orde met alle {0} server(s).' -f $results.Count
    }
    else {
        'Verbinding in orde met {0} van {1} server(s). De uitleg staat in de tabel.' -f $ok, $results.Count
    }
    Show-CPGuiStatus -Busy $false -Message $status
}

function Invoke-CPGuiReport {
    <#
    .SYNOPSIS
        Maakt een rapport in CSV en HTML van de getoonde inventaris, zoals keuze 2 van het menu.
    .DESCRIPTION
        Het paneel boven de tabel toont beide bestanden, met knoppen om het HTML-rapport,
        het CSV-bestand of de map te openen. Het venster opent zelf niets: zo is het
        duidelijk dat er twee bestanden zijn, en kies je zelf welk je nodig hebt.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    if ($script:CPGui.Busy -or @($script:CPGui.Items).Count -eq 0) {
        return
    }
    $configurationParameters = @{}
    if ($script:CPGui.ConfigurationPath) {
        $configurationParameters.ConfigurationPath = $script:CPGui.ConfigurationPath
    }
    try {
        $files = @($script:CPGui.Items | Export-CPReport @configurationParameters -ErrorAction Stop)
    }
    catch {
        Show-CPGuiStatus -Busy $false -Message ('Het rapport werd niet geschreven: {0}' -f $_.Exception.Message)
        return
    }
    $html = $files | Where-Object { $_.Extension -eq '.html' } | Select-Object -First 1
    $csv = $files | Where-Object { $_.Extension -eq '.csv' } | Select-Object -First 1
    if (-not $html -and -not $csv) {
        Show-CPGuiStatus -Busy $false -Message 'Het rapport werd niet geschreven.'
        return
    }
    $script:CPGui.Report = @{
        Html = if ($html) { $html.FullName } else { $null }
        Csv  = if ($csv) { $csv.FullName } else { $null }
    }

    $controls = $script:CPGui.Controls
    $brush = [System.Windows.Media.BrushConverter]::new()
    $lines = @(
        if ($html) { 'HTML (om te lezen of af te drukken): {0}' -f $html.FullName }
        if ($csv) { 'CSV (voor Excel): {0}' -f $csv.FullName }
    )
    $controls.ResultTitle.Text = 'Rapport geschreven: {0} certificaten' -f @($script:CPGui.Items).Count
    $controls.ResultText.Text = $lines -join [Environment]::NewLine
    $controls.ResultText.Visibility = 'Visible'
    $controls.OpenHtmlButton.Visibility = if ($html) { 'Visible' } else { 'Collapsed' }
    $controls.OpenCsvButton.Visibility = if ($csv) { 'Visible' } else { 'Collapsed' }
    $controls.ReportActions.Visibility = 'Visible'
    $controls.ResultPanel.Background = $brush.ConvertFromString('#EBFBEE')
    $controls.ResultPanel.BorderBrush = $brush.ConvertFromString('#8CE99A')
    $controls.ResultTitle.Foreground = $brush.ConvertFromString('#1B5E20')
    $controls.ResultPanel.Visibility = 'Visible'
    Show-CPGuiStatus -Busy $false -Message 'Rapport geschreven in HTML en CSV.'
}

function Open-CPGuiReport {
    <#
    .SYNOPSIS
        Opent het laatste rapport: het HTML-bestand, het CSV-bestand, of de map in Verkenner.
    .PARAMETER Kind
        Html, Csv of Folder.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Html', 'Csv', 'Folder')]
        [string]$Kind
    )

    $report = $script:CPGui.Report
    if (-not $report) {
        return
    }
    if ($Kind -eq 'Folder') {
        # Verkenner opent de map met het bestand geselecteerd.
        $file = if ($report.Csv) { $report.Csv } else { $report.Html }
        Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"{0}"' -f $file)
        return
    }
    $file = $report[$Kind]
    if ($file) {
        Invoke-Item -LiteralPath $file
    }
}

function Get-CPGuiTaskStatus {
    <#
    .SYNOPSIS
        Beschrijft de geplande taak van CertPilot in gewone taal: bestaat ze, wanneer draait ze, hoe liep de laatste keer.
    .PARAMETER TaskName
        De naam van de taak in de map \CertPilot\.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$TaskName = $script:CPGuiTaskName
    )

    $task = Get-ScheduledTask -TaskPath '\CertPilot\' -TaskName $TaskName -ErrorAction SilentlyContinue
    if (-not $task) {
        return [PSCustomObject]@{ Exists = $false; At = $null; Text = 'Er is nog geen geplande taak.' }
    }

    $at = $null
    $trigger = @($task.Triggers) | Select-Object -First 1
    if ($trigger -and $trigger.StartBoundary) {
        $at = ([datetime]$trigger.StartBoundary).ToString('HH:mm')
    }
    $info = Get-ScheduledTaskInfo -TaskPath '\CertPilot\' -TaskName $TaskName -ErrorAction SilentlyContinue
    $last = 'nog niet uitgevoerd'
    if ($info -and $info.LastRunTime -and $info.LastRunTime.Year -gt 2000) {
        $code = [int64]$info.LastTaskResult
        # Taakplanner krijgt via conhost.exe altijd 0 (zie Register-CPScheduledTask):
        # het echte resultaat staat in de samenvatting in het log.
        $run = $null
        if ($code -notin 267009, 267011) {
            try {
                $run = Get-CPAutoRenewalOutcome -Since $info.LastRunTime
            }
            catch {
                Write-Verbose ('Het log kon niet gelezen worden: {0}' -f $_.Exception.Message)
            }
        }
        $outcome = if ($run -and $run.Stopped) { 'gestopt door een fout: {0}' -f $run.Detail }
        elseif ($run -and $run.Success) { 'geslaagd ({0})' -f $run.Detail }
        elseif ($run) { 'niet alles gelukt: {0}' -f $run.Detail }
        else {
            switch ($code) {
                0 { 'geen samenvatting in het log gevonden; kijk het log van die dag na' }
                1 { 'niet alles gelukt (zie het log)' }
                2 { 'gestopt door een fout (zie het log)' }
                267009 { 'loopt nu' }
                267011 { 'nog niet uitgevoerd' }
                default { 'code {0}' -f $info.LastTaskResult }
            }
        }
        $last = '{0}, {1}' -f $info.LastRunTime.ToString('dd/MM HH:mm'), $outcome
    }
    $text = 'De taak bestaat: elke dag om {0}. Laatste uitvoering: {1}.' -f $(if ($at) { $at } else { '?' }), $last
    if ($task.State -eq 'Disabled') {
        $text += ' De taak staat uit.'
    }
    [PSCustomObject]@{ Exists = $true; At = $at; Text = $text }
}

function Show-CPGuiTaskStatus {
    <#
    .SYNOPSIS
        Toont de toestand van de geplande taak op het tabblad Instellingen.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    $controls = $script:CPGui.Controls
    try {
        $status = Get-CPGuiTaskStatus
    }
    catch {
        $status = [PSCustomObject]@{ Exists = $false; At = $null; Text = ('De geplande taken konden niet gelezen worden: {0}' -f $_.Exception.Message) }
    }
    $script:CPGui.TaskExists = [bool]$status.Exists
    $controls.TaskStatusText.Text = $status.Text
    $controls.TaskRegisterButton.Content = if ($status.Exists) { 'Taak bijwerken' } else { 'Taak aanmaken' }
    if ($status.At) {
        $controls.TaskTimeBox.Text = $status.At
    }
    Show-CPGuiStatus -Busy $script:CPGui.Busy
}

function Invoke-CPGuiTaskRegistration {
    <#
    .SYNOPSIS
        Maakt, werkt bij of verwijdert de geplande taak, na een bevestiging.
    .DESCRIPTION
        De taak (Invoke-CPAutoRenewal) heeft een account in een bestand nodig. Het
        venster bewaart het gekozen account met Export-Clixml in
        %LOCALAPPDATA%\CertPilot\account.xml: Windows versleutelt het zo, dat alleen
        deze gebruiker het op deze pc kan lezen.
    .PARAMETER Remove
        De taak verwijderen in plaats van ze te maken.
    .PARAMETER AccountFile
        Waar het account bewaard wordt. Standaard %LOCALAPPDATA%\CertPilot\account.xml.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [switch]$Remove,

        [ValidateNotNullOrEmpty()]
        [string]$AccountFile = (Join-Path -Path ([Environment]::GetFolderPath('LocalApplicationData')) -ChildPath 'CertPilot\account.xml')
    )

    if ($script:CPGui.Busy) {
        return
    }
    $controls = $script:CPGui.Controls

    if ($Remove) {
        $answer = Show-CPGuiMessageBox -Text 'De geplande taak verwijderen? Certificaten worden dan niet meer elke dag vanzelf vernieuwd.' -Buttons YesNo -Icon Question
        if ($answer -ne 'Yes') {
            return
        }
        try {
            Unregister-CPScheduledTask -TaskName $script:CPGuiTaskName -Confirm:$false -ErrorAction Stop
            Show-CPGuiStatus -Busy $false -Message 'De geplande taak is verwijderd.'
        }
        catch {
            Show-CPGuiStatus -Busy $false -Message ('De taak werd niet verwijderd: {0}' -f $_.Exception.Message)
        }
        Show-CPGuiTaskStatus
        return
    }

    $credential = $script:CPGui.Credential
    if (-not $credential -or $credential -eq [System.Management.Automation.PSCredential]::Empty) {
        $null = Show-CPGuiMessageBox -Icon Information -Text ('De geplande taak heeft een account nodig dat bewaard kan worden. Vul bij Account een gebruiker en wachtwoord in, ' +
            'klik op "Dit account gebruiken", en probeer opnieuw.')
        return
    }
    $time = $controls.TaskTimeBox.Text.Trim()
    $at = [datetime]::MinValue
    if ($time -notmatch '^\d{1,2}:\d{2}$' -or -not [datetime]::TryParseExact($time, 'H:mm', [cultureinfo]::InvariantCulture, 'None', [ref]$at)) {
        Show-CPGuiStatus -Busy $false -Message ('"{0}" is geen uur. Schrijf het als 07:00.' -f $time)
        return
    }
    $status = @('Kritiek', 'Vervallen')
    if ($controls.TaskWarningCheck.IsChecked) {
        $status = @('Waarschuwing') + $status
    }

    $question = ('Een geplande taak die elke dag om {0} vernieuwt wat {1} is, als {2}\{3}, met het account {4}?' -f
        $at.ToString('HH:mm'), (($status | ForEach-Object { $_.ToLowerInvariant() }) -join ', '), [Environment]::UserDomainName, [Environment]::UserName, $credential.UserName) +
    [Environment]::NewLine + [Environment]::NewLine +
    ('Het account wordt versleuteld bewaard in {0}; alleen jij kunt het op deze pc lezen. Na een vernieuwing worden de oude certificaten verwijderd.' -f $AccountFile)
    if ($script:CPGui.TaskExists) {
        $question += [Environment]::NewLine + 'De bestaande taak wordt bijgewerkt.'
    }
    $answer = Show-CPGuiMessageBox -Text $question -Buttons YesNo -Icon Question
    if ($answer -ne 'Yes') {
        return
    }

    try {
        $directory = Split-Path -Path $AccountFile -Parent
        if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
            $null = New-Item -Path $directory -ItemType Directory -Force
        }
        $credential | Export-Clixml -LiteralPath $AccountFile -Force
        $registerParameters = @{
            AccountFile          = $AccountFile
            At                   = $at
            TaskName             = $script:CPGuiTaskName
            Status               = $status
            RemoveOldCertificate = $true
            Force                = $true
            Confirm              = $false
            ErrorAction          = 'Stop'
        }
        if ($script:CPGui.ConfigurationPath) {
            $registerParameters.ConfigurationPath = $script:CPGui.ConfigurationPath
        }
        $null = Register-CPScheduledTask @registerParameters
        Show-CPGuiStatus -Busy $false -Message ('De geplande taak draait elke dag om {0}.' -f $at.ToString('HH:mm'))
    }
    catch {
        Show-CPGuiStatus -Busy $false -Message ('De taak werd niet gemaakt: {0}' -f $_.Exception.Message)
    }
    Show-CPGuiTaskStatus
}

function Get-CPGuiNotificationWhen {
    <#
    .SYNOPSIS
        Geeft de keuze van het venster (Always, OnChange, OnFailure) in gewone taal.
    .PARAMETER When
        De waarde uit de configuratie.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyString()]
        [string]$When
    )

    switch ($When) {
        'Always' { 'na elke uitvoering' }
        'OnFailure' { 'alleen als er iets misliep' }
        default { 'als er iets vernieuwd werd of misliep' }
    }
}

function Show-CPGuiNotification {
    <#
    .SYNOPSIS
        Toont op het tabblad Instellingen of de meldingen in Teams aan staan, en wanneer.
    .DESCRIPTION
        Het webhook-adres zelf wordt nooit getoond: het veld blijft leeg. Een nieuw
        adres invullen vervangt het bewaarde.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    $controls = $script:CPGui.Controls
    $configuration = $script:CPGui.Configuration
    $notification = if ($configuration.PSObject.Properties['Notification']) { $configuration.Notification } else { $null }
    $when = if ($notification -and $notification.When) { [string]$notification.When } else { 'OnChange' }
    foreach ($item in $controls.NotificationWhenBox.Items) {
        if ($item.Tag -eq $when) {
            $controls.NotificationWhenBox.SelectedItem = $item
        }
    }
    $controls.NotificationUrlBox.Clear()
    $controls.NotificationStatusText.Text = if ($notification) {
        $text = 'Meldingen staan aan: {0}. Het adres staat in {1}; vul een nieuw adres in om het te vervangen.' -f
        (Get-CPGuiNotificationWhen -When $when), $notification.TeamsWebhookFile
        if (-not (Test-Path -LiteralPath $notification.TeamsWebhookFile -PathType Leaf)) {
            $text += ' Let op: dat bestand bestaat niet; plak het adres opnieuw.'
        }
        $text
    }
    else {
        'Meldingen staan uit.'
    }
}

function Invoke-CPGuiNotificationSave {
    <#
    .SYNOPSIS
        Zet de meldingen in Teams aan (met het ingevulde adres en de keuze Wanneer), of zet ze uit.
    .DESCRIPTION
        Het adres komt in een bestand buiten de repository: het bestaande bestand uit
        de configuratie, anders %LOCALAPPDATA%\CertPilot\teams-webhook.txt. In de
        configuratie komt alleen het pad, in het blok Notification. Het adres komt
        nooit in het log of in een melding van het venster.
    .PARAMETER Off
        Het blok Notification uit de configuratie halen. Het bestand met het adres
        blijft staan.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [switch]$Off
    )

    if ($script:CPGui.Busy) {
        return
    }
    $controls = $script:CPGui.Controls
    if ($script:CPGui.FirstRun) {
        Show-CPGuiStatus -Busy $false -Message 'Sla eerst de servers op met Opslaan onderaan, en zet daarna de meldingen aan.'
        return
    }
    $existing = if ($script:CPGui.Configuration.PSObject.Properties['Notification']) { $script:CPGui.Configuration.Notification } else { $null }

    if ($Off) {
        if (-not $existing) {
            return
        }
        $answer = Show-CPGuiMessageBox -Icon Question -Buttons YesNo -Text ('Meldingen in Teams uitzetten? Het bestand met het adres ({0}) blijft staan; verwijder het als je het adres niet meer nodig hebt.' -f $existing.TeamsWebhookFile)
        if ($answer -ne 'Yes') {
            return
        }
        $value = @{ Notification = $null }
        $done = 'Meldingen in Teams staan uit.'
    }
    else {
        $url = $controls.NotificationUrlBox.Password.Trim()
        if (-not $url -and -not $existing) {
            Show-CPGuiStatus -Busy $false -Message 'Plak eerst het webhook-adres uit de workflow in Teams.'
            return
        }
        if ($url -and $url -notmatch '^https://\S+$') {
            Show-CPGuiStatus -Busy $false -Message 'Dat is geen webhook-adres: het moet met https:// beginnen, zonder spaties.'
            return
        }
        $when = if ($controls.NotificationWhenBox.SelectedItem) { [string]$controls.NotificationWhenBox.SelectedItem.Tag } else { 'OnChange' }
        $file = if ($existing) { $existing.TeamsWebhookFile } else { $script:CPGuiWebhookFile }
        if ($url) {
            try {
                $path = [Environment]::ExpandEnvironmentVariables($file)
                $directory = Split-Path -Path $path -Parent
                if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
                    $null = New-Item -Path $directory -ItemType Directory -Force
                }
                Set-Content -LiteralPath $path -Value $url -NoNewline -Encoding utf8 -ErrorAction Stop
            }
            catch {
                Show-CPGuiStatus -Busy $false -Message ('Het adres kon niet bewaard worden: {0}' -f $_.Exception.Message)
                return
            }
        }
        $value = @{ Notification = [ordered]@{ TeamsWebhookFile = $file; When = $when } }
        $done = 'Meldingen in Teams staan aan: {0}.' -f (Get-CPGuiNotificationWhen -When $when)
    }

    try {
        $configuration = Save-CPConfiguration -Path $script:CPGui.ConfigurationFile -Value $value -Confirm:$false
    }
    catch {
        $controls.SettingsErrorText.Text = $_.Exception.Message
        $controls.SettingsErrorText.Visibility = 'Visible'
        Show-CPGuiStatus -Busy $false -Message 'Meldingen niet opgeslagen: kijk de rode melding na.'
        return
    }
    $script:CPGui.Configuration = $configuration
    $controls.SettingsErrorText.Visibility = 'Collapsed'
    Show-CPGuiNotification
    Show-CPGuiStatus -Busy $false -Message $done
}

function Invoke-CPGuiNotificationTest {
    <#
    .SYNOPSIS
        Stuurt op de achtergrond een testmelding naar Teams: naar het ingevulde adres, anders naar het bewaarde.
    .DESCRIPTION
        Een ingevuld adres komt alleen even in een tijdelijk bestand, dat na de test
        verwijderd wordt. Zo kun je een adres testen voor je het opslaat.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    if ($script:CPGui.Busy) {
        return
    }
    $url = $script:CPGui.Controls.NotificationUrlBox.Password.Trim()
    $existing = if ($script:CPGui.Configuration.PSObject.Properties['Notification']) { $script:CPGui.Configuration.Notification } else { $null }
    if (-not $url -and -not $existing) {
        Show-CPGuiStatus -Busy $false -Message 'Plak eerst het webhook-adres uit de workflow in Teams.'
        return
    }
    Show-CPGuiStatus -Busy $true -Message 'Testmelding sturen ...'
    Invoke-CPGuiJob -ScriptBlock {
        param([string]$Url, [string]$WebhookFile)
        # Send-CPTeamsNotification is privaat: het draait in de module zelf.
        & (Get-Module -Name CertPilot) {
            param([string]$Url, [string]$WebhookFile)
            $temporary = $null
            if ($Url) {
                $temporary = [System.IO.Path]::GetTempFileName()
                Set-Content -LiteralPath $temporary -Value $Url -NoNewline -Encoding utf8
                $WebhookFile = $temporary
            }
            try {
                Send-CPTeamsNotification -WebhookFile $WebhookFile -Title 'CertPilot: testmelding' -Style Good `
                    -Fact ([ordered]@{ 'Verstuurd vanaf' = [Environment]::MachineName; 'Door' = [Environment]::UserName }) `
                    -Footer 'Vanuit het venster van CertPilot. Werkt dit, dan komen de meldingen van de geplande taak hier ook.' `
                    -RetrySeconds @()
            }
            finally {
                if ($temporary) {
                    Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
                }
            }
        } $Url $WebhookFile
    } -Parameters @{
        Url         = $url
        WebhookFile = $(if ($existing) { [string]$existing.TeamsWebhookFile } else { '' })
    } -OnComplete {
        param($result, $messages)
        $sent = @($result | Where-Object { $_ -eq $true }).Count -gt 0
        $message = if ($sent) {
            'Testmelding verstuurd. Kijk in het Teams-kanaal; het kan een minuut duren.'
        }
        else {
            'Testmelding niet verstuurd: {0}' -f (@($messages | Where-Object { $_ } | Select-Object -Unique) -join ' ')
        }
        Show-CPGuiStatus -Busy $false -Message $message
    }
}

function Get-CPGuiLocalText {
    <#
    .SYNOPSIS
        Zet het resultaat van Get-CPLocalReadiness om naar de uitleg in het paneel Deze pc.
    .PARAMETER Readiness
        Het resultaat van Get-CPLocalReadiness: IsAdmin, Remoting en IIS.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object]$Readiness
    )

    $lines = @(
        if ($Readiness.IsAdmin -and $Readiness.Remoting -and $Readiness.IIS) {
            'Deze pc is klaar. Klik op Verbinding testen om het na te kijken.'
        }
        if ($Readiness.IsAdmin) {
            '- PowerShell draait als administrator.'
        }
        else {
            '- PowerShell draait niet als administrator. Dat is nodig om de certificaten van deze pc te lezen en te installeren: klik op "Opnieuw openen als administrator".'
        }
        if ($Readiness.Remoting) {
            '- Remoting staat aan.'
        }
        else {
            '- Remoting staat uit. CertPilot leest ook deze pc via remoting: klik een keer op "Remoting aanzetten".'
        }
        if ($Readiness.IIS) {
            '- IIS staat aan.'
        }
        else {
            '- IIS staat niet op deze pc, dus er zijn geen websites. Zet het aan als administrator: zie "Aan de slag zonder labo" in de README.'
        }
    )
    $lines -join [Environment]::NewLine
}

function Show-CPGuiLocal {
    <#
    .SYNOPSIS
        Toont het paneel Deze pc zolang localhost (of de eigen naam) in de lijst met servers staat.
    .DESCRIPTION
        De toestand van deze pc wordt een keer bekeken, en bewaard in $script:CPGui.Local.
        Refresh kijkt opnieuw, bijvoorbeeld nadat remoting aangezet is.
    .PARAMETER Refresh
        De toestand opnieuw bekijken.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [switch]$Refresh
    )

    $controls = $script:CPGui.Controls
    $hasLocal = @($script:CPGui.ServerItems | Where-Object { $_ -and (Test-CPLocalComputer -ComputerName $_) }).Count -gt 0
    if (-not $hasLocal) {
        $controls.LocalPanel.Visibility = 'Collapsed'
        return
    }
    if ($Refresh -or -not $script:CPGui.Local) {
        $script:CPGui.Local = Get-CPLocalReadiness
    }
    $local = $script:CPGui.Local
    $controls.LocalText.Text = Get-CPGuiLocalText -Readiness $local
    $controls.LocalRemotingButton.Visibility = if ($local.Remoting) { 'Collapsed' } else { 'Visible' }
    $controls.LocalAdminButton.Visibility = if ($local.IsAdmin) { 'Collapsed' } else { 'Visible' }
    $controls.LocalActions.Visibility = if ($local.Remoting -and $local.IsAdmin) { 'Collapsed' } else { 'Visible' }
    $controls.LocalPanel.Visibility = 'Visible'
}

function Invoke-CPGuiLocalRemoting {
    <#
    .SYNOPSIS
        Zet na een bevestiging remoting aan op deze pc (Enable-CPLocalRemoting), op de achtergrond.
    .DESCRIPTION
        Windows vraagt daarna zelf om toestemming (UAC). Het venster wacht op de
        achtergrond, zodat het blijft reageren.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    if ($script:CPGui.Busy) {
        return
    }
    $text = 'Remoting aanzetten op deze pc?' + [Environment]::NewLine + [Environment]::NewLine +
    'Windows vraagt daarna om toestemming. Dan voert Windows PowerShell als administrator Enable-PSRemoting uit. Dat:' + [Environment]::NewLine +
    '- start de dienst WinRM, die voortaan mee opstart;' + [Environment]::NewLine +
    '- opent poort 5985 in de firewall. Alleen een administrator van deze pc kan zo verbinden;' + [Environment]::NewLine +
    '- zet LocalAccountTokenFilterPolicy op 1.' + [Environment]::NewLine + [Environment]::NewLine +
    'Hoe je dit terugdraait, staat in de README bij "Aan de slag zonder labo".'
    if ((Show-CPGuiMessageBox -Text $text -Buttons YesNo -Icon Question) -ne 'Yes') {
        Show-CPGuiStatus -Busy $false -Message 'Remoting niet aangezet.'
        return
    }

    Show-CPGuiStatus -Busy $true -Message 'Remoting aanzetten: Windows vraagt om toestemming ...'
    Invoke-CPGuiJob -ScriptBlock {
        # Enable-CPLocalRemoting is privaat: het draait in de module zelf.
        & (Get-Module -Name CertPilot) { Enable-CPLocalRemoting -Confirm:$false }
    } -OnComplete {
        param($result, $messages)
        $outcome = @($result | Where-Object { $_ -and $_.PSObject.Properties['Success'] }) | Select-Object -First 1
        $message = if (-not $outcome) {
            'Remoting aanzetten gaf geen resultaat: {0}' -f (@($messages | Where-Object { $_ }) -join ' ')
        }
        elseif ($outcome.Success) {
            '{0} Klik op Verbinding testen.' -f $outcome.Message
        }
        else {
            $outcome.Message
        }
        Show-CPGuiLocal -Refresh
        Show-CPGuiStatus -Busy $false -Message $message
    }
}

function Get-CPGuiAdminCommand {
    <#
    .SYNOPSIS
        Geeft het commando dat het venster opnieuw opent: de module laden en Start-CPGui met hetzelfde configuratiebestand.
    .DESCRIPTION
        Lukt het starten niet, dan blijft de console open met de fout, tot je op Enter drukt.
    .PARAMETER ModulePath
        Het pad naar CertPilot.psd1.
    .PARAMETER ConfigurationPath
        Het configuratiebestand van het venster.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$ModulePath,

        [Parameter(Mandatory)]
        [string]$ConfigurationPath
    )

    $quote = { param($Value) "'" + ($Value -replace "'", "''") + "'" }
    'try {{ Import-Module -Name {0} -Force -ErrorAction Stop; Start-CPGui -ConfigurationPath {1} }} catch {{ Write-Host $_ -ForegroundColor Red; $null = Read-Host ''Druk op Enter om te sluiten'' }}' -f
    (& $quote $ModulePath), (& $quote $ConfigurationPath)
}

function Invoke-CPGuiAdminRestart {
    <#
    .SYNOPSIS
        Opent het venster opnieuw als administrator, en sluit dit venster.
    .DESCRIPTION
        Windows vraagt om toestemming (UAC). Wordt die geweigerd, dan blijft dit venster
        open. Het nieuwe venster gebruikt het eigen Windows-account en hetzelfde
        configuratiebestand; wat niet opgeslagen is, gaat verloren.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    if ($script:CPGui.Busy -or -not (Test-CPGuiCanClose)) {
        return
    }
    $text = 'Het venster opnieuw openen als administrator?' + [Environment]::NewLine + [Environment]::NewLine +
    'Windows vraagt om toestemming. Daarna sluit dit venster, en opent een nieuw venster met hetzelfde configuratiebestand. Wat je nog niet opsloeg, gaat verloren.'
    if ((Show-CPGuiMessageBox -Text $text -Buttons YesNo -Icon Question) -ne 'Yes') {
        return
    }

    $modulePath = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'CertPilot.psd1'
    $command = Get-CPGuiAdminCommand -ModulePath $modulePath -ConfigurationPath $script:CPGui.ConfigurationFile
    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($command))
    try {
        $null = Start-Process -FilePath ([Environment]::ProcessPath) -Verb RunAs -ErrorAction Stop `
            -ArgumentList '-NoProfile', '-STA', '-WindowStyle', 'Minimized', '-EncodedCommand', $encoded
    }
    catch {
        $message = if (Test-CPUserCancelled -Exception $_.Exception) {
            'Geannuleerd: het venster blijft open zonder adminrechten.'
        }
        else {
            'Opnieuw openen als administrator lukte niet: {0}' -f $_.Exception.Message
        }
        Show-CPGuiStatus -Busy $false -Message $message
        return
    }
    $script:CPGui.Window.Close()
}
