# Tweak engine: check, apply and undo a tweak.
# A tweak is either a set of registry values (Entries: Path, Name, Type, On, Off, OffRemoveKey)
# or a set of PowerShell commands (Commands: Test, Save, Apply, Restore, Revert).
# A command tweak with "Input" (for now only "logon") needs data from the user before Apply; the window or the
# command line asks for it and passes it to Apply as $Params. Such data is never logged.

function Test-NeedsAdmin($Tweak) {
    <#
    .SYNOPSIS
    True if the tweak needs administrator rights: Admin flag or any HKLM: value.
    #>
    [bool]$Tweak.Admin -or [bool]($Tweak.Entries | Where-Object { $_.Path -like 'HKLM:*' })
}

function Test-IsAdmin {
    <#
    .SYNOPSIS
    True if the current process runs elevated.
    #>
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-TweakScript([string]$Code, $State, $Params, [switch]$Log) {
    <#
    .SYNOPSIS
    Runs a command of a tweak from its tab file.
    .PARAMETER Code
    PowerShell code; it sees $State.
    .PARAMETER State
    The state saved by the tweak's Save command (for Restore).
    .PARAMETER Params
    What the user entered for a tweak with Input (for Apply). Not logged.
    .PARAMETER Log
    Write the command and a failure exit code to the log.
    .DESCRIPTION
    A non-zero exit code of an external program is treated as an error.
    #>
    if ($Log) { Write-FileLog ((T 'log.command' $Code) + $(if ($State) { "  (State = $State)" })) }
    $global:LASTEXITCODE = 0
    $result = & ([scriptblock]::Create($Code))
    if ($global:LASTEXITCODE) {
        if ($Log) { Write-FileLog (T 'log.commandExit' $global:LASTEXITCODE) }
        throw (T 'err.commandExit' $global:LASTEXITCODE)
    }
    $result
}

function Test-TweakApplied($Tweak) {
    <#
    .SYNOPSIS
    True if the tweak is in effect: its Test command returns true, or every registry value equals On.
    #>
    if ($Tweak.Commands) {
        try { return [bool](Invoke-TweakScript $Tweak.Commands.Test) } catch { return $false }
    }
    foreach ($e in $Tweak.Entries) {
        $s = Get-RegState $e.Path $e.Name
        if (-not $s.Exists) { return $false }
        if ([string]$s.Value -ne [string]$e.On) { return $false }
    }
    $true
}

function Invoke-TweakApply($Tweak, $Params) {
    <#
    .SYNOPSIS
    Applies a tweak, saving the previous state to backup.json first, and verifies the result.
    .DESCRIPTION
    Registry tweaks: every value not yet in the backup is saved, then written and read back.
    Values Windows silently refuses to store (UCPD) raise an error naming them.
    Command tweaks: Save (once), Apply, then Test must report the tweak as applied.
    .PARAMETER Params
    What the user entered for a tweak with Input; required for such a tweak.
    #>
    $backup = Read-Backup
    if ($Tweak.Commands) {
        if ($Tweak.Commands.Save -and -not $backup.ContainsKey($Tweak.Id)) {
            $state = Invoke-TweakScript $Tweak.Commands.Save
            Write-FileLog (T 'log.stateSaved' $state)
            $backup[$Tweak.Id] = @([pscustomobject]@{ State = [string]$state })
            Save-Backup $backup
        }
        if ($Tweak.Input -and $null -eq $Params) { throw (T 'err.inputRequired') }
        [void](Invoke-TweakScript $Tweak.Commands.Apply -Params $Params -Log)
        if (-not (Test-TweakApplied $Tweak)) { throw (T 'err.applyCheck') }
        return
    }
    # A tweak may have gained new values since it was last applied: top the backup up
    $saved = @()
    if ($backup.ContainsKey($Tweak.Id)) { $saved = @($backup[$Tweak.Id]) }
    $added = $false
    foreach ($e in $Tweak.Entries) {
        if ($saved | Where-Object { $_.Path -eq $e.Path -and $_.Name -eq $e.Name }) { continue }
        $s = Get-RegState $e.Path $e.Name
        $saved += [pscustomobject]@{ Path = $e.Path; Name = $e.Name; KeyExists = $s.KeyExists; Exists = $s.Exists; Value = $s.Value; Kind = $s.Kind }
        $added = $true
    }
    if ($added) { $backup[$Tweak.Id] = $saved; Save-Backup $backup }
    $blocked = @()
    foreach ($e in $Tweak.Entries) {
        try { Set-RegValue $e.Path $e.Name $e.Type $e.On }
        catch [System.UnauthorizedAccessException], [System.Security.SecurityException] { }
        # Windows can silently block individual values: read back
        $s = Get-RegState $e.Path $e.Name
        if (-not $s.Exists -or [string]$s.Value -ne [string]$e.On) { $blocked += "$($e.Path)\$($e.Name)" }
    }
    if ($blocked) { throw (T 'err.ucpd' ($blocked -join ', ')) }
}

function Invoke-TweakRevert($Tweak) {
    <#
    .SYNOPSIS
    Undoes a tweak: restores the saved state, or sets the Windows defaults if there is no backup.
    .OUTPUTS
    [string] How it was undone (localized): from backup / Windows defaults.
    #>
    $backup = Read-Backup
    if ($Tweak.Commands) {
        $saved = if ($backup.ContainsKey($Tweak.Id)) { ($backup[$Tweak.Id] | Select-Object -First 1).State } else { $null }
        if ($saved -and $Tweak.Commands.Restore) {
            [void](Invoke-TweakScript $Tweak.Commands.Restore $saved -Log)
            $how = T 'how.backup'
        } else {
            [void](Invoke-TweakScript $Tweak.Commands.Revert -Log)
            $how = T 'how.defaults'
        }
        if (Test-TweakApplied $Tweak) { throw (T 'err.revertCheck') }
        if ($backup.ContainsKey($Tweak.Id)) { $backup.Remove($Tweak.Id); Save-Backup $backup }
        return $how
    }
    if ($backup.ContainsKey($Tweak.Id)) {
        foreach ($e in $Tweak.Entries) {
            $b = $backup[$Tweak.Id] | Where-Object { $_.Path -eq $e.Path -and $_.Name -eq $e.Name } | Select-Object -First 1
            if (-not $b) {
                # Value is not in the backup — revert it to the Windows default
                Reset-TweakEntry $e
                continue
            }
            if ($b.Exists) { Set-RegValue $e.Path $e.Name $b.Kind $b.Value }
            else {
                Remove-RegValue $e.Path $e.Name
                if ($e.OffRemoveKey -and -not $b.KeyExists) { Remove-RegKey $e.OffRemoveKey }
            }
        }
        $backup.Remove($Tweak.Id)
        Save-Backup $backup
        return (T 'how.backup')
    }
    foreach ($e in $Tweak.Entries) { Reset-TweakEntry $e }
    T 'how.defaults'
}

function Reset-TweakEntry($Entry) {
    <#
    .SYNOPSIS
    Sets one registry entry of a tweak to the Windows default: deletes OffRemoveKey, deletes the value (Off = null) or writes Off.
    #>
    if ($Entry.OffRemoveKey) { Remove-RegKey $Entry.OffRemoveKey }
    elseif ($null -eq $Entry.Off) { Remove-RegValue $Entry.Path $Entry.Name }
    else { Set-RegValue $Entry.Path $Entry.Name $Entry.Type $Entry.Off }
}
