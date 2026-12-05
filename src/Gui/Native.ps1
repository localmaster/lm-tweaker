# Win32 calls of the window: dark title bar, hiding the program's own console.

if (-not ('LMTweaker.Native' -as [type])) {
    Add-Type -Namespace LMTweaker -Name Native -MemberDefinition @'
[DllImport("dwmapi.dll")]
public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
[DllImport("kernel32.dll")]
public static extern IntPtr GetConsoleWindow();
[DllImport("kernel32.dll")]
public static extern uint GetConsoleProcessList(uint[] list, uint count);
[DllImport("user32.dll")]
public static extern bool ShowWindow(IntPtr hwnd, int cmd);
'@
}

function Hide-OwnConsole {
    <#
    .SYNOPSIS
    Hides the console window if it belongs only to this program.
    .DESCRIPTION
    Started by double-click or "Run with PowerShell", the console is ours alone and is hidden.
    Started from an open terminal, the console is shared with the shell and is left alone.
    #>
    $hwnd = [LMTweaker.Native]::GetConsoleWindow()
    if ($hwnd -ne [IntPtr]::Zero -and [LMTweaker.Native]::GetConsoleProcessList((New-Object UInt32[] 8), 8) -le 1) {
        [void][LMTweaker.Native]::ShowWindow($hwnd, 0)
    }
}

function Set-TitleBarDark([bool]$Dark) {
    <#
    .SYNOPSIS
    Switches the window's title bar between dark and light (DWMWA_USE_IMMERSIVE_DARK_MODE).
    #>
    $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper $window).Handle
    if ($hwnd -eq [IntPtr]::Zero) { return }
    $v = [int]$Dark
    [void][LMTweaker.Native]::DwmSetWindowAttribute($hwnd, 20, [ref]$v, 4)
}
