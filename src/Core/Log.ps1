# Action log: one file per day, %LOCALAPPDATA%\LMTweaker\logs\LMTweaker-YYYY-MM-DD.log, kept for 30 days.
# Uses script variables: $LogDir, $script:FileLogEnabled (off in window snapshot mode).

function Write-FileLog([string]$Text) {
    <#
    .SYNOPSIS
    Appends a timestamped line to today's log file (UTF-8 with BOM).
    .DESCRIPTION
    Never throws: logging must not break the work.
    #>
    if (-not $script:FileLogEnabled) { return }
    try {
        if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
        $file = Join-Path $LogDir ('LMTweaker-{0:yyyy-MM-dd}.log' -f (Get-Date))
        $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Text
        [IO.File]::AppendAllText($file, $line + "`r`n", (New-Object Text.UTF8Encoding $true))
    } catch { }
}

function Start-FileLog([string]$Mode) {
    <#
    .SYNOPSIS
    Writes the start line of a session (mode, Windows version, user, rights) and deletes logs older than 30 days.
    .PARAMETER Mode
    What was started: the window or a command line, already localized.
    #>
    if (-not $script:FileLogEnabled) { return }
    try {
        Get-ChildItem -LiteralPath $LogDir -Filter 'LMTweaker-*.log' -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-30) } | Remove-Item -Force -ErrorAction SilentlyContinue
    } catch { }
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $admin = (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    # ProductName in the registry still says "Windows 10" on Windows 11
    $product = if ([int]$cv.CurrentBuildNumber -ge 22000) { $cv.ProductName -replace 'Windows 10', 'Windows 11' } else { $cv.ProductName }
    Write-FileLog (T 'log.start' $Mode $product $cv.DisplayVersion $cv.CurrentBuildNumber $cv.UBR $id.Name $(if ($admin) { T 'log.elevated' } else { T 'log.notElevated' }))
}
