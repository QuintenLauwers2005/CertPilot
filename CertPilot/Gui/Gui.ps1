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

# De statussen die keuze 3 van het menu vernieuwt.
$script:CPGuiRenewable = @('Waarschuwing', 'Kritiek', 'Vervallen')

# Elk element uit CertPilot.xaml dat de code gebruikt.
$script:CPGuiControlNames = @(
    'SubtitleText', 'StatusText', 'Progress', 'Tabs', 'InventoryTab', 'LogTab',
    'TileVervallen', 'TileKritiek', 'TileWaarschuwing', 'TileOK', 'TileTotaal',
    'SearchBox', 'ReloadButton', 'DashboardButton', 'WarningPanel', 'WarningText', 'InventoryGrid',
    'ResultPanel', 'ResultTitle', 'ResultText', 'ResultCloseButton',
    'SelectAttentionButton', 'ClearSelectionButton', 'RenewButton',
    'ScanTab', 'ScanSourceText', 'ScanButton', 'ScanSummaryText', 'ScanGrid',
    'LogPathText', 'LogBox', 'LogReloadButton'
)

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
        Het configuratiebestand, als het niet het standaardbestand is.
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
        [string]$ConfigurationPath
    )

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
        Job               = $null
        Busy              = $false
    }

    $controls.SubtitleText.Text = 'Servers: {0}' -f (@($Configuration.Servers) -join ', ')
    $controls.ScanGrid.ItemsSource = $script:CPGui.ScanRows
    $controls.ScanSourceText.Text = Get-CPGuiDiscoveryText -Discovery $Configuration.Discovery
    $controls.ScanButton.Add_Click({ Invoke-CPGuiScan })
    $controls.ReloadButton.Add_Click({ Invoke-CPGuiInventory })
    $controls.DashboardButton.Add_Click({ Invoke-CPGuiDashboard })
    $controls.SearchBox.Add_TextChanged({ $script:CPGui.View.Refresh() })
    $controls.LogReloadButton.Add_Click({ Show-CPGuiLog })
    $controls.SelectAttentionButton.Add_Click({ Select-CPGuiRow -Status $script:CPGuiRenewable })
    $controls.ClearSelectionButton.Add_Click({ Select-CPGuiRow -None })
    $controls.RenewButton.Add_Click({ Invoke-CPGuiRenewal })
    $controls.ResultCloseButton.Add_Click({ $script:CPGui.Controls.ResultPanel.Visibility = 'Collapsed' })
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
            if ($args[1].OriginalSource -eq $script:CPGui.Controls.Tabs -and
                $script:CPGui.Controls.Tabs.SelectedItem -eq $script:CPGui.Controls.LogTab) {
                Show-CPGuiLog
            }
        })
    $Window.Add_KeyDown({
            # $args[1] is de KeyEventArgs.
            if ($args[1].Key -eq 'F5') {
                Invoke-CPGuiInventory
            }
        })
    $Window.Add_ContentRendered({ Invoke-CPGuiInventory })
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
    $controls.Progress.Visibility = if ($Busy) { 'Visible' } else { 'Collapsed' }
    $controls.ReloadButton.IsEnabled = -not $Busy
    # Het dashboard en de selectie hebben een inventaris nodig.
    $controls.DashboardButton.IsEnabled = (-not $Busy) -and $hasItems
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
