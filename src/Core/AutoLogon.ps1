# Automatic sign-in (tweak "auto-logon"): Winlogon values in the registry plus the password in the LSA store.
# The password goes to the LSA secret DefaultPassword, as netplwiz and Sysinternals Autologon do; it is never written
# to the registry as plain text, never logged and never kept in backup.json.

if (-not ('LMTweaker.AutoLogonNative' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace LMTweaker {
    public static class AutoLogonNative {
        [StructLayout(LayoutKind.Sequential)]
        struct LSA_UNICODE_STRING { public ushort Length; public ushort MaximumLength; public IntPtr Buffer; }

        [StructLayout(LayoutKind.Sequential)]
        struct LSA_OBJECT_ATTRIBUTES {
            public int Length; public IntPtr RootDirectory; public IntPtr ObjectName; public uint Attributes;
            public IntPtr SecurityDescriptor; public IntPtr SecurityQualityOfService;
        }

        [DllImport("advapi32.dll")]
        static extern uint LsaOpenPolicy(IntPtr systemName, ref LSA_OBJECT_ATTRIBUTES attributes, uint access, out IntPtr policy);
        [DllImport("advapi32.dll")]
        static extern uint LsaStorePrivateData(IntPtr policy, ref LSA_UNICODE_STRING keyName, IntPtr privateData);
        [DllImport("advapi32.dll")]
        static extern uint LsaClose(IntPtr policy);
        [DllImport("advapi32.dll")]
        static extern int LsaNtStatusToWinError(uint status);
        [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern bool LogonUserW(string user, string domain, IntPtr password, int logonType, int provider, out IntPtr token);
        [DllImport("kernel32.dll")]
        static extern bool CloseHandle(IntPtr handle);

        const uint POLICY_CREATE_SECRET = 0x20;

        // Stores the secret (password: a pointer to UTF-16 text, length in characters), or deletes it when password is IntPtr.Zero.
        // Returns 0 or a Win32 error code.
        public static int StoreSecret(string name, IntPtr password, int length) {
            var attributes = new LSA_OBJECT_ATTRIBUTES();
            attributes.Length = Marshal.SizeOf(typeof(LSA_OBJECT_ATTRIBUTES));
            IntPtr policy;
            uint status = LsaOpenPolicy(IntPtr.Zero, ref attributes, POLICY_CREATE_SECRET, out policy);
            if (status != 0) return LsaNtStatusToWinError(status);
            IntPtr keyBuffer = Marshal.StringToHGlobalUni(name);
            IntPtr data = IntPtr.Zero;
            try {
                var key = new LSA_UNICODE_STRING();
                key.Buffer = keyBuffer; key.Length = (ushort)(name.Length * 2); key.MaximumLength = (ushort)(name.Length * 2 + 2);
                if (password != IntPtr.Zero) {
                    var value = new LSA_UNICODE_STRING();
                    value.Buffer = password; value.Length = (ushort)(length * 2); value.MaximumLength = (ushort)(length * 2);
                    data = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(LSA_UNICODE_STRING)));
                    Marshal.StructureToPtr(value, data, false);
                }
                status = LsaStorePrivateData(policy, ref key, data);
                return status == 0 ? 0 : LsaNtStatusToWinError(status);
            } finally {
                if (data != IntPtr.Zero) Marshal.FreeHGlobal(data);
                Marshal.FreeHGlobal(keyBuffer);
                LsaClose(policy);
            }
        }

        // Checks the password with an interactive logon. Returns 0 or a Win32 error code.
        public static int CheckPassword(string user, string domain, IntPtr password) {
            IntPtr token;
            if (!LogonUserW(user, domain, password, 2, 0, out token)) return Marshal.GetLastWin32Error();
            CloseHandle(token);
            return 0;
        }
    }
}
'@
}

$script:WinlogonKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'

function Split-LogonName([string]$Name) {
    <#
    .SYNOPSIS
    Splits "DOMAIN\user" into user and domain. A bare e-mail is a Microsoft account; a bare name is a local account.
    .OUTPUTS
    [pscustomobject] @{ User; Domain }
    #>
    $Name = $Name.Trim()
    if ($Name -match '^([^\\]+)\\(.+)$') { return [pscustomobject]@{ User = $Matches[2]; Domain = $Matches[1] } }
    if ($Name -like '*@*') { return [pscustomobject]@{ User = $Name; Domain = 'MicrosoftAccount' } }
    [pscustomobject]@{ User = $Name; Domain = $env:COMPUTERNAME }
}

function Get-AutoLogonDefaultName {
    <#
    .SYNOPSIS
    The account to offer for automatic sign-in: the user signed in at the console (not the elevated admin),
    in the form "MicrosoftAccount\e-mail" for a Microsoft account and "COMPUTER\name" for a local one.
    #>
    $name = try { (Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).UserName } catch { $null }
    if (-not $name) { $name = [Security.Principal.WindowsIdentity]::GetCurrent().Name }
    try {
        $sid = (New-Object Security.Principal.NTAccount $name).Translate([Security.Principal.SecurityIdentifier]).Value
        $key = [Microsoft.Win32.Registry]::Users.OpenSubKey("$sid\Software\Microsoft\IdentityCRL\UserExtendedProperties")
        if ($key) {
            try { $mail = $key.GetSubKeyNames() | Where-Object { $_ -like '*@*' } | Select-Object -First 1 } finally { $key.Close() }
            if ($mail) { return "MicrosoftAccount\$mail" }
        }
    } catch { }
    $name
}

function Invoke-WithPlainPassword([Security.SecureString]$Password, [scriptblock]$Action) {
    <#
    .SYNOPSIS
    Runs Action with $ptr (unmanaged UTF-16 copy of the password) and $len; the copy is zeroed and freed afterwards.
    #>
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToGlobalAllocUnicode($Password)
    $len = $Password.Length
    try { & $Action } finally { [Runtime.InteropServices.Marshal]::ZeroFreeGlobalAllocUnicode($ptr) }
}

function Test-AutoLogonCredential($Logon) {
    <#
    .SYNOPSIS
    Checks the account and password. Returns $null if they are right (or the password is empty), else the reason.
    .PARAMETER Logon
    @{ User; Domain; Password = [SecureString] }
    #>
    if (-not $Logon.Password -or $Logon.Password.Length -eq 0) { return $null }
    $code = Invoke-WithPlainPassword $Logon.Password { [LMTweaker.AutoLogonNative]::CheckPassword($Logon.User, $Logon.Domain, $ptr) }
    if ($code) { return (New-Object ComponentModel.Win32Exception $code).Message }
    $null
}

function Set-AutoLogonSecret([Security.SecureString]$Password) {
    <#
    .SYNOPSIS
    Saves the password to the LSA secret DefaultPassword; an empty or missing password deletes the secret.
    #>
    if ($Password -and $Password.Length) {
        $code = Invoke-WithPlainPassword $Password { [LMTweaker.AutoLogonNative]::StoreSecret('DefaultPassword', $ptr, $len) }
        if ($code) { throw (T 'err.lsa' (New-Object ComponentModel.Win32Exception $code).Message) }
        Write-FileLog (T 'log.logonSecretSaved')
    } else {
        # 2 = the secret does not exist: nothing to delete
        $code = [LMTweaker.AutoLogonNative]::StoreSecret('DefaultPassword', [IntPtr]::Zero, 0)
        if ($code -and $code -ne 2) { throw (T 'err.lsa' (New-Object ComponentModel.Win32Exception $code).Message) }
        Write-FileLog (T 'log.logonSecretCleared')
    }
}

function Test-AutoLogonEnabled {
    <#
    .SYNOPSIS
    True if Windows signs in automatically: AutoAdminLogon = 1 and an account is set.
    #>
    $on = Get-RegState $script:WinlogonKey 'AutoAdminLogon'
    $user = Get-RegState $script:WinlogonKey 'DefaultUserName'
    [string]$on.Value -eq '1' -and [bool]$user.Value
}

function Get-AutoLogonState {
    <#
    .SYNOPSIS
    The account names Winlogon remembers (they are also shown on the sign-in screen), as JSON for backup.json.
    The password is not part of it.
    #>
    $state = [ordered]@{}
    foreach ($n in 'DefaultUserName', 'DefaultDomainName') {
        $s = Get-RegState $script:WinlogonKey $n
        $state[$n] = if ($s.Exists) { [string]$s.Value } else { $null }
    }
    $state | ConvertTo-Json -Compress
}

function Enable-AutoLogon($Logon) {
    <#
    .SYNOPSIS
    Turns automatic sign-in on for the account in Logon (@{ User; Domain; Password = [SecureString] }).
    .DESCRIPTION
    Removes a plain-text DefaultPassword from the registry and AutoLogonCount (it turns automatic sign-in off
    after N sign-ins), so only the LSA store holds the password.
    #>
    if (-not $Logon -or -not $Logon.User) { throw (T 'err.logonUser') }
    Set-AutoLogonSecret $Logon.Password
    Remove-RegValue $script:WinlogonKey 'DefaultPassword'
    Remove-RegValue $script:WinlogonKey 'AutoLogonCount'
    Set-RegValue $script:WinlogonKey 'DefaultUserName' 'String' $Logon.User
    Set-RegValue $script:WinlogonKey 'DefaultDomainName' 'String' $Logon.Domain
    Set-RegValue $script:WinlogonKey 'AutoAdminLogon' 'String' '1'
}

function Disable-AutoLogon([string]$State) {
    <#
    .SYNOPSIS
    Turns automatic sign-in off and deletes the stored password.
    .PARAMETER State
    JSON from Get-AutoLogonState: the account names to put back. Without it the names stay as they are.
    #>
    Set-RegValue $script:WinlogonKey 'AutoAdminLogon' 'String' '0'
    Set-AutoLogonSecret $null
    Remove-RegValue $script:WinlogonKey 'DefaultPassword'
    Remove-RegValue $script:WinlogonKey 'AutoLogonCount'
    if ($State) {
        $saved = $State | ConvertFrom-Json
        foreach ($n in 'DefaultUserName', 'DefaultDomainName') {
            if ($null -eq $saved.$n) { Remove-RegValue $script:WinlogonKey $n }
            else { Set-RegValue $script:WinlogonKey $n 'String' $saved.$n }
        }
    }
}
