# Light and dark theme. The XAML uses DynamicResource brushes; Update-Theme replaces them in the window resources.

$script:Palettes = @{
    Light = @{
        BgBrush = '#F3F3F3'; PanelBrush = '#FFFFFF'; LineBrush = '#E0E0E0'; FgBrush = '#1B1B1B'; SubFgBrush = '#616161'
        ControlBrush = '#FBFBFB'; HoverBrush = '#EDEDED'; PendingBrush = '#FFF4CE'; AccentBrush = '#0067C0'
        AccentHoverBrush = '#1975C5'; AccentFgBrush = '#FFFFFF'; LogBrush = '#FAFAFA'; ScrollBrush = '#C2C2C2'
        FailBrush = '#FDE7E9'; FailFgBrush = '#C42B1C'
    }
    Dark  = @{
        BgBrush = '#202020'; PanelBrush = '#2B2B2B'; LineBrush = '#3D3D3D'; FgBrush = '#F2F2F2'; SubFgBrush = '#A8A8A8'
        ControlBrush = '#2D2D2D'; HoverBrush = '#3A3A3A'; PendingBrush = '#4A3F17'; AccentBrush = '#4CC2FF'
        AccentHoverBrush = '#6CCBFF'; AccentFgBrush = '#000000'; LogBrush = '#1C1C1C'; ScrollBrush = '#5A5A5A'
        FailBrush = '#4A2328'; FailFgBrush = '#FF99A4'
    }
}

function Get-SystemDark {
    <#
    .SYNOPSIS
    True if Windows apps use the dark theme (AppsUseLightTheme = 0).
    #>
    $v = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction SilentlyContinue
    ($null -ne $v) -and ($v.AppsUseLightTheme -eq 0)
}

function Update-Theme([switch]$Force) {
    <#
    .SYNOPSIS
    Applies the chosen theme (System / Light / Dark) to the window brushes and the title bar.
    .PARAMETER Force
    Repaint even if the effective theme did not change.
    #>
    $dark = switch ($script:Settings.Theme) { 'Dark' { $true } 'Light' { $false } default { Get-SystemDark } }
    if (-not $Force -and $dark -eq $script:ShownDark) { return }
    $script:ShownDark = $dark
    $pal = if ($dark) { $script:Palettes.Dark } else { $script:Palettes.Light }
    foreach ($k in $pal.Keys) {
        $window.Resources[$k] = [Windows.Media.Brush]$script:BrushConv.ConvertFromString($pal[$k])
    }
    Set-TitleBarDark $dark
}

function Initialize-Theme {
    <#
    .SYNOPSIS
    Sets up the theme: marks the saved choice, wires the theme buttons and starts watching the Windows theme.
    .DESCRIPTION
    In "System" mode a timer re-checks the Windows theme every 2 seconds and repaints when it changes.
    #>
    if ($Theme) { $script:Settings.Theme = $Theme }
    $script:ShownDark = $null
    $script:BrushConv = New-Object Windows.Media.BrushConverter

    switch ($script:Settings.Theme) {
        'Light' { $ui.ThemeLight.IsChecked = $true }
        'Dark'  { $ui.ThemeDark.IsChecked = $true }
        default { $ui.ThemeSystem.IsChecked = $true }
    }
    foreach ($pair in @(@($ui.ThemeSystem, 'System'), @($ui.ThemeLight, 'Light'), @($ui.ThemeDark, 'Dark'))) {
        $pair[0].Tag = $pair[1]
        $pair[0].Add_Checked({
            param($sender)
            $script:Settings.Theme = $sender.Tag
            Save-Settings
            Update-Theme
        })
    }

    $window.Add_SourceInitialized({ Update-Theme -Force })
    $script:ThemeTimer = New-Object Windows.Threading.DispatcherTimer
    $script:ThemeTimer.Interval = [TimeSpan]::FromSeconds(2)
    $script:ThemeTimer.Add_Tick({ if ($script:Settings.Theme -eq 'System') { Update-Theme } })
    $script:ThemeTimer.Start()
    $window.Add_Closed({ $script:ThemeTimer.Stop() })
    Update-Theme -Force
}
