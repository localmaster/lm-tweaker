# Command-line mode: -List, -Apply, -Revert, -ListApps, -RemoveApp, -RestoreApp, -Report.
# Reads the parameters of LMTweaker.ps1 ($List, $Apply, ...) and $tweaks, $apps, $isAdmin.

function Test-CliMode {
    <#
    .SYNOPSIS
    True if any command-line action was requested (then no window is shown).
    #>
    [bool]($List -or $Apply -or $Revert -or $ListApps -or $RemoveApp -or $RestoreApp -or $Report)
}

function Out-Log([string]$Text) {
    <#
    .SYNOPSIS
    Writes a line to the log and returns it to the pipeline (console output).
    #>
    Write-FileLog $Text
    $Text
}

function Invoke-Logged([string]$Title, [scriptblock]$Action) {
    <#
    .SYNOPSIS
    Runs one command-line action: logs the title, runs the action, logs and rethrows an error.
    .OUTPUTS
    Whatever the action returns.
    #>
    Write-FileLog $Title
    try { & $Action } catch { Write-FileLog (T 'log.error' $_.Exception.Message); throw }
}

function Read-TweakInput($Tweak) {
    <#
    .SYNOPSIS
    Asks in the console for what a tweak with Input needs (for now: account and password for automatic sign-in).
    .OUTPUTS
    The data for Invoke-TweakApply. A wrong password stops the run before any change.
    #>
    if ($Tweak.Input -ne 'logon') { throw (T 'err.inputUnknown' $Tweak.Input) }
    $default = Get-AutoLogonDefaultName
    $name = Read-Host (T 'cli.logonUser' $default)
    if (-not $name) { $name = $default }
    $logon = Split-LogonName $name
    $logon | Add-Member -NotePropertyName Password -NotePropertyValue (Read-Host (T 'cli.logonPassword') -AsSecureString)
    $problem = Test-AutoLogonCredential $logon
    if ($problem) { throw (T 'err.logonCheck' $problem) }
    $logon
}

function Invoke-Cli {
    <#
    .SYNOPSIS
    Performs the requested command-line actions and writes the results to the console and the log.
    .DESCRIPTION
    Unknown Ids, unknown apps and tweaks that need elevation in a non-elevated console stop the run before any change.
    #>
    if ($Apply -or $Revert -or $RemoveApp -or $RestoreApp) {
        Start-FileLog (T 'mode.cli' ((@(
            $(if ($Apply) { "-Apply $($Apply -join ',')" }), $(if ($Revert) { "-Revert $($Revert -join ',')" }),
            $(if ($RemoveApp) { "-RemoveApp $($RemoveApp -join ',')" }), $(if ($RestoreApp) { "-RestoreApp $($RestoreApp -join ',')" })
        ) | Where-Object { $_ }) -join ' '))
    }

    if ($Report) {
        Start-FileLog (T 'mode.cli' '-Report')
        T 'report.collecting'
        New-DiagReport
        return
    }

    if ($ListApps -or $RemoveApp -or $RestoreApp) {
        $installed = Get-InstalledApps
        $byName = @{}; foreach ($a in $apps) { $byName[$a.Name] = $a }
        foreach ($n in @($RemoveApp) + @($RestoreApp) | Where-Object { $_ }) {
            if (-not $byName.ContainsKey($n)) { throw (T 'err.noApp' $n) }
        }
        foreach ($n in $RemoveApp) {
            if (-not $n) { continue }
            if (-not $installed.ContainsKey($n)) { Out-Log (T 'cli.notInstalled' $n); continue }
            Invoke-Logged (T 'log.appRemoving' $n) { Remove-BuiltinApp $byName[$n] $installed[$n] }
            Out-Log (T 'cli.removed' $n)
        }
        foreach ($n in $RestoreApp) {
            if (-not $n) { continue }
            $res = Invoke-Logged (T 'log.appRestoring' $n) { Restore-BuiltinApp $byName[$n] }
            Out-Log (T 'cli.restored' $res.Text $n)
        }
        if ($ListApps) { Get-AppListText }
        return
    }

    $byId = @{}; foreach ($t in $tweaks) { $byId[$t.Id] = $t }
    foreach ($id in @($Apply) + @($Revert) | Where-Object { $_ }) {
        if (-not $byId.ContainsKey($id)) { throw (T 'err.noTweak' $id) }
        if ((Test-NeedsAdmin $byId[$id]) -and -not $isAdmin) { throw (T 'err.needsAdmin' $id) }
    }
    # A tweak that is not for this Windows stops the run before any change; undoing it is allowed (after an upgrade).
    # A risky tweak is applied only with -AcceptRisk.
    foreach ($id in $Revert | Where-Object { $_ }) {
        if ($byId[$id].Action) { throw ('{0}: {1}' -f $id, (T 'err.actionNoRevert')) }
    }
    foreach ($id in $Apply | Where-Object { $_ }) {
        if ($byId[$id].Risky -and -not $AcceptRisk) { throw (T 'err.riskyNeedsAccept' $id) }
        if (-not (Test-ItemSupported $byId[$id])) { throw ('{0}: {1}' -f $id, (T 'err.unsupported' $script:WinInfo.Text (Get-SupportText $byId[$id]))) }
    }
    foreach ($id in $Apply) {
        if (-not $id) { continue }
        $params = if ($byId[$id].Input) { Read-TweakInput $byId[$id] } else { $null }
        $freed = Invoke-Logged (T 'log.applying' $id (Get-TweakName $byId[$id])) { Invoke-TweakApply $byId[$id] $params }
        if ($byId[$id].Action -and $null -ne $freed) { Out-Log (T 'cli.cleaned' $id (Format-Size $freed)) }
        else { Out-Log (T 'cli.applied' $id) }
        if ($byId[$id].Action -and $script:ActionNote) { Out-Log $script:ActionNote }
        $warn = Invoke-LiveRefresh $byId[$id]; if ($warn) { Out-Log (T 'log.liveWarning' $warn) }
    }
    foreach ($id in $Revert) {
        if (-not $id) { continue }
        $how = Invoke-Logged (T 'log.reverting' $id (Get-TweakName $byId[$id])) { Invoke-TweakRevert $byId[$id] }
        Out-Log (T 'cli.reverted' $how $id)
        $warn = Invoke-LiveRefresh $byId[$id]; if ($warn) { Out-Log (T 'log.liveWarning' $warn) }
    }
    if ($Apply -or $Revert) { Send-SettingChange }
    if ($List) {
        T 'cli.windows' $script:WinInfo.Text $script:WinInfo.Key
        if (-not $script:WinInfo.Supported) { T 'log.windowsUntested' $script:WinInfo.Text }
        T 'log.supportedCount' $script:WinInfo.Text @($tweaks | Where-Object { Test-ItemSupported $_ }).Count $tweaks.Count
        Get-TweakListText
    }
}
