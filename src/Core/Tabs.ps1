# Tabs: one file per tab, tabs\NN-<Id>.json. NN sets the order of tabs in the window.
# { "Id": "privacy", "Type": "tweaks" | "apps", "Risky": true (optional), "Items": [ ... ] }
# Every loaded item gets a Category property equal to the tab Id; items of a Risky tab also get Risky = true
# (the window asks for confirmation before applying them, the command line needs -AcceptRisk).

function Import-Tabs {
    <#
    .SYNOPSIS
    Loads all tab files from $TabsDir in file name order.
    .OUTPUTS
    [pscustomobject[]] @{ Id; Type; Items } — items already carry Category.
    #>
    foreach ($f in @(Get-ChildItem -LiteralPath $TabsDir -Filter '*.json' | Sort-Object Name)) {
        try { $tab = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json }
        catch { throw (T 'err.tabFile' $f.Name $_.Exception.Message) }
        foreach ($item in @($tab.Items)) {
            $item | Add-Member -NotePropertyName Category -NotePropertyValue $tab.Id -Force
            if ($tab.Risky) { $item | Add-Member -NotePropertyName Risky -NotePropertyValue $true -Force }
        }
        $tab
    }
}

function Import-Tweaks {
    <#
    .SYNOPSIS
    All tweaks from tabs of type "tweaks", in tab order.
    #>
    @(Import-Tabs | Where-Object Type -eq 'tweaks' | ForEach-Object { $_.Items })
}

function Import-Apps {
    <#
    .SYNOPSIS
    All built-in apps from tabs of type "apps", in tab order.
    #>
    @(Import-Tabs | Where-Object Type -eq 'apps' | ForEach-Object { $_.Items })
}
