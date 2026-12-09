# What the window's buttons do: apply changes, collect a report, create shortcuts, restart elevated.

function Invoke-ApplyChanges {
    <#
    .SYNOPSIS
    Applies every changed row (tweaks and apps), verifies the result and reports it.
    .DESCRIPTION
    1. Asks for confirmation if apps will be removed or risky tweaks applied, and for the data of tweaks with Input
       (cancel = the item is skipped).
    2. Applies / undoes tweaks, removes / restores apps; an error marks the row as failed.
    3. Broadcasts WM_SETTINGCHANGE, then re-reads the actual state of every changed row (reconciliation).
    4. Rebuilds the list, writes the summary, shows the failures and offers an Explorer restart if needed.
    Apps whose installation was started in the Store/winget are counted as waiting, not as failed.
    #>
    $changed = @($Rows | Where-Object { $_.CheckBox.IsChecked -ne $_.Applied })
    $toRemove = @($changed | Where-Object { $_.Kind -eq 'app' -and -not $_.CheckBox.IsChecked })
    if ($toRemove.Count) {
        $list = ($toRemove | ForEach-Object { '  • ' + (Get-AppName $_.Item.App) }) -join "`n"
        $answer = [Windows.MessageBox]::Show($window, (T 'msg.confirmRemove' $list), 'LMTweaker', 'YesNo', 'Warning')
        if ($answer -ne 'Yes') { Write-Log (T 'log.removeCancelled'); return }
    }
    $risky = @($changed | Where-Object { $_.Kind -ne 'app' -and $_.CheckBox.IsChecked -and $_.Item.Risky })
    if ($risky.Count) {
        $list = ($risky | ForEach-Object { '  • ' + (Get-TweakName $_.Item) + ' — ' + (Get-TweakDescription $_.Item) }) -join "`n"
        $answer = [Windows.MessageBox]::Show($window, (T 'msg.confirmRisky' $list), 'LMTweaker', 'YesNo', 'Warning')
        if ($answer -ne 'Yes') { Write-Log (T 'log.riskyCancelled'); return }
    }
    $inputs = @{}
    foreach ($r in @($changed | Where-Object { $_.Kind -ne 'app' -and $_.CheckBox.IsChecked -and $_.Item.Input })) {
        $data = Request-TweakInput $r.Item
        if ($null -eq $data) {
            Write-Log (T 'log.inputCancelled' (Get-TweakName $r.Item))
            $r.CheckBox.IsChecked = $r.Applied
            $changed = @($changed | Where-Object { $_ -ne $r })
            continue
        }
        $inputs[$r.Key] = $data
    }
    if (-not $changed.Count) { return }
    $needExplorer = $false
    $script:Issues = @{}
    $waiting = @{}
    foreach ($r in $changed) {
        try {
            if ($r.Kind -eq 'app') {
                $a = $r.Item.App
                $name = Get-AppName $a
                if ($r.CheckBox.IsChecked) {
                    Write-Log (T 'log.restoring' $name $a.Name)
                    $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
                    $res = Restore-BuiltinApp $a
                    Write-Log (T 'log.restored' $res.Text $name)
                    if ($res.Waiting) { $waiting[$r.Key] = $true }
                } else {
                    Write-Log (T 'log.removing' $name $a.Name)
                    $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
                    Remove-BuiltinApp $a $r.Item.Package
                    Write-Log (T 'log.removed' $name)
                }
                continue
            }
            $name = Get-TweakName $r.Item
            if ($r.CheckBox.IsChecked) {
                Write-FileLog (T 'log.applying' $r.Item.Id $name)
                if ($r.Item.Action) {
                    # A cleanup can take minutes: say so before the window stops responding
                    Write-Log (T 'log.running' $name)
                    $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
                }
                $freed = Invoke-TweakApply $r.Item $inputs[$r.Key]
                if ($r.Item.Action) {
                    Write-Log $(if ($null -ne $freed) { T 'log.cleaned' $name (Format-Size $freed) } else { T 'log.done' $name })
                    if ($script:ActionNote) { Write-Log $script:ActionNote }
                }
                else { Write-Log (T 'log.applied' $name) }
            } else {
                Write-FileLog (T 'log.reverting' $r.Item.Id $name)
                $how = Invoke-TweakRevert $r.Item
                Write-Log (T 'log.reverted' $how $name)
            }
            $warn = Invoke-LiveRefresh $r.Item
            if ($warn) { Write-Log (T 'log.liveWarning' $warn) }
            if ($r.Item.Explorer) { $needExplorer = $true }
        } catch {
            $script:Issues[$r.Key] = $_.Exception.Message
            Write-Log (T 'log.itemError' $r.Name $_.Exception.Message)
        }
    }
    Send-SettingChange

    # Reconciliation: intended state against the actual state, read again
    $installed = Get-InstalledApps
    foreach ($r in $changed) {
        if ($script:Issues.ContainsKey($r.Key) -or $waiting.ContainsKey($r.Key)) { continue }
        if ($r.Kind -ne 'app' -and $r.Item.Action) { continue }   # a one-time action has no state to compare
        $want = [bool]$r.CheckBox.IsChecked
        $actual = if ($r.Kind -eq 'app') { $installed.ContainsKey($r.Item.App.Name) } else { Test-TweakApplied $r.Item }
        if ($actual -ne $want) {
            $script:Issues[$r.Key] = if ($want) { T 'err.verifyApply' } else { T 'err.verifyRevert' }
            Write-Log (T 'log.notApplied' $r.Name $script:Issues[$r.Key])
        }
    }

    Build-List
    Update-Theme

    $total = $changed.Count; $failed = $script:Issues.Count; $pending = $waiting.Count
    $summary = T 'log.summary' ($total - $failed - $pending) $total
    if ($failed)  { $summary += T 'log.summaryFailed' $failed }
    if ($pending) { $summary += T 'log.summaryWaiting' $pending }
    Write-Log $summary
    if ($failed) {
        $names = ($changed | Where-Object { $script:Issues.ContainsKey($_.Key) } | ForEach-Object {
            $label = if ($_.Kind -eq 'app') { Get-AppName $_.Item.App } else { Get-TweakName $_.Item }
            "  • $label — $($script:Issues[$_.Key])"
        }) -join "`n"
        [void][Windows.MessageBox]::Show($window, (T 'msg.failed' $summary $names), 'LMTweaker', 'OK', 'Warning')
    }
    if ($needExplorer) {
        $answer = [Windows.MessageBox]::Show($window, (T 'msg.restartExplorer'), 'LMTweaker', 'YesNo', 'Question')
        if ($answer -eq 'Yes') { Restart-Explorer; Write-Log (T 'log.explorerRestarted') }
    }
}

function Invoke-WindowReport {
    <#
    .SYNOPSIS
    Collects the diagnostic report from the window (busy cursor, button disabled) and shows the zip in File Explorer.
    #>
    Write-Log (T 'report.collecting')
    $window.Cursor = [Windows.Input.Cursors]::Wait
    $ui.ReportBtn.IsEnabled = $false
    $window.Dispatcher.Invoke([Action]{ }, 'Background')   # let the window repaint
    try {
        $zip = New-DiagReport
        Write-Log (T 'report.done' $zip)
        Start-Process explorer.exe "/select,`"$zip`""
    } catch {
        Write-Log (T 'report.failed' $_.Exception.Message)
    } finally {
        $window.Cursor = $null
        $ui.ReportBtn.IsEnabled = $true
    }
}

function Get-SystemSummary {
    <#
    .SYNOPSIS
    Returns a few lines about Windows and LMTweaker for a bug report: edition, version, build, language, rights.
    #>
    $nt = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $caption = try { (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).Caption } catch { $nt.ProductName }
    @(
        "Windows: $caption $($nt.DisplayVersion), build $($nt.CurrentBuild).$($nt.UBR)"
        "Display language: $((Get-UICulture).Name), LMTweaker language: $($script:L.Code)"
        "Administrator: $(if ($isAdmin) { 'yes' } else { 'no' })"
        "PowerShell: $($PSVersionTable.PSVersion)"
    ) -join "`n"
}

function Open-Link([string]$Url) {
    <#
    .SYNOPSIS
    Opens a web address in the default browser; a failure is logged.
    #>
    try { Start-Process $Url } catch { Write-Log (T 'log.linkFailed' $Url $_.Exception.Message) }
}

function Open-BugReport {
    <#
    .SYNOPSIS
    Opens a new bug report on GitHub with the System field already filled in, and reminds about the report zip.
    #>
    $q = [Uri]::EscapeDataString((Get-SystemSummary))
    Open-Link "$ProjectUrl/issues/new?template=bug_report.yml&environment=$q"
    Write-Log (T 'log.bugOpened')
}

function Open-IdeaForm {
    <#
    .SYNOPSIS
    Opens a new improvement suggestion on GitHub.
    #>
    Open-Link "$ProjectUrl/issues/new?template=feature_request.yml"
}

function Get-SupportLinks {
    <#
    .SYNOPSIS
    Returns the ways to support the author that have an address ($SupportLinks without the empty entries).
    #>
    @($SupportLinks.GetEnumerator() | Where-Object { $_.Value })
}

function Initialize-SupportMenu {
    <#
    .SYNOPSIS
    With several ways to support the author, gives the support button a menu with one item per way.
    .DESCRIPTION
    The menu is attached as the button's ContextMenu, so it takes the window theme (styles in MainWindow.xaml).
    #>
    $links = Get-SupportLinks
    if ($links.Count -lt 2) { return }
    $menu = New-Object Windows.Controls.ContextMenu
    $menu.Placement = 'Bottom'
    foreach ($link in $links) {
        $item = New-Object Windows.Controls.MenuItem
        $item.Header = $link.Key; $item.Tag = $link.Value
        $item.Add_Click({ param($sender) Open-Link $sender.Tag })
        [void]$menu.Items.Add($item)
    }
    $ui.SupportBtn.ContextMenu = $menu
}

function Open-SupportPage {
    <#
    .SYNOPSIS
    Support button: opens the only support page, or the menu when there are several, or does nothing when there are none.
    #>
    $links = Get-SupportLinks
    if ($links.Count -eq 1) { Open-Link $links[0].Value }
    elseif ($ui.SupportBtn.ContextMenu) {
        $ui.SupportBtn.ContextMenu.PlacementTarget = $ui.SupportBtn
        $ui.SupportBtn.ContextMenu.IsOpen = $true
    }
}

function New-AppShortcut([string]$LinkPath) {
    <#
    .SYNOPSIS
    Creates a .lnk that starts the program through conhost --headless (no console window) with the program icon.
    #>
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut($LinkPath)
    $lnk.TargetPath = Join-Path $env:SystemRoot 'System32\conhost.exe'
    $lnk.Arguments = "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File `"$ScriptPath`""
    $lnk.WorkingDirectory = $ScriptDir
    $lnk.Description = T 'ui.shortcutDescription'
    if (Test-Path -LiteralPath $IconFile) { $lnk.IconLocation = "$IconFile,0" }
    $lnk.Save()
}

function New-AppShortcuts {
    <#
    .SYNOPSIS
    Creates the program shortcuts on the desktop and in the Start menu and logs the result.
    #>
    try {
        $desktop = Join-Path ([Environment]::GetFolderPath('Desktop')) 'LMTweaker.lnk'
        $start = Join-Path ([Environment]::GetFolderPath('Programs')) 'LMTweaker.lnk'
        New-AppShortcut $desktop
        New-AppShortcut $start
        Write-Log (T 'log.shortcuts' $desktop $start)
    } catch { Write-Log (T 'log.shortcutsFailed' $_.Exception.Message) }
}

function Start-Self([switch]$Elevated) {
    <#
    .SYNOPSIS
    Starts the program again without a console window (conhost --headless), keeping the current language.
    .PARAMETER Elevated
    Ask for administrator rights (UAC prompt).
    #>
    $psArgs = "powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File `"$ScriptPath`" -Lang $($script:L.Code)"
    $p = @{ FilePath = 'conhost.exe'; ArgumentList = "--headless $psArgs" }
    if ($Elevated) { $p.Verb = 'RunAs' }
    Start-Process @p
}

function Invoke-Elevate {
    <#
    .SYNOPSIS
    Restarts the program as administrator and closes this window; a declined UAC prompt is only logged.
    #>
    try {
        Start-Self -Elevated
        $window.Close()
    } catch { Write-Log (T 'log.elevateCancelled') }
}
