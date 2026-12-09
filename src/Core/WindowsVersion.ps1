# Windows version detection. The result is kept in $script:WinInfo (set by the launcher at start).
# Tweaks may carry MinBuild / MaxBuild (inclusive): a tweak outside the range is shown disabled and is not applied.

# Known releases by build number. Windows 11 starts at build 22000; the registry ProductName still says "Windows 10".
# A plain hashtable on purpose: an [ordered] one indexed with an [int] returns the item at that position, not by key.
$script:WindowsReleases = @{
    19041 = @{ Major = 10; Version = '2004' }
    19042 = @{ Major = 10; Version = '20H2' }
    19043 = @{ Major = 10; Version = '21H1' }
    19044 = @{ Major = 10; Version = '21H2' }
    19045 = @{ Major = 10; Version = '22H2' }
    22000 = @{ Major = 11; Version = '21H2' }
    22621 = @{ Major = 11; Version = '22H2' }
    22631 = @{ Major = 11; Version = '23H2' }
    26100 = @{ Major = 11; Version = '24H2' }
    26200 = @{ Major = 11; Version = '25H2' }
    26300 = @{ Major = 11; Version = '26H2' }
    28000 = @{ Major = 11; Version = '26H1' }
}

function ConvertTo-WindowsInfo {
    <#
    .SYNOPSIS
    Builds the Windows description from the values of HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion.
    .DESCRIPTION
    Separate from Get-WindowsInfo so that it can be checked with any set of values (other builds, Server).
    .PARAMETER CurrentVersion
    An object with CurrentBuildNumber, UBR, DisplayVersion, ReleaseId, EditionID, ProductName, InstallationType.
    .OUTPUTS
    [pscustomobject] Product, Major, Version, Build, UBR, Edition, IsServer, Known, Supported, Key, Text.
    #>
    param($CurrentVersion)
    $build = [int]$CurrentVersion.CurrentBuildNumber
    $known = $script:WindowsReleases.ContainsKey($build)
    $major = if ($known) { $script:WindowsReleases[$build].Major } elseif ($build -ge 22000) { 11 } else { 10 }
    # DisplayVersion (20H2 and later) is the most exact; ReleaseId for old Windows 10; the table as the last resort
    $version = $CurrentVersion.DisplayVersion
    if (-not $version) { $version = $CurrentVersion.ReleaseId }
    if (-not $version -and $known) { $version = $script:WindowsReleases[$build].Version }
    if (-not $version) { $version = '?' }
    $isServer = $CurrentVersion.InstallationType -and $CurrentVersion.InstallationType -ne 'Client'
    $product = [string]$CurrentVersion.ProductName
    if ($major -eq 11) { $product = $product -replace 'Windows 10', 'Windows 11' }
    if (-not $product) { $product = "Windows $major" }
    [pscustomobject]@{
        Product   = $product
        Major     = $major
        Version   = $version
        Build     = $build
        UBR       = [int]$CurrentVersion.UBR
        Edition   = [string]$CurrentVersion.EditionID
        IsServer  = [bool]$isServer
        Known     = $known
        # Windows 10 from 2004 and every Windows 11, client editions only
        Supported = (-not $isServer) -and $build -ge 19041
        Key       = $(if ($isServer) { "server-$version" } else { 'win{0}-{1}' -f $major, $version }).ToLower()
        Text      = '{0} {1} ({2}.{3})' -f $product, $version, $build, [int]$CurrentVersion.UBR
    }
}

function Get-WindowsInfo {
    <#
    .SYNOPSIS
    Detects the installed Windows: product and edition, version (22H2, 24H2, ...), build, release key.
    .OUTPUTS
    See ConvertTo-WindowsInfo.
    .EXAMPLE
    (Get-WindowsInfo).Key     # win11-26h2
    #>
    ConvertTo-WindowsInfo (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue)
}

function Get-ReleaseName([int]$Build, [switch]$Max) {
    <#
    .SYNOPSIS
    Name of the known release for a build bound, for example "11 24H2".
    .DESCRIPTION
    A lower bound names the first known release at or above the build, an upper bound (-Max) the last one at or below it.
    A build with no known release on that side is named by its number.
    #>
    $keys = @($script:WindowsReleases.Keys | Sort-Object)
    $hit = if ($Max) { $keys | Where-Object { $_ -le $Build } | Select-Object -Last 1 }
           else      { $keys | Where-Object { $_ -ge $Build } | Select-Object -First 1 }
    if ($null -eq $hit) { return [string]$Build }
    '{0} {1}' -f $script:WindowsReleases[$hit].Major, $script:WindowsReleases[$hit].Version
}

function Test-ItemSupported($Item, $Info = $script:WinInfo) {
    <#
    .SYNOPSIS
    True if the Windows build fits the item's MinBuild and MaxBuild (both optional and inclusive).
    .PARAMETER Info
    The Windows description (Get-WindowsInfo); the installed Windows by default.
    #>
    if ($null -eq $Info) { return $true }
    if ($Item.MinBuild -and $Info.Build -lt [int]$Item.MinBuild) { return $false }
    if ($Item.MaxBuild -and $Info.Build -gt [int]$Item.MaxBuild) { return $false }
    $true
}

function Get-SupportText($Item) {
    <#
    .SYNOPSIS
    The Windows versions an item is for, localized: "Windows 11 24H2 and later", "up to Windows 10 22H2", ...
    .OUTPUTS
    [string] empty when the item has no limits.
    #>
    $min = if ($Item.MinBuild) { Get-ReleaseName ([int]$Item.MinBuild) } else { $null }
    $max = if ($Item.MaxBuild) { Get-ReleaseName ([int]$Item.MaxBuild) -Max } else { $null }
    if ($min -and $max) { return (T 'ver.range' $min $max) }
    if ($min) { return (T 'ver.min' $min) }
    if ($max) { return (T 'ver.max' $max) }
    ''
}
