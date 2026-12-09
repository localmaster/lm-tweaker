# Tabs with tweaks and apps: rows with check boxes, highlighting of pending changes and failures, search.
# State: $script:Rows (all rows), $script:TabItems (tab Id -> TabItem), $script:Issues ("kind:id" -> why it failed).

function Update-Pending {
    <#
    .SYNOPSIS
    Refreshes the pending-changes counter, the Apply button and the row highlighting.
    .DESCRIPTION
    Yellow: the check box differs from the actual state. Red: the last Apply failed for this row.
    #>
    $n = @($Rows | Where-Object { $_.CheckBox.IsChecked -ne $_.Applied }).Count
    $ui.PendingText.Text = if ($n) { T 'ui.pending' $n }
                           elseif ($script:Issues.Count) { T 'ui.pendingFailed' $script:Issues.Count }
                           else { T 'ui.noChanges' }
    $ui.ApplyBtn.IsEnabled = $n -gt 0
    foreach ($r in $Rows) {
        if ($r.CheckBox.IsChecked -ne $r.Applied) {
            $r.Container.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PendingBrush')
        } elseif ($script:Issues.ContainsKey($r.Key)) {
            $r.Container.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'FailBrush')
        } else {
            $r.Container.ClearValue([Windows.Controls.Border]::BackgroundProperty)
        }
    }
}

function New-TabPanel([string]$Category) {
    <#
    .SYNOPSIS
    Adds a tab with a scrollable panel for the rows and returns the panel.
    .PARAMETER Category
    Tab Id; the header is its localized name.
    #>
    $panel = New-Object Windows.Controls.StackPanel
    $panel.Margin = '12,10,12,12'
    $scroll = New-Object Windows.Controls.ScrollViewer
    $scroll.VerticalScrollBarVisibility = 'Auto'
    $scroll.Content = $panel
    $tab = New-Object Windows.Controls.TabItem
    $tab.Header = Get-CategoryName $Category
    $tab.Content = $scroll
    [void]$ui.Tabs.Items.Add($tab)
    $script:TabItems[$Category] = $tab
    $panel
}

function Add-Row($Panel, [string]$Category, [string]$Kind, $Item, [string]$Id, [string]$Title, [string]$Description,
                 [string]$ToolTip, [bool]$Applied, [bool]$Enabled, [string]$Note) {
    <#
    .SYNOPSIS
    Adds one row (check box, title, description, failure reason) to a tab panel and registers it in $Rows.
    .PARAMETER Kind
    'tweak' or 'app'.
    .PARAMETER Item
    The tweak, or @{ App; Package } for an app.
    .PARAMETER Applied
    Actual state: tweak applied / app installed.
    .PARAMETER Enabled
    False for tweaks that need elevation in a non-elevated window, tweaks not for this Windows and system apps.
    .PARAMETER Note
    An extra line under the description (for example: not for this Windows version).
    #>
    $cb = New-Object Windows.Controls.CheckBox
    $cb.IsChecked = $Applied
    $cb.IsEnabled = $Enabled

    $sp = New-Object Windows.Controls.StackPanel
    $titleBlock = New-Object Windows.Controls.TextBlock
    $titleBlock.Text = $Title; $titleBlock.FontWeight = 'SemiBold'; $titleBlock.TextWrapping = 'Wrap'
    $desc = New-Object Windows.Controls.TextBlock
    $desc.Text = $Description; $desc.TextWrapping = 'Wrap'; $desc.Margin = '0,2,0,0'
    $desc.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'SubFgBrush')
    [void]$sp.Children.Add($titleBlock); [void]$sp.Children.Add($desc)
    if ($Note) {
        $noteBlock = New-Object Windows.Controls.TextBlock
        $noteBlock.Text = $Note; $noteBlock.TextWrapping = 'Wrap'; $noteBlock.Margin = '0,2,0,0'; $noteBlock.FontStyle = 'Italic'
        $noteBlock.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'SubFgBrush')
        [void]$sp.Children.Add($noteBlock)
    }
    $key = "${Kind}:$Id"
    if ($script:Issues.ContainsKey($key)) {
        $warn = New-Object Windows.Controls.TextBlock
        $warn.Text = T 'ui.rowFailed' $script:Issues[$key]
        $warn.TextWrapping = 'Wrap'; $warn.Margin = '0,3,0,0'; $warn.FontWeight = 'SemiBold'
        $warn.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'FailFgBrush')
        [void]$sp.Children.Add($warn)
    }
    $cb.Content = $sp
    if ($ToolTip) { $cb.ToolTip = $ToolTip }

    $border = New-Object Windows.Controls.Border
    $border.Padding = '8,7'; $border.CornerRadius = 4; $border.Margin = '0,0,0,2'; $border.Child = $cb
    [void]$Panel.Children.Add($border)

    $cb.Add_Checked({ Update-Pending }); $cb.Add_Unchecked({ Update-Pending })
    [Windows.Automation.AutomationProperties]::SetName($cb, $Title)
    [void]$Rows.Add(@{
        Key = $key; Kind = $Kind; Item = $Item; Id = $Id; Name = $Title; Description = $Description
        CheckBox = $cb; Applied = $Applied; Container = $border; Group = $Category
    })
}

function Build-List {
    <#
    .SYNOPSIS
    Rebuilds all tabs from the tweaks and apps, reading their actual state again; keeps the selected tab.
    #>
    $selected = $ui.Tabs.SelectedIndex
    $ui.Tabs.Items.Clear()
    $Rows.Clear(); $script:TabItems.Clear()

    foreach ($cat in ($tweaks | ForEach-Object Category | Select-Object -Unique)) {
        $panel = New-TabPanel $cat
        if ($tweaks | Where-Object { $_.Category -eq $cat -and $_.Risky }) {
            # A tab of risky tweaks starts with a warning
            $hint = New-Object Windows.Controls.TextBlock
            $hint.Text = '⚠ ' + (T 'ui.riskyHint')
            $hint.TextWrapping = 'Wrap'; $hint.Margin = '8,0,8,8'; $hint.FontWeight = 'SemiBold'
            $hint.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'FailFgBrush')
            [void]$panel.Children.Add($hint)
        }
        foreach ($t in ($tweaks | Where-Object Category -eq $cat)) {
            $needsAdmin = Test-NeedsAdmin $t
            $title = (Get-TweakName $t) + $(if ($t.Action) { '   🧹 ' + (T 'ui.badgeAction') } else { '' }) + $(if ($t.Risky) { '   ⚠ ' + (T 'ui.badgeRisky') } else { '' }) + $(if ($needsAdmin) { '   🛡 ' + (T 'ui.badgeAdmin') } else { '' }) + $(if ($t.Explorer) { '   ↻ ' + (T 'ui.badgeExplorer') } else { '' })
            $tip = if ($t.Commands) { T 'ui.tipCommand' $t.Commands.Apply } else { (($t.Entries | ForEach-Object { '{0} = {1}' -f (Get-RegLabel $_.Path $_.Name), $_.On }) -join "`n") }
            # Not for this Windows: disabled, unless it is applied (left from an older Windows) — then it can be undone
            $fits = Test-ItemSupported $t
            $applied = Test-TweakApplied $t
            $note = if (-not $fits) { T 'ui.notForThisWindows' (Get-SupportText $t) }
                    elseif ($t.Action -and $t.Commands.Measure) {
                        # A cleanup shows how much it would free now
                        try { T 'ui.actionSize' (Format-Size ([long](Invoke-TweakScript $t.Commands.Measure))) } catch { '' }
                    } else { '' }
            Add-Row $panel $cat 'tweak' $t $t.Id $title (Get-TweakDescription $t) $tip $applied (((-not $needsAdmin) -or $isAdmin) -and ($fits -or $applied)) $note
        }
    }

    if ($apps.Count) {
        $installed = Get-InstalledApps
        $backup = Read-Backup
        foreach ($cat in ($apps | ForEach-Object Category | Select-Object -Unique)) {
            $panel = New-TabPanel $cat
            $hint = New-Object Windows.Controls.TextBlock
            $hint.Text = T 'ui.appsHint'
            $hint.TextWrapping = 'Wrap'; $hint.Margin = '8,0,8,8'; $hint.FontStyle = 'Italic'
            $hint.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'SubFgBrush')
            [void]$panel.Children.Add($hint)
            foreach ($a in ($apps | Where-Object Category -eq $cat)) {
                $p = $installed[$a.Name]
                $state = if ($p) { '   ' + (T 'ui.appVersion' $p.Version) }
                         elseif ($backup.ContainsKey("app:$($a.Name)")) { '   ' + (T 'ui.appRemovedBackup') }
                         else { '   ' + (T 'ui.appNotInstalled') }
                $removable = (-not $p) -or (-not $p.NonRemovable)
                $title = (Get-AppName $a) + $state + $(if (-not $removable) { '   ' + (T 'ui.appSystem') } else { '' })
                Add-Row $panel $cat 'app' @{ App = $a; Package = $p } $a.Name $title (Get-AppDescription $a) $a.Name ([bool]$p) $removable
            }
        }
    }

    $ui.Tabs.SelectedIndex = if ($selected -ge 0 -and $selected -lt $ui.Tabs.Items.Count) { $selected } else { 0 }
    Apply-Filter
    Update-Pending
}

function Apply-Filter {
    <#
    .SYNOPSIS
    Applies the search text to all tabs: hides rows and tabs without matches, shows match counts and ⚠ failure counts.
    #>
    $q = $ui.SearchBox.Text.Trim()
    foreach ($cat in $script:TabItems.Keys) {
        $catRows = @($Rows | Where-Object { $_.Group -eq $cat })
        $visible = 0
        foreach ($r in $catRows) {
            $match = (-not $q) -or ($r.Name -like "*$q*") -or ($r.Description -like "*$q*") -or ($r.Id -like "*$q*")
            $r.Container.Visibility = if ($match) { 'Visible' } else { 'Collapsed' }
            if ($match) { $visible++ }
        }
        $tab = $script:TabItems[$cat]
        $name = Get-CategoryName $cat
        $failed = @($catRows | Where-Object { $script:Issues.ContainsKey($_.Key) }).Count
        $tab.Header = $(if ($q) { "$name ($visible)" } else { $name }) + $(if ($failed) { " ⚠$failed" } else { '' })
        $tab.Visibility = if ($visible) { 'Visible' } else { 'Collapsed' }
    }
    $current = $ui.Tabs.SelectedItem
    if (-not $current -or $current.Visibility -ne 'Visible') {
        $first = @($script:TabItems.Values | Where-Object { $_.Visibility -eq 'Visible' }) | Select-Object -First 1
        if ($first) { $first.IsSelected = $true }
    }
}

function Get-PendingSelection {
    <#
    .SYNOPSIS
    Remembers check boxes changed but not applied yet.
    .OUTPUTS
    [hashtable] row key -> wanted check state.
    #>
    $pending = @{}
    foreach ($r in $Rows) { if ($r.CheckBox.IsChecked -ne $r.Applied) { $pending[$r.Key] = $r.CheckBox.IsChecked } }
    $pending
}

function Restore-PendingSelection([hashtable]$Pending) {
    <#
    .SYNOPSIS
    Puts remembered check states back after the list was rebuilt (for example, after a language change).
    #>
    foreach ($r in $Rows) { if ($Pending.ContainsKey($r.Key)) { $r.CheckBox.IsChecked = $Pending[$r.Key] } }
    Update-Pending
}
