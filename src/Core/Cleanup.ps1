# One-time cleanup actions (items with "Action": true): temporary files, downloaded Windows updates.
# Links and junctions inside the cleaned folders are never followed, so files outside them are never touched.

function Get-CleanupEntries([string]$Path, [switch]$Directories) {
    <#
    .SYNOPSIS
    Files (or, with -Directories, subfolders) under a folder, without following links and junctions.
    #>
    if (-not $Path -or -not [IO.Directory]::Exists($Path)) { return }
    $stack = New-Object System.Collections.Stack
    $stack.Push((New-Object IO.DirectoryInfo $Path))
    while ($stack.Count) {
        $d = $stack.Pop()
        try { $entries = $d.GetFileSystemInfos() } catch { continue }
        foreach ($e in $entries) {
            if ($e -is [IO.DirectoryInfo]) {
                if ($e.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                $stack.Push($e)
                if ($Directories) { $e }
            } elseif (-not $Directories) { $e }
        }
    }
}

function Get-PathSize([string[]]$Path, [int]$MinAgeHours = 0) {
    <#
    .SYNOPSIS
    Total size in bytes of the files under the folders (a missing folder counts as 0).
    With MinAgeHours, only files not changed for that long count: what Clear-FolderContent would delete.
    #>
    $limit = (Get-Date).AddHours(-$MinAgeHours)
    $sum = 0L
    foreach ($p in $Path) {
        foreach ($f in Get-CleanupEntries $p) { if (-not $MinAgeHours -or $f.LastWriteTime -le $limit) { $sum += $f.Length } }
    }
    $sum
}

function Clear-FolderContent([string]$Path, [int]$MinAgeHours = 0) {
    <#
    .SYNOPSIS
    Deletes what is inside a folder, keeping the folder itself.
    .DESCRIPTION
    Files in use are skipped silently. With MinAgeHours, files changed more recently are kept
    (an installer that is running right now may still need them). Empty subfolders are removed afterwards.
    #>
    $limit = (Get-Date).AddHours(-$MinAgeHours)
    foreach ($f in @(Get-CleanupEntries $Path)) {
        if ($MinAgeHours -and $f.LastWriteTime -gt $limit) { continue }
        try {
            if ($f.Attributes -band [IO.FileAttributes]::ReadOnly) { $f.Attributes = 'Normal' }
            $f.Delete()
        } catch { }
    }
    foreach ($d in @(Get-CleanupEntries $Path -Directories | Sort-Object { $_.FullName.Length } -Descending)) {
        try { if (-not $d.EnumerateFileSystemInfos().GetEnumerator().MoveNext()) { $d.Delete() } } catch { }
    }
}

function Get-TempFolders {
    <#
    .SYNOPSIS
    Temporary folders: the current user's and the Windows one.
    #>
    $list = @([IO.Path]::GetTempPath().TrimEnd('\'))
    $win = Join-Path $env:windir 'Temp'
    if ($list -notcontains $win) { $list += $win }
    $list
}

function Clear-TempFiles {
    <#
    .SYNOPSIS
    Deletes temporary files older than a day from the user's and the Windows temporary folders.
    #>
    foreach ($p in Get-TempFolders) { Clear-FolderContent $p -MinAgeHours 24 }
}

function Get-UpdateCachePath { Join-Path $env:windir 'SoftwareDistribution\Download' }

function Clear-UpdateCache {
    <#
    .SYNOPSIS
    Deletes downloaded Windows Update files. Windows Update and BITS are stopped for that and started again
    if they were running; Windows downloads again whatever it still needs.
    #>
    $services = @(Get-Service wuauserv, bits -ErrorAction SilentlyContinue | Where-Object Status -eq 'Running')
    $services | Stop-Service -Force -ErrorAction SilentlyContinue
    try { Clear-FolderContent (Get-UpdateCachePath) }
    finally { $services | Start-Service -ErrorAction SilentlyContinue }
}

function Format-Size([long]$Bytes) {
    <#
    .SYNOPSIS
    A size for people: megabytes, or gigabytes from 1 GB.
    #>
    if ($Bytes -ge 1GB) { T 'size.gb' ([math]::Round($Bytes / 1GB, 1)) } else { T 'size.mb' ([math]::Round($Bytes / 1MB, 1)) }
}

function Get-SystemFreeSpace {
    <#
    .SYNOPSIS
    Free bytes on the system disk (for actions that can only be measured by the disk: DISM, Disk Cleanup).
    #>
    (New-Object IO.DriveInfo $env:SystemDrive).AvailableFreeSpace
}

function Remove-PathQuietly([string]$Path) {
    <#
    .SYNOPSIS
    Deletes a file, or a folder with its contents (links inside are not followed); what is in use stays.
    #>
    if ([IO.File]::Exists($Path)) { try { [IO.File]::Delete($Path) } catch { }; return }
    if (-not [IO.Directory]::Exists($Path)) { return }
    Clear-FolderContent $Path
    try { if (-not (Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue | Select-Object -First 1)) { [IO.Directory]::Delete($Path) } } catch { }
}

function Get-FileSize([string[]]$Path) {
    # Total size of the given files and folders (missing ones count as 0)
    $sum = 0L
    foreach ($p in $Path) {
        if ([IO.File]::Exists($p)) { $sum += (New-Object IO.FileInfo $p).Length } else { $sum += Get-PathSize $p }
    }
    $sum
}

# --- Recycle Bin ---

function Get-RecycleBinSize {
    # Size of what is in the current user's Recycle Bin, on every disk
    $sum = 0L
    try {
        $bin = (New-Object -ComObject Shell.Application).Namespace(10)
        foreach ($i in @($bin.Items())) { try { $sum += [long]$i.ExtendedProperty('Size') } catch { } }
    } catch { }
    $sum
}

function Clear-RecycleBinAll {
    # Empties the current user's Recycle Bin on every disk; an empty bin is not an error
    Clear-RecycleBin -Force -ErrorAction SilentlyContinue
}

# --- Delivery Optimization ---

function Get-DeliveryOptimizationCachePath {
    Join-Path $env:windir 'ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache'
}

function Clear-DeliveryOptimizationCache {
    <#
    .SYNOPSIS
    Empties the Delivery Optimization cache. Windows' own command leaves the files the service holds open,
    so what remains is deleted with the service stopped for a moment (as Disk Cleanup does); it is started again.
    #>
    if (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue) {
        try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop } catch { }
    }
    $path = Get-DeliveryOptimizationCachePath
    if (-not (Get-PathSize $path)) { return }
    $svc = Get-Service DoSvc -ErrorAction SilentlyContinue
    $wasRunning = $svc -and $svc.Status -eq 'Running'
    if ($wasRunning) { Stop-Service DoSvc -Force -ErrorAction SilentlyContinue }
    try { Clear-FolderContent $path }
    finally { if ($wasRunning) { Start-Service DoSvc -ErrorAction SilentlyContinue } }
}

# --- Error reports and memory dumps ---

function Get-ErrorReportPaths {
    $wer = Join-Path $env:ProgramData 'Microsoft\Windows\WER'
    @(
        (Join-Path $wer 'ReportArchive'), (Join-Path $wer 'ReportQueue'), (Join-Path $wer 'Temp'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\WER'), (Join-Path $env:LOCALAPPDATA 'CrashDumps'),
        (Join-Path $env:windir 'Minidump'), (Join-Path $env:windir 'LiveKernelReports'), (Join-Path $env:windir 'MEMORY.DMP')
    )
}

function Clear-ErrorReports {
    foreach ($p in Get-ErrorReportPaths) {
        if ([IO.File]::Exists($p)) { try { [IO.File]::Delete($p) } catch { } } else { Clear-FolderContent $p }
    }
}

# --- Thumbnail and icon cache ---

function Get-ThumbnailCacheFiles {
    $dir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer'
    if (-not [IO.Directory]::Exists($dir)) { return }
    Get-ChildItem -LiteralPath $dir -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'thumbcache_*.db' -or $_.Name -like 'iconcache_*.db' }
}

function Clear-ThumbnailCache {
    <#
    .SYNOPSIS
    Deletes Explorer's thumbnail and icon caches. Explorer holds them open, so in the user's session it is
    closed for a moment and started again; Windows builds the caches anew.
    #>
    $session = (Get-Process -Id $PID).SessionId
    $explorer = @(Get-Process explorer -ErrorAction SilentlyContinue | Where-Object SessionId -eq $session)
    if ($explorer) { $explorer | Stop-Process -Force; Start-Sleep -Milliseconds 800 }
    try { foreach ($f in @(Get-ThumbnailCacheFiles)) { try { $f.Delete() } catch { } } }
    finally { if ($explorer) { Start-Process explorer.exe } }
}

# --- Component store (WinSxS) ---

function Clear-ComponentStore {
    <#
    .SYNOPSIS
    Removes superseded versions of Windows components (DISM /StartComponentCleanup, without /ResetBase:
    installed updates can still be uninstalled). Takes from a few minutes to half an hour.
    #>
    $exe = Join-Path $env:windir 'System32\dism.exe'
    $p = Start-Process $exe -ArgumentList '/Online', '/Cleanup-Image', '/StartComponentCleanup', '/Quiet', '/NoRestart' -WindowStyle Hidden -Wait -PassThru
    if ($p.ExitCode -and $p.ExitCode -ne 3010) { throw (T 'err.commandExit' $p.ExitCode) }
}

# --- Leftovers of driver installers ---

function Get-DriverLeftoverPaths {
    # Folders the NVIDIA, AMD and Intel installers unpack themselves into and leave behind
    foreach ($n in 'NVIDIA', 'AMD', 'Intel') { Join-Path ($env:SystemDrive + '\') $n }
}

function Clear-DriverLeftovers { foreach ($p in Get-DriverLeftoverPaths) { Remove-PathQuietly $p } }

# --- Browser caches ---

function Get-BrowserCacheTargets {
    <#
    .SYNOPSIS
    Cache folders of installed browsers for the current user, with the browser name and its processes.
    .DESCRIPTION
    Only caches: history, passwords, cookies, sign-ins, bookmarks and site data are not touched.
    Chromium-based browsers keep caches in every profile (Default, Profile N) and next to the profiles.
    #>
    $la = $env:LOCALAPPDATA
    $chromium = @(
        @{ Name = 'Microsoft Edge'; Root = "$la\Microsoft\Edge\User Data"; Process = 'msedge' }
        @{ Name = 'Google Chrome'; Root = "$la\Google\Chrome\User Data"; Process = 'chrome' }
        @{ Name = 'Yandex Browser'; Root = "$la\Yandex\YandexBrowser\User Data"; Process = 'browser' }
        @{ Name = 'Opera'; Root = "$la\Opera Software\Opera Stable"; Process = 'opera' }
        @{ Name = 'Opera GX'; Root = "$la\Opera Software\Opera GX Stable"; Process = 'opera' }
        @{ Name = 'Brave'; Root = "$la\BraveSoftware\Brave-Browser\User Data"; Process = 'brave' }
        @{ Name = 'Vivaldi'; Root = "$la\Vivaldi\User Data"; Process = 'vivaldi' }
        @{ Name = 'Chromium'; Root = "$la\Chromium\User Data"; Process = 'chrome' }
        @{ Name = 'Atom'; Root = "$la\Mail.Ru\Atom\User Data"; Process = 'atom' }
    )
    $cacheNames = 'Cache', 'Code Cache', 'GPUCache', 'ShaderCache', 'GrShaderCache', 'GraphiteDawnCache', 'DawnCache', 'DawnGraphiteCache', 'DawnWebGPUCache', 'Media Cache'
    foreach ($b in $chromium) {
        if (-not [IO.Directory]::Exists($b.Root)) { continue }
        $dirs = @()
        $places = @($b.Root) + @(Get-ChildItem -LiteralPath $b.Root -Directory -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' -or $_.Name -eq 'Guest Profile' -or $_.Name -eq 'System Profile' } |
            ForEach-Object FullName)
        foreach ($p in $places) { foreach ($n in $cacheNames) { $d = Join-Path $p $n; if ([IO.Directory]::Exists($d)) { $dirs += $d } } }
        if ($dirs) { [pscustomobject]@{ Name = $b.Name; Process = $b.Process; Paths = $dirs } }
    }
    # Firefox (and its forks): the disk cache is in LOCALAPPDATA, separate from the profile data
    foreach ($ff in @(
        @{ Name = 'Mozilla Firefox'; Root = "$la\Mozilla\Firefox\Profiles"; Process = 'firefox' }
        @{ Name = 'Waterfox'; Root = "$la\Waterfox\Profiles"; Process = 'waterfox' }
        @{ Name = 'LibreWolf'; Root = "$la\librewolf\Profiles"; Process = 'librewolf' }
    )) {
        if (-not [IO.Directory]::Exists($ff.Root)) { continue }
        $dirs = @(Get-ChildItem -LiteralPath $ff.Root -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object {
            foreach ($n in 'cache2', 'startupCache', 'thumbnails') { $d = Join-Path $_.FullName $n; if ([IO.Directory]::Exists($d)) { $d } }
        })
        if ($dirs) { [pscustomobject]@{ Name = $ff.Name; Process = $ff.Process; Paths = $dirs } }
    }
}

function Get-BrowserCacheSize { Get-PathSize @(Get-BrowserCacheTargets | ForEach-Object { $_.Paths }) }

function Clear-BrowserCache {
    <#
    .SYNOPSIS
    Empties the caches of browsers that are closed. A running browser is skipped (its cache is in use)
    and named in the note, so the user can close it and run the cleanup again.
    #>
    $skipped = @()
    foreach ($b in @(Get-BrowserCacheTargets)) {
        if (Get-Process -Name $b.Process -ErrorAction SilentlyContinue) { $skipped += $b.Name; continue }
        foreach ($p in $b.Paths) { Clear-FolderContent $p }
    }
    if ($skipped) { $script:ActionNote = T 'note.browsersRunning' (($skipped | Select-Object -Unique) -join ', ') }
}

# --- Risky: previous Windows installation, old restore points ---

function Get-WindowsOldPath { Join-Path ($env:SystemDrive + '\') 'Windows.old' }

function Clear-WindowsOld {
    <#
    .SYNOPSIS
    Removes the previous Windows installation (Windows.old) the way Disk Cleanup does it:
    after that Windows cannot go back to the previous version.
    #>
    if (-not [IO.Directory]::Exists((Get-WindowsOldPath))) { return }
    $key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Previous Installations'
    if (-not (Test-Path $key)) { throw (T 'err.noCleanupHandler') }
    $flag = 'StateFlags0071'
    Set-ItemProperty $key $flag 2 -Type DWord
    try { Start-Process (Join-Path $env:windir 'System32\cleanmgr.exe') -ArgumentList '/sagerun:71' -Wait -WindowStyle Hidden }
    finally { Remove-ItemProperty $key $flag -ErrorAction SilentlyContinue }
}

function Get-ShadowCopies {
    # Restore points (shadow copies) of the system disk, oldest first
    $vol = Get-CimInstance Win32_Volume -Filter "DriveLetter='$env:SystemDrive'" -ErrorAction SilentlyContinue
    if (-not $vol) { return }
    Get-CimInstance Win32_ShadowCopy -ErrorAction SilentlyContinue | Where-Object VolumeName -eq $vol.DeviceID | Sort-Object InstallDate
}

function Get-ShadowStorageUsed {
    $vol = Get-CimInstance Win32_Volume -Filter "DriveLetter='$env:SystemDrive'" -ErrorAction SilentlyContinue
    if (-not $vol) { return 0L }
    $sum = 0L
    foreach ($s in @(Get-CimInstance Win32_ShadowStorage -ErrorAction SilentlyContinue)) {
        if ($s.Volume.DeviceID -eq $vol.DeviceID) { $sum += [long]$s.UsedSpace }
    }
    $sum
}

function Clear-OldRestorePoints {
    <#
    .SYNOPSIS
    Deletes all restore points of the system disk except the newest one.
    #>
    $all = @(Get-ShadowCopies)
    if ($all.Count -le 1) { return }
    foreach ($c in $all[0..($all.Count - 2)]) { Remove-CimInstance -InputObject $c -ErrorAction Stop }
}
