# User settings of the window: theme and language (%LOCALAPPDATA%\LMTweaker\settings.json).
# Uses script variables from LMTweaker.ps1: $SettingsFile, $script:Settings.

function Read-Settings {
    <#
    .SYNOPSIS
    Reads settings.json and returns the settings as a hashtable.
    .DESCRIPTION
    Missing or broken file gives the defaults: Theme = 'System', Language = $null (choose automatically).
    .OUTPUTS
    [hashtable] @{ Theme; Language }
    #>
    $s = @{ Theme = 'System'; Language = $null }
    if (Test-Path -LiteralPath $SettingsFile) {
        try {
            $o = Get-Content -LiteralPath $SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($o.Theme -in 'System', 'Light', 'Dark') { $s.Theme = $o.Theme }
            if ($o.Language) { $s.Language = [string]$o.Language }
        } catch { }
    }
    $s
}

function Save-Settings {
    <#
    .SYNOPSIS
    Writes $script:Settings to settings.json (UTF-8), creating the folder if needed.
    #>
    $dir = Split-Path -Parent $SettingsFile
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    ($script:Settings | ConvertTo-Json) | Out-File -LiteralPath $SettingsFile -Encoding utf8
}
