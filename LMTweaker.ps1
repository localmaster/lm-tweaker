<#
.SYNOPSIS
LMTweaker — Windows 11 tweaks with a graphical interface. Launcher: parameters, paths, loading of the modules.

.DESCRIPTION
Without parameters the window opens. -List / -Apply / -Revert, -ListApps / -RemoveApp / -RestoreApp and
-Report work in the console without a window.

Layout:
  LMTweaker.ps1, LMTweaker.cmd   launchers (this file)
  src\Core\*.ps1                 engine: registry, tweaks, apps, backup, languages, log, report
  src\Cli.ps1                    command-line mode
  src\Gui\                       window: MainWindow.xaml, theme, tab list, button actions, icon
  tabs\NN-<id>.json              one file per tab; NN sets the tab order
  lang\<code>.json               one file per interface language (en is the main one and the fallback)

User data: %LOCALAPPDATA%\LMTweaker (backup.json, settings.json, logs\).

.PARAMETER AcceptRisk
Allow -Apply of tweaks from the "Risky" tab (they lower security or stability; see the tab's descriptions).
.PARAMETER Lang
Interface language code (a file name in lang\), for example en or ru. Default: the saved choice, then the Windows language.
.PARAMETER Theme
Window theme for this start: System, Light or Dark.
.PARAMETER Snapshot
Save a PNG of the window to this path and exit (for the documentation). -SnapshotTab picks the tab, from 0.
.PARAMETER BackupFile
Location of backup.json; settings.json and logs\ are kept next to it. Useful for testing with a separate data folder.

.EXAMPLE
.\LMTweaker.ps1
.EXAMPLE
.\LMTweaker.ps1 -List -Lang ru
.EXAMPLE
.\LMTweaker.ps1 -Apply file-extensions,hidden-files
.EXAMPLE
.\LMTweaker.ps1 -Revert classic-context-menu
#>
[CmdletBinding()]
param(
    [switch]$List,
    [string[]]$Apply,
    [string[]]$Revert,
    [switch]$AcceptRisk,
    [switch]$ListApps,
    [string[]]$RemoveApp,
    [string[]]$RestoreApp,
    [switch]$Report,
    [string]$Lang,
    [ValidateSet('System','Light','Dark')][string]$Theme,
    [string]$Snapshot,
    [int]$SnapshotTab = 0,
    [string]$BackupFile
)

$ErrorActionPreference = 'Stop'

# ---- paths ----
$ScriptPath = if ($PSCommandPath) { $PSCommandPath } else { $MyInvocation.MyCommand.Path }
$ScriptDir  = Split-Path -Parent $ScriptPath
$SrcDir     = Join-Path $ScriptDir 'src'
$GuiDir     = Join-Path $SrcDir 'Gui'
$TabsDir    = Join-Path $ScriptDir 'tabs'
$LangDir    = Join-Path $ScriptDir 'lang'
$IconFile   = Join-Path $GuiDir 'LMTweaker.ico'

# ---- links (the feedback and support buttons in the window) ----
$ProjectUrl = 'https://github.com/localmaster/lm-tweaker'
# Ways to support the author. Empty entries are hidden: none set — the button only shows "Coming soon",
# one — the button opens it, several — the button opens a menu.
$SupportLinks = [ordered]@{
    'Boosty' = 'https://boosty.to/localmaster/donate'
}

if (-not $BackupFile) {
    $dataDir = Join-Path $env:LOCALAPPDATA 'LMTweaker'
    # The program used to be called WinTweaker: carry its backups, settings and logs over once (copy, the old folder stays)
    $oldDir = Join-Path $env:LOCALAPPDATA 'WinTweaker'
    if (-not (Test-Path -LiteralPath $dataDir) -and (Test-Path -LiteralPath (Join-Path $oldDir 'backup.json'))) {
        Copy-Item -LiteralPath $oldDir -Destination $dataDir -Recurse
        Get-ChildItem -LiteralPath (Join-Path $dataDir 'logs') -Filter 'WinTweaker-*.log' -ErrorAction SilentlyContinue |
            Rename-Item -NewName { $_.Name -replace '^WinTweaker-', 'LMTweaker-' }
    }
    $BackupFile = Join-Path $dataDir 'backup.json'
}
$SettingsFile = Join-Path (Split-Path -Parent $BackupFile) 'settings.json'
$LogDir       = Join-Path (Split-Path -Parent $BackupFile) 'logs'

# ---- modules (dot-sourced at script level: their functions share these variables) ----
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $SrcDir 'Core') -Filter '*.ps1') { . $f.FullName }
. (Join-Path $SrcDir 'Cli.ps1')

$script:FileLogEnabled = -not $Snapshot
$script:WinInfo = Get-WindowsInfo
$script:Settings = Read-Settings
Set-Language (Resolve-Language)

$tweaks  = Import-Tweaks
$apps    = Import-Apps
$isAdmin = Test-IsAdmin

if (Test-CliMode) {
    Invoke-Cli
    return
}

# ---- window ----
foreach ($f in Get-ChildItem -LiteralPath $GuiDir -Filter '*.ps1') { . $f.FullName }

# WPF needs a single-threaded apartment: relaunch with -STA (no console window) if this host is MTA
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    Start-Self
    return
}

Show-MainWindow
