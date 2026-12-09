<#
.SYNOPSIS
Checks every tweak on the running Windows: apply, verify, undo, verify. For test virtual machines only.

.DESCRIPTION
Changes the settings of this PC and of the current user: run it only on a test VM that is rolled back afterwards.
Needs an elevated PowerShell 5.1. Works without a window, so it can run over WinRM.

For every tweak that fits this Windows (MinBuild / MaxBuild):
  1. remembers the actual registry values (or the Test result of a command tweak);
  2. Apply: the engine's own check must pass, and every value is read again and compared with On;
  3. Undo: the engine's check must report "not applied" (or the starting state), and every value must be
     back to what it was before Apply.
For a tweak that does not fit, Apply must be refused and nothing may change.
Then the command line is checked: -List works and -Apply of a tweak that does not fit is refused.

Output: one line per tweak, PASS / FAIL / SKIP, then a summary. Exit code: the number of failures.

.PARAMETER Only
Check only these tweak Ids.
#>
[CmdletBinding()]
param([string[]]$Only)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$ScriptDir    = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$SrcDir       = Join-Path $ScriptDir 'src'
$TabsDir      = Join-Path $ScriptDir 'tabs'
$LangDir      = Join-Path $ScriptDir 'lang'
$dataDir      = Join-Path $env:TEMP ('lmt-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
$BackupFile   = Join-Path $dataDir 'backup.json'
$SettingsFile = Join-Path $dataDir 'settings.json'
$LogDir       = Join-Path $dataDir 'logs'

foreach ($f in Get-ChildItem -LiteralPath (Join-Path $SrcDir 'Core') -Filter '*.ps1') { . $f.FullName }
$script:FileLogEnabled = $true
$script:WinInfo = Get-WindowsInfo
$script:Settings = Read-Settings
Set-Language 'en'
Start-FileLog 'Test-AllTweaks'

$tweaks = Import-Tweaks
if ($Only) { $tweaks = @($tweaks | Where-Object { $Only -contains $_.Id }) }
$isAdmin = Test-IsAdmin

'Windows: {0} [{1}], edition {2}, elevated: {3}' -f $WinInfo.Text, $WinInfo.Key, $WinInfo.Edition, $isAdmin
'Tweaks: {0}, for this Windows: {1}' -f $tweaks.Count, @($tweaks | Where-Object { Test-ItemSupported $_ }).Count
''

$results = New-Object System.Collections.ArrayList
function Add-Result([string]$Status, [string]$Id, [string]$Text) {
    [void]$results.Add([pscustomobject]@{ Status = $Status; Id = $Id; Text = $Text })
    '{0,-4} {1,-24} {2}' -f $Status, $Id, $Text
}

function Get-EntryStates($Tweak) {
    # Actual registry state of every value of a registry tweak
    foreach ($e in $Tweak.Entries) {
        $s = Get-RegState $e.Path $e.Name
        [pscustomobject]@{ Key = "$($e.Path)\$($e.Name)"; Exists = $s.Exists; Value = [string]$s.Value; KeyExists = $s.KeyExists }
    }
}

function Compare-States($Before, $After) {
    # Differences between two Get-EntryStates results, as text
    $diff = @()
    for ($i = 0; $i -lt @($Before).Count; $i++) {
        $b = @($Before)[$i]; $a = @($After)[$i]
        if ($b.Exists -ne $a.Exists -or $b.Value -ne $a.Value) {
            $diff += '{0}: was {1}, now {2}' -f $b.Key, $(if ($b.Exists) { "'$($b.Value)'" } else { 'absent' }), $(if ($a.Exists) { "'$($a.Value)'" } else { 'absent' })
        }
    }
    $diff
}

foreach ($t in $tweaks) {
    $id = $t.Id
    $range = Get-SupportText $t
    if (-not $range) { $range = 'all' }
    try {
        if ($t.Input) { Add-Result 'SKIP' $id "needs user input ($($t.Input)); checked by hand"; continue }
        if ((Test-NeedsAdmin $t) -and -not $isAdmin) { Add-Result 'SKIP' $id 'needs administrator rights'; continue }

        if (-not (Test-ItemSupported $t)) {
            $before = if ($t.Entries) { @(Get-EntryStates $t) } else { $null }
            $refused = $false
            try { Invoke-TweakApply $t } catch { $refused = $_.Exception.Message }
            if (-not $refused) { Add-Result 'FAIL' $id "not for this Windows ($range), but Apply was not refused"; Invoke-TweakRevert $t | Out-Null; continue }
            if ($t.Entries) {
                $d = @(Compare-States $before @(Get-EntryStates $t))
                if ($d) { Add-Result 'FAIL' $id ('refused, but the registry changed: ' + ($d -join '; ')); continue }
            }
            Add-Result 'PASS' $id "not for this Windows ($range): Apply refused"
            continue
        }

        if ($t.Action) {
            # One-time action (cleanup): runs, frees what it measured, is never "applied", cannot be undone
            $size = if ($t.Commands.Measure) { [long](Invoke-TweakScript $t.Commands.Measure) } else { $null }
            $freed = Invoke-TweakApply $t
            $problems = @()
            if (Test-TweakApplied $t) { $problems += 'reported as applied' }
            $undo = $null
            try { Invoke-TweakRevert $t | Out-Null } catch { $undo = $_.Exception.Message }
            if (-not $undo) { $problems += 'Revert was not refused' }
            if ($null -ne $size -and $null -eq $freed) { $problems += 'freed size not reported' }
            $left = if ($t.Commands.Measure) { [long](Invoke-TweakScript $t.Commands.Measure) } else { $null }
            if ($problems) { Add-Result 'FAIL' $id ($problems -join '; ') }
            elseif ($null -eq $size) { Add-Result 'PASS' $id ('one-time action: freed {0:N1} MB (disk free space){1}' -f ($freed / 1MB), $(if ($script:ActionNote) { "; note: $script:ActionNote" })) }
            else { Add-Result 'PASS' $id ('one-time action: {0:N1} MB before, freed {1:N1} MB, {2:N1} MB left (in use){3}' -f ($size / 1MB), ($freed / 1MB), ($left / 1MB), $(if ($script:ActionNote) { "; note: $script:ActionNote" })) }
            continue
        }

        $wasApplied = Test-TweakApplied $t
        $before = if ($t.Entries) { @(Get-EntryStates $t) } else { $null }

        # Apply
        try { Invoke-TweakApply $t }
        catch {
            $msg = $_.Exception.Message
            if ($id -eq 'defender-off' -and (Get-MpComputerStatus).IsTamperProtected) {
                $policy = Get-DefenderPolicyState | ConvertFrom-Json
                $changed = @($policy.PSObject.Properties | Where-Object { $null -ne $_.Value }).Count
                if ($changed) { Add-Result 'FAIL' $id "refused because of Tamper Protection, but $changed policy values were written" }
                else { Add-Result 'PASS' $id "refused as expected: Tamper Protection is on ($msg)" }
                continue
            }
            if ($id -eq 'reserved-storage-off' -and $msg -eq (T 'err.reservedInUse')) {
                # Windows limitation (0x800f0975, reserved storage in use): the tweak must refuse in plain words and change nothing
                if (Test-TweakApplied $t) { Add-Result 'FAIL' $id 'refused as in use, but reserved storage is now off' }
                else { Add-Result 'PASS' $id 'refused by Windows as expected: reserved storage in use (0x800f0975), nothing changed' }
                continue
            }
            Add-Result 'FAIL' $id "Apply: $msg"
            try { Invoke-TweakRevert $t | Out-Null } catch { }
            continue
        }
        if (-not (Test-TweakApplied $t)) { Add-Result 'FAIL' $id 'after Apply the tweak is reported as not applied'; Invoke-TweakRevert $t | Out-Null; continue }
        $wrong = @()
        foreach ($e in $t.Entries) {
            # Independent read; with Mask only the masked bits must match On
            $s = Get-RegState $e.Path $e.Name
            if (-not (Test-EntryValue $e $s $e.On)) { $wrong += "$($e.Path)\$($e.Name)='$($s.Value)'" }
        }
        if ($wrong) { Add-Result 'FAIL' $id ('after Apply: ' + ($wrong -join '; ')); Invoke-TweakRevert $t | Out-Null; continue }

        # Undo
        try { $how = Invoke-TweakRevert $t } catch { Add-Result 'FAIL' $id "Revert: $($_.Exception.Message)"; continue }
        $nowApplied = Test-TweakApplied $t
        if ($nowApplied -ne $wasApplied) { Add-Result 'FAIL' $id "after Revert applied=$nowApplied, before Apply it was $wasApplied"; continue }
        if ($t.Entries) {
            $d = @(Compare-States $before @(Get-EntryStates $t))
            if ($d) { Add-Result 'FAIL' $id ('after Revert: ' + ($d -join '; ')); continue }
        }
        Add-Result 'PASS' $id ("applied and undone ($how); Windows: $range" + $(if ($wasApplied) { '; was already on before the test' } else { '' }))
    } catch {
        Add-Result 'FAIL' $id ("unexpected error: " + $_.Exception.Message)
    }
}

# Command line: -List and refusal of a tweak that does not fit.
# In PS 5.1 stderr of a native program becomes a terminating error under 'Stop': the refusal is expected here.
''
$ErrorActionPreference = 'Continue'
$launcher = Join-Path $ScriptDir 'LMTweaker.ps1'
$cliData = Join-Path $dataDir 'cli\backup.json'
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $launcher -List -Lang en -BackupFile $cliData 2>&1 | Out-String
if ($LASTEXITCODE -eq 0 -and $out -match 'tweaks are available for this Windows version') { Add-Result 'PASS' 'cli:-List' (($out -split "`r?`n" | Where-Object { $_ -match 'available' }) -join ' ').Trim() }
else { Add-Result 'FAIL' 'cli:-List' ("exit $LASTEXITCODE; " + $out.Substring(0, [Math]::Min(300, $out.Length))) }

$unfit = Import-Tweaks | Where-Object { -not (Test-ItemSupported $_) } | Select-Object -First 1
if ($unfit) {
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $launcher -Apply $unfit.Id -Lang en -BackupFile $cliData 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0 -and $out -match 'Not for') { Add-Result 'PASS' "cli:-Apply $($unfit.Id)" 'refused: not for this Windows' }
    else { Add-Result 'FAIL' "cli:-Apply $($unfit.Id)" ("exit $LASTEXITCODE; " + $out.Substring(0, [Math]::Min(300, $out.Length))) }
} else { Add-Result 'SKIP' 'cli:-Apply' 'every tweak fits this Windows' }

# A risky tweak without -AcceptRisk must be refused before any change.
$risky = Import-Tweaks | Where-Object { $_.Risky -and $_.Entries -and (Test-ItemSupported $_) -and -not (Test-TweakApplied $_) } | Select-Object -First 1
if ($risky) {
    $before = Get-EntryStates $risky
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $launcher -Apply $risky.Id -Lang en -BackupFile $cliData 2>&1 | Out-String
    $diff = Compare-States $before (Get-EntryStates $risky)
    if ($LASTEXITCODE -ne 0 -and $out -match 'AcceptRisk' -and -not $diff) { Add-Result 'PASS' "cli:-Apply $($risky.Id)" 'refused: needs -AcceptRisk, nothing changed' }
    else { Add-Result 'FAIL' "cli:-Apply $($risky.Id)" ("exit $LASTEXITCODE; diff: $diff; " + $out.Substring(0, [Math]::Min(300, $out.Length))) }
} else { Add-Result 'SKIP' 'cli:-Apply risky' 'no risky registry tweak to try' }

''
$pass = @($results | Where-Object Status -eq 'PASS').Count
$fail = @($results | Where-Object Status -eq 'FAIL').Count
$skip = @($results | Where-Object Status -eq 'SKIP').Count
'SUMMARY {0}: PASS {1}, FAIL {2}, SKIP {3}' -f $WinInfo.Key, $pass, $fail, $skip
exit $fail
