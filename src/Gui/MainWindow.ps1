# The main window: loads MainWindow.xaml, sets the texts, wires the controls and shows the window.
# Window state lives in script variables: $window, $ui (named controls), $Rows, $TabItems, $Issues.

function Initialize-MainWindow {
    <#
    .SYNOPSIS
    Loads the WPF assemblies and MainWindow.xaml, and collects the named controls into $script:ui.
    #>
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    [xml]$xaml = Get-Content -LiteralPath (Join-Path $GuiDir 'MainWindow.xaml') -Raw -Encoding UTF8
    $script:window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
    $script:ui = @{}
    foreach ($n in 'AdminText', 'ThemeLabel', 'ThemeSystem', 'ThemeLight', 'ThemeDark', 'LangLabel', 'LangBox', 'SearchLabel',
                   'SearchBox', 'Tabs', 'PendingText', 'ApplyBtn', 'ResetBtn', 'ExplorerBtn', 'BackupBtn', 'ReportBtn',
                   'ShortcutBtn', 'ElevateBtn', 'BugBtn', 'IdeaBtn', 'SupportBtn', 'WinText', 'LogBox') {
        $script:ui[$n] = $script:window.FindName($n)
    }
    $script:Rows = New-Object System.Collections.ArrayList
    $script:TabItems = [ordered]@{}
    $script:Issues = @{}
    if (Test-Path -LiteralPath $IconFile) {
        try { $script:window.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([Uri]$IconFile) } catch { }
    }
}

function Write-Log([string]$Text) {
    <#
    .SYNOPSIS
    Writes a line to the log file and to the log box at the bottom of the window.
    #>
    Write-FileLog $Text
    $ui.LogBox.AppendText(("{0:HH:mm:ss}  {1}`r`n" -f (Get-Date), $Text))
    $ui.LogBox.ScrollToEnd()
}

function Set-UiTexts {
    <#
    .SYNOPSIS
    Sets the texts of the fixed part of the window (labels, buttons, tooltips) from the current language.
    #>
    $ui.LangLabel.Text = T 'ui.language'
    $ui.ThemeLabel.Text = T 'ui.theme'
    $ui.ThemeSystem.Content = T 'ui.themeSystem'
    $ui.ThemeLight.Content = T 'ui.themeLight'
    $ui.ThemeDark.Content = T 'ui.themeDark'
    $ui.SearchLabel.Text = T 'ui.search'
    $ui.ElevateBtn.Content = T 'ui.elevate'
    $ui.ElevateBtn.Visibility = if ($isAdmin) { 'Collapsed' } else { 'Visible' }
    $ui.AdminText.Text = if ($isAdmin) { T 'ui.adminYes' } else { T 'ui.adminNo' }
    $ui.WinText.Text = if ($script:WinInfo.Supported) { T 'ui.windows' $script:WinInfo.Text } else { T 'ui.windowsUntested' $script:WinInfo.Text }
    $ui.ApplyBtn.Content = T 'ui.apply'
    $ui.ResetBtn.Content = T 'ui.reset'
    $ui.ExplorerBtn.Content = T 'ui.restartExplorer'
    $ui.ReportBtn.Content = T 'ui.report'
    $ui.ReportBtn.ToolTip = T 'ui.reportTip'
    $ui.BackupBtn.Content = T 'ui.backup'
    $ui.BackupBtn.ToolTip = T 'ui.backupTip'
    $ui.ShortcutBtn.Content = T 'ui.shortcuts'
    $ui.ShortcutBtn.ToolTip = T 'ui.shortcutsTip'
    $ui.BugBtn.Content = T 'ui.reportBug'
    $ui.IdeaBtn.Content = T 'ui.suggest'
    $ui.SupportBtn.Content = T 'ui.support'
    $ui.BugBtn.ToolTip = T 'ui.reportBugTip'
    $ui.IdeaBtn.ToolTip = T 'ui.suggestTip'
    $support = Get-SupportLinks
    $ui.SupportBtn.ToolTip = if ($support.Count) { T 'ui.supportTip' (($support | ForEach-Object Key) -join ', ') } else { T 'ui.comingSoon' }
}

function Resize-ToFitTabs {
    <#
    .SYNOPSIS
    Makes the window tall enough for the longest tab, so no tab needs scrolling (but not taller than the work area).
    #>
    $keep = $ui.Tabs.SelectedIndex
    $need = 0
    foreach ($tab in $ui.Tabs.Items) {
        $ui.Tabs.SelectedItem = $tab
        $window.UpdateLayout()
        $sv = $tab.Content
        $need = [Math]::Max($need, $sv.ExtentHeight - $sv.ViewportHeight)
    }
    $ui.Tabs.SelectedIndex = $keep
    if ($need -gt 0) {
        $work = [Windows.SystemParameters]::WorkArea
        $window.Height = [Math]::Min($window.ActualHeight + [Math]::Ceiling($need) + 2, $work.Height)
        $window.Top = $work.Top + [Math]::Max(0, ($work.Height - $window.Height) / 2)
        $window.UpdateLayout()
    }
}

function Initialize-LanguageList {
    <#
    .SYNOPSIS
    Fills the language list from lang\*.json (a new file appears in the list by itself) and handles a change.
    .DESCRIPTION
    Changing the language saves the choice, re-translates the window and rebuilds the tabs,
    keeping check boxes that were changed but not applied yet.
    #>
    foreach ($entry in (Get-Languages).GetEnumerator()) {
        $item = New-Object Windows.Controls.ComboBoxItem
        $item.Content = $entry.Value; $item.Tag = $entry.Key
        [void]$ui.LangBox.Items.Add($item)
        if ($entry.Key -eq $script:L.Code) { $ui.LangBox.SelectedItem = $item }
    }
    $ui.LangBox.Add_SelectionChanged({
        $code = $ui.LangBox.SelectedItem.Tag
        if (-not $code -or $code -eq $script:L.Code) { return }
        Set-Language $code
        $script:Settings.Language = $code
        Save-Settings
        Set-UiTexts
        $pending = Get-PendingSelection
        Build-List
        Restore-PendingSelection $pending
        Resize-ToFitTabs
        Write-Log (T 'log.languageChanged' $script:L.Name)
    })
}

function Register-WindowEvents {
    <#
    .SYNOPSIS
    Connects the search box and the buttons to their actions.
    #>
    $ui.SearchBox.Add_TextChanged({ Apply-Filter })
    $ui.ResetBtn.Add_Click({ $script:Issues = @{}; Build-List; Write-Log (T 'log.reread') })
    $ui.ApplyBtn.Add_Click({ Invoke-ApplyChanges })
    $ui.ExplorerBtn.Add_Click({ Restart-Explorer; Write-Log (T 'log.explorerRestarted') })
    $ui.BackupBtn.Add_Click({
        $dir = Split-Path -Parent $BackupFile
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
        Start-Process explorer.exe $dir
    })
    $ui.ReportBtn.Add_Click({ Invoke-WindowReport })
    $ui.ShortcutBtn.Add_Click({ New-AppShortcuts })
    $ui.ElevateBtn.Add_Click({ Invoke-Elevate })
    $ui.BugBtn.Add_Click({ Open-BugReport })
    $ui.IdeaBtn.Add_Click({ Open-IdeaForm })
    Initialize-SupportMenu
    $ui.SupportBtn.Add_Click({ Open-SupportPage })
    $window.Add_Loaded({ Resize-ToFitTabs })
}

function Register-Snapshot([string]$Path, [int]$TabIndex) {
    <#
    .SYNOPSIS
    Snapshot mode (-Snapshot): after the window is drawn, prints the scroll height of every tab, saves a PNG of the
    chosen tab and closes the window. Used for the screenshots in the documentation.
    #>
    $script:SnapshotPath = $Path; $script:SnapshotTab = $TabIndex
    $window.Add_ContentRendered({
        # Ignore the mouse: a cursor that happens to be over a button would leave its hover highlight in the picture
        $window.Content.IsHitTestVisible = $false
        [Windows.Input.Mouse]::Synchronize()
        $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
        foreach ($tab in $ui.Tabs.Items) {
            $ui.Tabs.SelectedItem = $tab; $window.UpdateLayout()
            Write-Host ('{0}: scroll {1} px' -f $tab.Header, [Math]::Max(0, [int]($tab.Content.ExtentHeight - $tab.Content.ViewportHeight)))
        }
        $ui.Tabs.SelectedIndex = $script:SnapshotTab; $window.UpdateLayout()
        Write-Host ('Window: {0} x {1}' -f $window.ActualWidth, $window.ActualHeight)
        $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$window.Content.ActualWidth), ([int]$window.Content.ActualHeight), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
        $rtb.Render($window.Content)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
        $fs = [IO.File]::Create($script:SnapshotPath); $enc.Save($fs); $fs.Close()
        $window.Close()
    })
}

function Show-MainWindow {
    <#
    .SYNOPSIS
    Builds the main window and runs it until it is closed.
    #>
    Hide-OwnConsole
    Initialize-MainWindow
    Set-UiTexts
    Initialize-Theme
    Initialize-LanguageList
    Register-WindowEvents
    if ($Snapshot) { Register-Snapshot $Snapshot $SnapshotTab }
    Start-FileLog (T 'mode.window')
    Build-List
    # Snapshots go into the documentation: no local paths in them
    if ($Snapshot) { Write-Log (T 'log.loadedShort' $tweaks.Count $apps.Count) }
    else { Write-Log (T 'log.loaded' $tweaks.Count $apps.Count $BackupFile $LogDir) }
    Write-Log (T 'log.supportedCount' $script:WinInfo.Text @($tweaks | Where-Object { Test-ItemSupported $_ }).Count $tweaks.Count)
    if (-not $script:WinInfo.Supported) {
        Write-Log (T 'log.windowsUntested' $script:WinInfo.Text)
        # Warn once the window is up (not in snapshots for the documentation)
        if (-not $Snapshot) {
            $window.Add_ContentRendered({ [void][Windows.MessageBox]::Show($window, (T 'log.windowsUntested' $script:WinInfo.Text), 'LMTweaker', 'OK', 'Warning') })
        }
    }
    [void]$window.ShowDialog()
}
