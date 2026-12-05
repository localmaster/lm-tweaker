# Dialogs for tweaks that need data from the user before they are applied ("Input" in the tab file).

function Request-TweakInput($Tweak) {
    <#
    .SYNOPSIS
    Asks the user for what the tweak needs. Returns the data for Invoke-TweakApply, or $null if the user cancelled.
    #>
    switch ($Tweak.Input) {
        'logon' { return Show-LogonDialog }
        default { throw (T 'err.inputUnknown' $Tweak.Input) }
    }
}

function Show-LogonDialog {
    <#
    .SYNOPSIS
    Asks for the account and password for automatic sign-in and checks them.
    .OUTPUTS
    @{ User; Domain; Password = [SecureString] }, or $null if cancelled.
    .DESCRIPTION
    The window uses the brushes and styles of the main window. If the password check fails, the user may still
    go on (a Microsoft account, for example, may not be checkable offline).
    #>
    [xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="460" SizeToContent="Height" ResizeMode="NoResize" WindowStartupLocation="CenterOwner"
        ShowInTaskbar="False" Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}"
        FontFamily="Segoe UI" FontSize="13">
  <Window.Resources>
    <Style TargetType="PasswordBox">
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="Background" Value="{DynamicResource ControlBrush}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource LineBrush}"/>
      <Setter Property="CaretBrush" Value="{DynamicResource FgBrush}"/>
      <Setter Property="SelectionBrush" Value="{DynamicResource AccentBrush}"/>
      <Setter Property="Padding" Value="6,4"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="PasswordBox">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="1" CornerRadius="4">
              <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <StackPanel Margin="20,16,20,16">
    <TextBlock x:Name="IntroText" TextWrapping="Wrap" Margin="0,0,0,14"/>
    <TextBlock x:Name="UserLabel" FontWeight="SemiBold" Margin="0,0,0,4"/>
    <TextBox x:Name="UserBox"/>
    <TextBlock x:Name="UserHint" TextWrapping="Wrap" FontSize="12" Foreground="{DynamicResource SubFgBrush}" Margin="0,4,0,12"/>
    <TextBlock x:Name="PasswordLabel" FontWeight="SemiBold" Margin="0,0,0,4"/>
    <PasswordBox x:Name="PasswordBox"/>
    <TextBlock x:Name="PasswordHint" TextWrapping="Wrap" FontSize="12" Foreground="{DynamicResource SubFgBrush}" Margin="0,4,0,16"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
      <Button x:Name="OkBtn" Style="{DynamicResource PrimaryButton}" Padding="16,4" MinWidth="96" IsDefault="True"/>
      <Button x:Name="CancelBtn" Padding="16,4" MinWidth="96" Margin="8,0,0,0" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
    $dlg = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
    $dlg.Resources.MergedDictionaries.Add($window.Resources)
    $dlg.Owner = $window
    $dlg.Title = T 'logon.title'
    $c = @{}
    foreach ($n in 'IntroText', 'UserLabel', 'UserBox', 'UserHint', 'PasswordLabel', 'PasswordBox', 'PasswordHint', 'OkBtn', 'CancelBtn') { $c[$n] = $dlg.FindName($n) }
    $c.IntroText.Text = T 'logon.intro'
    $c.UserLabel.Text = T 'logon.user'
    $c.UserHint.Text = T 'logon.userHint'
    $c.PasswordLabel.Text = T 'logon.password'
    $c.PasswordHint.Text = T 'logon.passwordHint'
    $c.OkBtn.Content = T 'logon.ok'
    $c.CancelBtn.Content = T 'logon.cancel'
    $c.UserBox.Text = Get-AutoLogonDefaultName
    $dlg.Add_SourceInitialized({
        $hwnd = (New-Object Windows.Interop.WindowInteropHelper $dlg).Handle
        $v = [int][bool]$script:ShownDark
        [void][LMTweaker.Native]::DwmSetWindowAttribute($hwnd, 20, [ref]$v, 4)
    })
    $dlg.Add_ContentRendered({ [void]$c.PasswordBox.Focus() })
    $script:LogonResult = $null
    $c.OkBtn.Add_Click({
        if (-not $c.UserBox.Text.Trim()) { [void]$c.UserBox.Focus(); return }
        $logon = Split-LogonName $c.UserBox.Text
        $logon | Add-Member -NotePropertyName Password -NotePropertyValue $c.PasswordBox.SecurePassword.Copy()
        $dlg.Cursor = [Windows.Input.Cursors]::Wait
        $problem = Test-AutoLogonCredential $logon
        $dlg.Cursor = $null
        if ($problem) {
            $answer = [Windows.MessageBox]::Show($dlg, (T 'logon.checkFailed' $problem), 'LMTweaker', 'YesNo', 'Warning')
            if ($answer -ne 'Yes') { $logon.Password.Dispose(); [void]$c.PasswordBox.Focus(); return }
        }
        $script:LogonResult = $logon
        $dlg.DialogResult = $true
    })
    [void]$dlg.ShowDialog()
    $c.PasswordBox.Clear()
    $result = $script:LogonResult
    $script:LogonResult = $null
    $result
}
