# Making changes take effect without signing out: SystemParametersInfo, WM_SETTINGCHANGE, Explorer restart.

if (-not ('LMTweaker.Spi' -as [type])) {
    Add-Type -Namespace LMTweaker -Name Spi -MemberDefinition @'
[DllImport("user32.dll", SetLastError=true)]
public static extern bool SystemParametersInfo(uint action, uint uiParam, int[] pv, uint flags);
[DllImport("user32.dll", SetLastError=true)]
public static extern bool SystemParametersInfo(uint action, uint uiParam, System.IntPtr pv, uint flags);
[DllImport("user32.dll", SetLastError=true)]
public static extern bool SystemParametersInfo(uint action, uint uiParam, ref uint pv, uint flags);
[DllImport("user32.dll", CharSet=CharSet.Unicode)]
public static extern System.IntPtr SendMessageTimeout(System.IntPtr hwnd, uint msg, System.IntPtr wParam, string lParam, uint flags, uint timeout, out System.IntPtr result);
'@
}

function Invoke-LiveRefresh($Tweak) {
    <#
    .SYNOPSIS
    Pushes a tweak with a Live flag (menu, animation, mouse, stickykeys) to the running system and reads it back.
    .DESCRIPTION
    The values are already in the registry; SystemParametersInfo makes Windows use them now instead of at the next sign-in.
    .OUTPUTS
    $null if the system accepted the value (or the tweak has no Live flag), otherwise a localized warning.
    #>
    $f = 3   # SPIF_UPDATEINIFILE | SPIF_SENDCHANGE
    $spi = [LMTweaker.Spi]
    switch ($Tweak.Live) {
        'menu' {
            $v = Get-RegNumber 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' 400
            [void]$spi::SystemParametersInfo(0x006B, [uint32]$v, [IntPtr]::Zero, $f)
            $now = [uint32]0; [void]$spi::SystemParametersInfo(0x006A, 0, [ref]$now, 0)
            if ($now -ne $v) { return (T 'live.menu' $now $v) }
        }
        'animation' {
            $v = Get-RegNumber 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' 1
            [void]$spi::SystemParametersInfo(0x0049, 8, [int[]](8, $v), $f)
            $now = [int[]](8, 0); [void]$spi::SystemParametersInfo(0x0048, 8, $now, 0)
            if ($now[1] -ne $v) { return (T 'live.animation') }
        }
        'mouse' {
            $p = 'HKCU:\Control Panel\Mouse'
            $m = [int[]]((Get-RegNumber $p 'MouseThreshold1' 6), (Get-RegNumber $p 'MouseThreshold2' 10), (Get-RegNumber $p 'MouseSpeed' 1))
            [void]$spi::SystemParametersInfo(0x0004, 0, $m, $f)
            $now = New-Object int[] 3; [void]$spi::SystemParametersInfo(0x0003, 0, $now, 0)
            if (($now -join ',') -ne ($m -join ',')) { return (T 'live.mouse') }
        }
        'stickykeys' {
            $v = Get-RegNumber 'HKCU:\Control Panel\Accessibility\StickyKeys' 'Flags' 510
            [void]$spi::SystemParametersInfo(0x003B, 8, [int[]](8, $v), $f)
            $now = [int[]](8, 0); [void]$spi::SystemParametersInfo(0x003A, 8, $now, 0)
            if (($now[1] -band 4) -ne ($v -band 4)) { return (T 'live.stickykeys') }
        }
    }
    $null
}

function Send-SettingChange {
    <#
    .SYNOPSIS
    Broadcasts WM_SETTINGCHANGE (theme, policies, general) so apps and Explorer re-read settings without a restart.
    #>
    $r = [IntPtr]::Zero
    foreach ($area in 'ImmersiveColorSet', 'Policy', 'WindowsThemeElement', $null) {
        [void][LMTweaker.Spi]::SendMessageTimeout([IntPtr]0xFFFF, 0x001A, [IntPtr]::Zero, $area, 2, 1000, [ref]$r)
    }
}

function Restart-Explorer {
    <#
    .SYNOPSIS
    Restarts Explorer (the taskbar and open File Explorer windows) and starts it again if Windows did not.
    #>
    Write-FileLog (T 'log.explorerRestart')
    Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Milliseconds 800
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
}

function Set-ReservedStorage([string]$State) {
    # Reserved storage. While Windows keeps it "in use" (0x800f0975) it cannot be changed: report it in plain words.
    try { Set-WindowsReservedStorageState -State $State -ErrorAction Stop }
    catch {
        if ($_.Exception.Message -match '0x800f0975') { throw (T 'err.reservedInUse') }
        throw
    }
}
