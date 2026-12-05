# Interface languages: lang\<code>.json with Language (own name), Strings, Categories, Tweaks, Apps.
# English (en) is the main language and the fallback for missing texts; after it comes the key itself.
# Uses script variables: $LangDir, $Lang (parameter), $script:Settings; sets $script:L and $script:LangFallback.

function ConvertTo-Hash($Obj) {
    <#
    .SYNOPSIS
    Converts the top level of a PSCustomObject (from ConvertFrom-Json) to a hashtable for fast lookups.
    #>
    $h = @{}
    if ($Obj) { foreach ($p in $Obj.PSObject.Properties) { $h[$p.Name] = $p.Value } }
    $h
}

function Import-LangFile([string]$Code) {
    <#
    .SYNOPSIS
    Loads lang\<Code>.json.
    .OUTPUTS
    [hashtable] @{ Code; Name; Strings; Categories; Tweaks; Apps }, or $null if there is no such file.
    #>
    $file = Join-Path $LangDir "$Code.json"
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    $o = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
    @{
        Code = $Code; Name = [string]$o.Language
        Strings = ConvertTo-Hash $o.Strings; Categories = ConvertTo-Hash $o.Categories
        Tweaks = ConvertTo-Hash $o.Tweaks; Apps = ConvertTo-Hash $o.Apps
    }
}

function Get-Languages {
    <#
    .SYNOPSIS
    Lists the available languages: every lang\*.json file.
    .OUTPUTS
    [ordered] code -> the language's own name; English first, then by code.
    #>
    $list = [ordered]@{}
    $files = @(Get-ChildItem -LiteralPath $LangDir -Filter '*.json' -ErrorAction SilentlyContinue |
               Sort-Object @{ e = { $_.BaseName -ne 'en' } }, BaseName)
    foreach ($f in $files) {
        try { $list[$f.BaseName] = [string](Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json).Language }
        catch { }
    }
    $list
}

function Resolve-Language {
    <#
    .SYNOPSIS
    Chooses the language code to use.
    .DESCRIPTION
    Order: -Lang parameter, the saved choice, the Windows display language, English.
    The choice is saved only when the user changes the language in the window (see Initialize-LanguageList).
    An unknown -Lang gives a warning and falls through to the next source.
    #>
    $available = Get-Languages
    foreach ($c in @($Lang, $script:Settings.Language)) {
        if ($c -and $available.Contains($c)) { return $c }
    }
    if ($Lang) { Write-Warning "Language '$Lang' not found in $LangDir; available: $(@($available.Keys) -join ', ')" }
    $system = (Get-UICulture).TwoLetterISOLanguageName
    if ($available.Contains($system)) { return $system }
    'en'
}

function Set-Language([string]$Code) {
    <#
    .SYNOPSIS
    Makes the language current: loads it into $script:L and English into $script:LangFallback.
    .DESCRIPTION
    A missing language file falls back to English; a missing English file to an empty table (keys are shown).
    #>
    $script:LangFallback = Import-LangFile 'en'
    if (-not $script:LangFallback) { $script:LangFallback = @{ Code = 'en'; Name = 'English'; Strings = @{}; Categories = @{}; Tweaks = @{}; Apps = @{} } }
    $script:L = if ($Code -eq 'en') { $script:LangFallback } else { Import-LangFile $Code }
    if (-not $script:L) { $script:L = $script:LangFallback }
}

function T([string]$Key) {
    <#
    .SYNOPSIS
    Returns the localized string for a key; extra arguments fill the {0}, {1}, ... placeholders.
    .EXAMPLE
    T 'log.summary' 3 5     # "Result: applied 3 of 5"
    #>
    $s = $script:L.Strings[$Key]
    if (-not $s) { $s = $script:LangFallback.Strings[$Key] }
    if (-not $s) { $s = $Key }
    if ($args.Count) { $s -f $args } else { $s }
}

function Get-ItemText([string]$Section, [string]$Id, [string]$Field) {
    <#
    .SYNOPSIS
    Returns a text of a tweak or app (Section 'Tweaks' or 'Apps') in the current language, else in English, else $null.
    #>
    foreach ($l in @($script:L, $script:LangFallback)) {
        $item = $l[$Section][$Id]
        if ($item -and $item.$Field) { return [string]$item.$Field }
    }
    $null
}

function Get-TweakName($Tweak) {
    <#
    .SYNOPSIS
    Display name of a tweak; its Id if no language has a name.
    #>
    $n = Get-ItemText 'Tweaks' $Tweak.Id 'Name'
    if ($n) { $n } else { $Tweak.Id }
}

function Get-TweakDescription($Tweak) {
    <#
    .SYNOPSIS
    Description of a tweak (empty string if there is none).
    #>
    [string](Get-ItemText 'Tweaks' $Tweak.Id 'Description')
}

function Get-AppName($App) {
    <#
    .SYNOPSIS
    Display name of a built-in app; its package name if no language has a name.
    #>
    $n = Get-ItemText 'Apps' $App.Name 'DisplayName'
    if ($n) { $n } else { $App.Name }
}

function Get-AppDescription($App) {
    <#
    .SYNOPSIS
    Description of a built-in app (empty string if there is none).
    #>
    [string](Get-ItemText 'Apps' $App.Name 'Description')
}

function Get-CategoryName([string]$Key) {
    <#
    .SYNOPSIS
    Display name of a tab by its Id (tabs\NN-<Id>.json); the Id itself if no language has a name.
    #>
    foreach ($l in @($script:L, $script:LangFallback)) { if ($l.Categories[$Key]) { return [string]$l.Categories[$Key] } }
    $Key
}
