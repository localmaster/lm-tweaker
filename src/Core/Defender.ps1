# Microsoft Defender protection off (tweak "defender-off"): group policy values plus a check that Windows honours them.
# With Tamper Protection on, Windows ignores these policies, so applying refuses and tells the user to turn it off first.

$script:DefenderPolicyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender'
$script:DefenderPolicies = @(
    @{ Path = "$script:DefenderPolicyKey\Real-Time Protection"; Name = 'DisableRealtimeMonitoring'; Value = 1 }
    @{ Path = "$script:DefenderPolicyKey\Real-Time Protection"; Name = 'DisableBehaviorMonitoring'; Value = 1 }
    @{ Path = "$script:DefenderPolicyKey\Real-Time Protection"; Name = 'DisableOnAccessProtection'; Value = 1 }
    @{ Path = "$script:DefenderPolicyKey\Real-Time Protection"; Name = 'DisableScanOnRealtimeEnable'; Value = 1 }
    @{ Path = "$script:DefenderPolicyKey\Real-Time Protection"; Name = 'DisableIOAVProtection'; Value = 1 }
    @{ Path = "$script:DefenderPolicyKey\Spynet"; Name = 'SpynetReporting'; Value = 0 }
    @{ Path = "$script:DefenderPolicyKey\Spynet"; Name = 'SubmitSamplesConsent'; Value = 2 }
)

function Get-DefenderStatus {
    <#
    .SYNOPSIS
    Get-MpComputerStatus, or $null if Defender is not available (removed, or replaced by another antivirus).
    #>
    try { Get-MpComputerStatus -ErrorAction Stop } catch { $null }
}

function Test-DefenderOff {
    <#
    .SYNOPSIS
    True if the policies are set and real-time protection is really off (when Defender reports its status).
    #>
    foreach ($p in $script:DefenderPolicies) {
        $s = Get-RegState $p.Path $p.Name
        if (-not $s.Exists -or [string]$s.Value -ne [string]$p.Value) { return $false }
    }
    $st = Get-DefenderStatus
    -not ($st -and $st.RealTimeProtectionEnabled)
}

function Get-DefenderPolicyState {
    <#
    .SYNOPSIS
    The current values of the policies this tweak sets, as JSON for backup.json ($null = no value).
    #>
    $state = [ordered]@{}
    foreach ($p in $script:DefenderPolicies) {
        $s = Get-RegState $p.Path $p.Name
        $state["$($p.Path)|$($p.Name)"] = if ($s.Exists) { $s.Value } else { $null }
    }
    $state | ConvertTo-Json -Compress
}

function Disable-DefenderProtection {
    <#
    .SYNOPSIS
    Turns off real-time, behaviour, download and cloud protection of Microsoft Defender.
    #>
    $st = Get-DefenderStatus
    if ($st -and $st.IsTamperProtected) { throw (T 'err.tamperOn') }
    foreach ($p in $script:DefenderPolicies) { Set-RegValue $p.Path $p.Name 'DWord' $p.Value }
    if ($st) {
        # The policies take effect within seconds; this makes it immediate. Ignored if the policy already rules.
        try { Set-MpPreference -DisableRealtimeMonitoring $true -ErrorAction Stop } catch { }
        Start-Sleep -Seconds 2
    }
}

function Enable-DefenderProtection([string]$State) {
    <#
    .SYNOPSIS
    Removes the policies (or puts back the values saved before the tweak) and turns real-time protection back on.
    #>
    $saved = if ($State) { $State | ConvertFrom-Json } else { $null }
    foreach ($p in $script:DefenderPolicies) {
        $old = if ($saved) { $saved."$($p.Path)|$($p.Name)" } else { $null }
        if ($null -eq $old) { Remove-RegValue $p.Path $p.Name } else { Set-RegValue $p.Path $p.Name 'DWord' $old }
    }
    if (Get-DefenderStatus) {
        try { Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop } catch { }
        Start-Sleep -Seconds 2
    }
}
