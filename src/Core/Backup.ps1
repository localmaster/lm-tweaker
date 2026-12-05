# backup.json: previous values of every applied tweak ("<tweak id>") and package data of removed apps ("app:<package name>").
# Uses script variable $BackupFile.

function Read-Backup {
    <#
    .SYNOPSIS
    Reads backup.json.
    .OUTPUTS
    [hashtable] key -> array of saved records; empty if there is no file.
    #>
    if (Test-Path -LiteralPath $BackupFile) {
        $obj = Get-Content -LiteralPath $BackupFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $h = @{}
        foreach ($prop in $obj.PSObject.Properties) { $h[$prop.Name] = @($prop.Value) }
        return $h
    }
    @{}
}

function Save-Backup([hashtable]$Backup) {
    <#
    .SYNOPSIS
    Writes the backup table to backup.json with sorted keys.
    #>
    $dir = Split-Path -Parent $BackupFile
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    $ordered = [ordered]@{}
    foreach ($k in ($Backup.Keys | Sort-Object)) { $ordered[$k] = $Backup[$k] }
    # Out-File in 5.1 writes UTF-8 with BOM, ConvertFrom-Json reads it fine
    ($ordered | ConvertTo-Json -Depth 6) | Out-File -LiteralPath $BackupFile -Encoding utf8
}
