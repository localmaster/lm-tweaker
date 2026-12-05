# Registry access: always the 64-bit view, HKCU: and HKLM: paths only. Every change is logged "before -> after".

function Split-RegPath([string]$Path) {
    <#
    .SYNOPSIS
    Splits 'HKCU:\...' or 'HKLM:\...' into the opened 64-bit base key and the subkey path.
    .OUTPUTS
    [pscustomobject] @{ Base = [Microsoft.Win32.RegistryKey]; SubKey = [string] }
    #>
    if ($Path -notmatch '^(HKCU|HKLM):\\(.+)$') { throw (T 'err.regPath' $Path) }
    $hive = if ($Matches[1] -eq 'HKCU') { [Microsoft.Win32.RegistryHive]::CurrentUser } else { [Microsoft.Win32.RegistryHive]::LocalMachine }
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, [Microsoft.Win32.RegistryView]::Registry64)
    [pscustomobject]@{ Base = $base; SubKey = $Matches[2] }
}

function Get-RegState([string]$Path, [string]$Name) {
    <#
    .SYNOPSIS
    Reads a registry value without expanding environment variables.
    .PARAMETER Name
    Value name; empty string is the key's "(default)" value.
    .OUTPUTS
    [pscustomobject] @{ KeyExists; Exists; Value; Kind }
    #>
    $p = Split-RegPath $Path
    $key = $p.Base.OpenSubKey($p.SubKey, $false)
    if (-not $key) { return [pscustomobject]@{ KeyExists = $false; Exists = $false; Value = $null; Kind = $null } }
    try {
        if ($key.GetValueNames() -notcontains $Name) {
            return [pscustomobject]@{ KeyExists = $true; Exists = $false; Value = $null; Kind = $null }
        }
        [pscustomobject]@{
            KeyExists = $true; Exists = $true
            Value     = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            Kind      = $key.GetValueKind($Name).ToString()
        }
    } finally { $key.Close() }
}

function Get-RegNumber([string]$Path, [string]$Name, [int]$Default) {
    <#
    .SYNOPSIS
    Reads a registry value as a number, or returns Default if the value does not exist.
    #>
    $s = Get-RegState $Path $Name
    if ($s.Exists) { [int]$s.Value } else { $Default }
}

function Get-RegLabel([string]$Path, [string]$Name) {
    <#
    .SYNOPSIS
    Human-readable "path\name" of a value for logs and tooltips; the unnamed value is shown as "(default)".
    #>
    '{0}\{1}' -f $Path, $(if ($Name) { $Name } else { T 'reg.default' })
}

function Format-RegValue($State) {
    <#
    .SYNOPSIS
    Formats a Get-RegState result for the log: 'value' or "(none)".
    #>
    if ($State.Exists) { "'$($State.Value)'" } else { T 'reg.none' }
}

function Set-RegValue([string]$Path, [string]$Name, [string]$Type, $Value) {
    <#
    .SYNOPSIS
    Writes a registry value (creating the key if needed) and logs the change; a denied write is logged and rethrown.
    .PARAMETER Type
    Registry value kind: DWord, QWord or String (any RegistryValueKind name).
    #>
    $before = Get-RegState $Path $Name
    $p = Split-RegPath $Path
    try {
        $key = $p.Base.CreateSubKey($p.SubKey)
        try {
            $kind = [Microsoft.Win32.RegistryValueKind]$Type
            $v = switch ($kind) {
                'DWord'  { [int]$Value }
                'QWord'  { [long]$Value }
                default  { [string]$Value }
            }
            $key.SetValue($Name, $v, $kind)
        } finally { $key.Close() }
    } catch {
        Write-FileLog (T 'log.regSetFailed' (Get-RegLabel $Path $Name) (Format-RegValue $before) $Value $_.Exception.Message)
        throw
    }
    Write-FileLog (T 'log.regSet' (Get-RegLabel $Path $Name) (Format-RegValue $before) $Value)
}

function Remove-RegValue([string]$Path, [string]$Name) {
    <#
    .SYNOPSIS
    Deletes a registry value if it exists and logs the deletion.
    #>
    $before = Get-RegState $Path $Name
    $p = Split-RegPath $Path
    $key = $p.Base.OpenSubKey($p.SubKey, $true)
    if ($key) { try { $key.DeleteValue($Name, $false) } finally { $key.Close() } }
    if ($before.Exists) { Write-FileLog (T 'log.regDeleted' (Get-RegLabel $Path $Name) (Format-RegValue $before)) }
}

function Remove-RegKey([string]$Path) {
    <#
    .SYNOPSIS
    Deletes a registry key with all subkeys if it exists and logs the deletion.
    #>
    $p = Split-RegPath $Path
    $existed = [bool]$p.Base.OpenSubKey($p.SubKey, $false)
    $p.Base.DeleteSubKeyTree($p.SubKey, $false)
    if ($existed) { Write-FileLog (T 'log.regKeyDeleted' $Path) }
}
