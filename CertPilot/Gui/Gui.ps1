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

# Elk element uit CertPilot.xaml dat de code gebruikt.
$script:CPGuiControlNames = @(
    'SubtitleText', 'StatusText', 'Progress', 'Tabs', 'InventoryTab', 'LogTab',
    'TileVervallen', 'TileKritiek', 'TileWaarschuwing', 'TileOK', 'TileTotaal',
    'SearchBox', 'ReloadButton', 'DashboardButton', 'WarningPanel', 'WarningText', 'InventoryGrid',
    'LogPathText', 'LogBox', 'LogReloadButton'
)

function ConvertTo-CPGuiRow {
    <#
    .SYNOPSIS
        Zet een item van Test-CPCertificateExpiry om naar een rij voor de tabel van het venster.
    .DESCRIPTION
        De rij bevat alleen tekst en getallen, in de vorm waarin de tabel ze toont.
        De naam is de eerste DNS-naam, anders de CN uit het onderwerp. StatusOrder
        sorteert de status van ernstig naar OK. Item is het oorspronkelijke object,
        voor de functies die erna komen.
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
        Configuration     = $Configuration
        Credential        = $Credential
        ConfigurationPath = $ConfigurationPath
        Job               = $null
        Busy              = $false
    }

    $controls.SubtitleText.Text = 'Servers: {0}' -f (@($Configuration.Servers) -join ', ')
    $controls.ReloadButton.Add_Click({ Invoke-CPGuiInventory })
    $controls.DashboardButton.Add_Click({ Invoke-CPGuiDashboard })
    $controls.SearchBox.Add_TextChanged({ $script:CPGui.View.Refresh() })
    $controls.LogReloadButton.Add_Click({ Show-CPGuiLog })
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
        Het bericht in de statusbalk.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [bool]$Busy,

        [AllowEmptyString()]
        [string]$Message = ''
    )

    $controls = $script:CPGui.Controls
    $script:CPGui.Busy = $Busy
    $controls.Progress.Visibility = if ($Busy) { 'Visible' } else { 'Collapsed' }
    $controls.ReloadButton.IsEnabled = -not $Busy
    # Het dashboard heeft een inventaris nodig.
    $controls.DashboardButton.IsEnabled = (-not $Busy) -and @($script:CPGui.Items).Count -gt 0
    $controls.StatusText.Text = $Message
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
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [scriptblock]$ScriptBlock,

        [hashtable]$Parameters = @{},

        [Parameter(Mandatory)]
        [scriptblock]$OnComplete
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
    if (-not $job -or -not $job.Handle.IsCompleted) {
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
        In stap 1 doen de taken alleen lezen (inventaris, dashboard), dus stoppen is veilig.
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
        Met een blok Discovery in de configuratie scant het eerst het netwerk, zoals
        keuze 6 van het menu. Dat gebeurt op de achtergrond.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    if ($script:CPGui.Busy -or @($script:CPGui.Items).Count -eq 0) {
        return
    }
    $scan = [bool]$script:CPGui.Configuration.Discovery
    $message = if ($scan) { 'Netwerk scannen en dashboard bijwerken ...' } else { 'Dashboard bijwerken ...' }
    Show-CPGuiStatus -Busy $true -Message $message
    Invoke-CPGuiJob -ScriptBlock {
        param([object[]]$Items, [System.Management.Automation.PSCredential]$Credential, [string]$ConfigurationPath, [bool]$Scan)
        $configurationParameters = @{}
        if ($ConfigurationPath) {
            $configurationParameters.ConfigurationPath = $ConfigurationPath
        }
        $dashboardParameters = @{}
        if ($Scan) {
            $dashboardParameters.Scan = @(Find-CPTlsEndpoint -Credential $Credential @configurationParameters)
        }
        $Items | Export-CPDashboard @configurationParameters @dashboardParameters | Select-Object -Last 1
    } -Parameters @{
        Items             = $script:CPGui.Items
        Credential        = $script:CPGui.Credential
        ConfigurationPath = $script:CPGui.ConfigurationPath
        Scan              = $scan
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
