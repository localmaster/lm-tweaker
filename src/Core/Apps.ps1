# Built-in apps: removal for the current user and restoration.
# Restore order: package copy on disk -> winget (Microsoft Store) -> app page in the Store / download page.

function Get-InstalledApps {
    <#
    .SYNOPSIS
    Packages installed for the current user, frameworks excluded.
    .OUTPUTS
    [hashtable] package name -> newest installed package.
    #>
    $h = @{}
    foreach ($p in (Get-AppxPackage | Where-Object { -not $_.IsFramework } | Sort-Object Version)) { $h[$p.Name] = $p }
    $h
}

function Remove-BuiltinApp($App, $Package) {
    <#
    .SYNOPSIS
    Removes an app for the current user after saving its package path to backup.json (for a fast offline restore).
    .PARAMETER App
    App definition from a tab file.
    .PARAMETER Package
    The installed package (from Get-InstalledApps).
    #>
    $backup = Read-Backup
    $backup["app:$($App.Name)"] = @([pscustomobject]@{
        PackageFullName = $Package.PackageFullName
        InstallLocation = $Package.InstallLocation
        Version         = [string]$Package.Version
        Removed         = (Get-Date).ToString('s')
    })
    Save-Backup $backup
    Write-FileLog (T 'log.appRemove' $Package.PackageFullName $Package.InstallLocation)
    Remove-AppxPackage -Package $Package.PackageFullName
}

function Restore-BuiltinApp($App) {
    <#
    .SYNOPSIS
    Restores a removed app in the fastest available way.
    .DESCRIPTION
    1. Re-registers the package from the saved folder or from WindowsApps (offline, instant).
    2. Starts "winget install --source msstore" in a separate window (winget asks about the Store terms itself).
    3. Opens the app page in the Microsoft Store, or RestoreUrl (for apps not in the Store).
    .OUTPUTS
    [hashtable] @{ Text = how it was restored (localized); Waiting = the installation still runs elsewhere }
    #>
    $key = "app:$($App.Name)"
    $backup = Read-Backup
    $saved = if ($backup.ContainsKey($key)) { $backup[$key] | Select-Object -First 1 } else { $null }
    $locations = @()
    if ($saved -and $saved.InstallLocation) { $locations += $saved.InstallLocation }
    # The package may be in WindowsApps in another version (preinstalled for all users)
    $locations += @(Get-ChildItem -LiteralPath "$env:ProgramFiles\WindowsApps" -Directory -Filter "$($App.Name)_*" -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -notmatch '_neutral_~_|\.Resources?_|_split\.' } | Sort-Object Name -Descending | ForEach-Object FullName)
    foreach ($loc in ($locations | Select-Object -Unique)) {
        $manifest = Join-Path $loc 'AppxManifest.xml'
        if (Test-Path -LiteralPath $manifest) {
            try {
                Write-FileLog (T 'log.appRegister' $manifest)
                Add-AppxPackage -Register $manifest -DisableDevelopmentMode
                if ($backup.ContainsKey($key)) { $backup.Remove($key); Save-Backup $backup }
                return @{ Text = (T 'how.registered'); Waiting = $false }
            } catch { Write-FileLog (T 'log.appRegisterFailed' $_.Exception.Message) }
        }
    }
    if ($App.StoreId -and (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
        Write-FileLog (T 'log.appWinget' $App.StoreId)
        Start-Process winget.exe -ArgumentList @('install', '--id', $App.StoreId, '--source', 'msstore')
        return @{ Text = (T 'how.winget'); Waiting = $true }
    }
    if ($App.StoreId) {
        Start-Process "ms-windows-store://pdp/?ProductId=$($App.StoreId)"
        return @{ Text = (T 'how.store'); Waiting = $true }
    }
    if ($App.RestoreUrl) {
        Start-Process $App.RestoreUrl
        return @{ Text = (T 'how.web'); Waiting = $true }
    }
    throw (T 'err.noRestore')
}
