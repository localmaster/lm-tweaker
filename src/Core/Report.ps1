# State lists (-List, -ListApps) and the diagnostic report (-Report, "Collect report" button).
# The report is always in English: it is meant for whoever investigates the problem.

function Get-TweakListText {
    <#
    .SYNOPSIS
    Table of all tweaks: applied, needs administrator, fits this Windows, Id, tab, name, Windows versions.
    .OUTPUTS
    [string] formatted table.
    #>
    $tweaks | ForEach-Object {
        [pscustomobject]@{
            Applied  = if (Test-TweakApplied $_) { T 'yes' } else { '' }
            Admin    = if (Test-NeedsAdmin $_) { T 'yes' } else { '' }
            Fits     = if (Test-ItemSupported $_) { T 'yes' } else { T 'no' }
            Id       = $_.Id
            Category = Get-CategoryName $_.Category
            Name     = Get-TweakName $_
            Windows  = Get-SupportText $_
        }
    } | Format-Table -AutoSize | Out-String -Width 220
}

function Get-AppListText {
    <#
    .SYNOPSIS
    Table of all built-in apps: installed, backup available, version, package name, display name.
    .OUTPUTS
    [string] formatted table.
    #>
    $installed = Get-InstalledApps
    $backup = Read-Backup
    $apps | ForEach-Object {
        $p = $installed[$_.Name]
        [pscustomobject]@{
            Installed = if ($p) { T 'yes' } else { '' }
            Backup    = if ($backup.ContainsKey("app:$($_.Name)")) { T 'yes' } else { '' }
            Version   = if ($p) { [string]$p.Version } else { '' }
            Name      = $_.Name
            Display   = Get-AppName $_
        }
    } | Format-Table -AutoSize | Out-String -Width 220
}

function Invoke-ReportCommand([string]$File, [string]$Arguments, [int]$TimeoutSec = 60, [Text.Encoding]$Encoding) {
    <#
    .SYNOPSIS
    Runs a console program without a window and returns its output, stderr and exit code as text.
    .PARAMETER Encoding
    Output encoding; default is the OEM code page used by Windows console tools (git writes UTF-8).
    .DESCRIPTION
    Never throws: a timeout or a start failure is returned as text.
    #>
    try {
        $enc = if ($Encoding) { $Encoding } else { [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage) }
        $psi = New-Object Diagnostics.ProcessStartInfo $File, $Arguments
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = $enc; $psi.StandardErrorEncoding = $enc
        $p = [Diagnostics.Process]::Start($psi)
        $out = $p.StandardOutput.ReadToEndAsync(); $err = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($TimeoutSec * 1000)) {
            try { $p.Kill() } catch { }
            return "(did not finish in $TimeoutSec s)"
        }
        $text = $out.Result
        if ($err.Result) { $text += "`r`n[stderr]`r`n" + $err.Result }
        "$text`r`n(exit code $($p.ExitCode))"
    } catch { "(could not run: $($_.Exception.Message))" }
}

function Get-ReportSection([string]$Title, [scriptblock]$Body) {
    <#
    .SYNOPSIS
    One "==== Title ====" section of the text report; an error inside it is written as text and does not break the others.
    #>
    $text = try { (& $Body | Out-String -Width 220).TrimEnd() } catch { "(error: $($_.Exception.Message))" }
    "==== $Title ====`r`n$text`r`n"
}

function Get-SystemReportText {
    <#
    .SYNOPSIS
    Report sections about the PC: Windows, user and rights, hardware, MDM enrollment, UCPD.
    .OUTPUTS
    [string[]] sections.
    #>
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    Get-ReportSection 'Windows' {
        $os = Get-CimInstance Win32_OperatingSystem
        [ordered]@{
            'OS'                 = $os.Caption
            'Edition (EditionID)' = $cv.EditionID
            'Version'            = $cv.DisplayVersion
            'Build'              = "$($cv.CurrentBuildNumber).$($cv.UBR)"
            'Build lab'          = $cv.BuildLabEx
            'LMTweaker release'  = '{0} (known: {1}, supported: {2})' -f $script:WinInfo.Key, $script:WinInfo.Known, $script:WinInfo.Supported
            'Display language'   = (Get-UICulture).Name
            'Regional format'    = (Get-Culture).Name
            'LMTweaker language' = $script:L.Code
            'Installed'          = $os.InstallDate
            'Last boot'          = $os.LastBootUpTime
            'Explorer started'   = (Get-Process explorer -ErrorAction SilentlyContinue | Sort-Object StartTime | Select-Object -First 1).StartTime
            'Now'                = Get-Date
        } | Format-Table -HideTableHeaders -AutoSize
    }
    Get-ReportSection 'User' {
        $admin = (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        # WindowsIdentity.Groups does not list deny-only groups (UAC without elevation) — ask whoami
        $inAdmins = (Invoke-ReportCommand 'whoami.exe' '/groups' 15) -match 'S-1-5-32-544'
        [ordered]@{
            'User'                         = $id.Name
            'Running elevated'             = $admin
            'Member of Administrators'     = [bool]$inAdmins
            'User Account Control (EnableLUA)' = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue).EnableLUA
        } | Format-Table -HideTableHeaders -AutoSize
    }
    Get-ReportSection 'Computer' {
        $cs = Get-CimInstance Win32_ComputerSystem
        $types = @{ 0 = 'unspecified'; 1 = 'desktop'; 2 = 'laptop'; 3 = 'workstation'; 4 = 'server'; 5 = 'SOHO server'; 6 = 'appliance'; 7 = 'server'; 8 = 'tablet' }
        $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
        [ordered]@{
            'Computer name'    = $env:COMPUTERNAME
            'Manufacturer'     = $cs.Manufacturer
            'Model'            = $cs.Model
            'Type'             = $types[[int]$cs.PCSystemType]
            'Battery'          = [bool](Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
            'Virtual machine'  = ($cs.Model -match 'Virtual|VMware|KVM|QEMU' -or $cs.Manufacturer -match 'QEMU|Xen|innotek|Parallels')
            'CPU'              = $cpu.Name.Trim()
            'Memory, GB'       = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
            'Domain joined'    = $cs.PartOfDomain
            'Domain/workgroup' = $cs.Domain
        } | Format-Table -HideTableHeaders -AutoSize
    }
    Get-ReportSection 'Management (MDM)' {
        $enr = Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Enrollments' -ErrorAction SilentlyContinue | ForEach-Object {
            $e = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
            # Deploy/Cloud/Local Authority are built-in Windows entries present on every PC
            if (($e.ProviderID -or $e.UPN) -and $e.ProviderID -notmatch '^(Deploy|Cloud|Local) Authority$') { [pscustomobject]@{ Provider = $e.ProviderID; UPN = $e.UPN; State = $e.EnrollmentState } }
        }
        if ($enr) { $enr | Format-Table -AutoSize } else { 'no MDM enrollments' }
    }
    Get-ReportSection 'UCPD (User Choice Protection Driver)' {
        $svc = Get-CimInstance Win32_SystemDriver -Filter "Name='UCPD'" -ErrorAction SilentlyContinue
        $task = Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -match 'UCPD' } | Select-Object -First 1
        $widgets = Get-RegState 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests'
        [ordered]@{
            'Driver'           = if ($svc) { "$($svc.State), start: $($svc.StartMode)" } else { 'not found' }
            'UCPD task'        = if ($task) { "$($task.TaskPath)$($task.TaskName): $($task.State)" } else { 'not found' }
            'Widgets policy (AllowNewsAndInterests)' = if ($widgets.Exists) { "'$($widgets.Value)'" } else { '(none)' }
        } | Format-Table -HideTableHeaders -AutoSize
    }
}

function Get-VersionReportText {
    <#
    .SYNOPSIS
    Report section about the program itself: folder, git commit (if any), dates and hashes of all program files.
    #>
    Get-ReportSection 'LMTweaker' {
        "Folder: $ScriptDir"
        if (Test-Path -LiteralPath (Join-Path $ScriptDir '.git')) {
            $git = Get-Command git -ErrorAction SilentlyContinue
            if ($git) { Invoke-ReportCommand $git.Source "-C `"$ScriptDir`" log -1 --format=`"commit %h of %ci: %s`"" 15 ([Text.Encoding]::UTF8) }
        }
        $files = @(Get-ChildItem -LiteralPath $ScriptDir -File) + @(Get-ChildItem -LiteralPath $SrcDir, $TabsDir, $LangDir -File -Recurse -ErrorAction SilentlyContinue) |
                 Where-Object { $_.Extension -in '.ps1', '.cmd', '.json', '.xaml' }
        $files | ForEach-Object {
            [pscustomobject]@{
                File     = $_.FullName.Substring($ScriptDir.Length + 1)
                Modified = $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm')
                Size     = $_.Length
                SHA256   = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.Substring(0, 16)
            }
        } | Format-Table -AutoSize
        "Tweaks: $(@($tweaks).Count), apps: $(@($apps).Count)"
        "PowerShell: $($PSVersionTable.PSVersion)"
    }
}

function New-DiagReport {
    <#
    .SYNOPSIS
    Collects the diagnostic zip on the desktop.
    .DESCRIPTION
    Contents: system.txt, tweak and app lists, gpresult /r, dsregcmd /status, reg query of the Policies keys,
    logs, backup.json and settings.json. Temporary files are removed afterwards.
    .OUTPUTS
    [string] Path of the zip.
    #>
    $stamp = Get-Date -Format 'yyyyMMdd-HHmm'
    $work = Join-Path ([IO.Path]::GetTempPath()) "LMTweaker-report-$stamp-$PID"
    New-Item -ItemType Directory -Path $work -Force | Out-Null
    $utf8 = New-Object Text.UTF8Encoding $true
    $save = { param($Name, $Text) [IO.File]::WriteAllText((Join-Path $work $Name), [string]$Text, $utf8) }
    try {
        & $save 'README.txt' ("LMTweaker diagnostic report, $(Get-Date -Format 'yyyy-MM-dd HH:mm').`r`n" +
            "Contains the user and computer names, app package paths and applied policies (gpresult, reg query).`r`n" +
            "No passwords and no contents of user files.`r`n")
        & $save 'system.txt'      ((Get-VersionReportText) + "`r`n" + ((Get-SystemReportText) -join "`r`n"))
        & $save 'tweaks-list.txt' (Get-TweakListText)
        & $save 'apps-list.txt'   (Get-AppListText)
        & $save 'gpresult.txt'    (Invoke-ReportCommand 'gpresult.exe' '/r' 90)
        & $save 'dsregcmd.txt'    (Invoke-ReportCommand 'dsregcmd.exe' '/status' 30)
        & $save 'policies.txt'    ((@('HKLM\SOFTWARE\Policies', 'HKCU\Software\Policies',
                                       'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies', 'HKCU\Software\Microsoft\Windows\CurrentVersion\Policies') |
                                     ForEach-Object { "==== reg query $_ /s ====`r`n" + (Invoke-ReportCommand 'reg.exe' "query `"$_`" /s" 30) }) -join "`r`n`r`n")
        if (Test-Path -LiteralPath $LogDir) { Copy-Item -LiteralPath $LogDir -Destination (Join-Path $work 'logs') -Recurse -Force }
        foreach ($f in @($BackupFile, $SettingsFile)) {
            if (Test-Path -LiteralPath $f) { Copy-Item -LiteralPath $f -Destination $work }
        }
        $desktop = [Environment]::GetFolderPath('Desktop')
        if (-not $desktop -or -not (Test-Path -LiteralPath $desktop)) { $desktop = $env:USERPROFILE }
        $zip = Join-Path $desktop "LMTweaker-report-$env:COMPUTERNAME-$stamp.zip"
        if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
        Compress-Archive -Path (Join-Path $work '*') -DestinationPath $zip
        Write-FileLog (T 'log.reportDone' $zip)
        $zip
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}
