# Read-only presentation helpers. Engine mutations never use these caches.
$script:UiBrushCache=@{}
function Get-UiBrush([string]$Color){
    $key=$Color.ToUpperInvariant()
    if(-not $script:UiBrushCache.ContainsKey($key)){
        $brush=New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString($key))
        $brush.Freeze();$script:UiBrushCache[$key]=$brush
    }
    return $script:UiBrushCache[$key]
}
function New-UiRecordIndex([object[]]$Entries){
    $byTweak=@{};$byId=@{}
    foreach($entry in $Entries){
        if(-not $entry.TweakId){continue}
        $id=[string]$entry.TweakId
        if(-not $byTweak.ContainsKey($id)){$byTweak[$id]=New-Object 'System.Collections.Generic.List[object]'}
        $byTweak[$id].Add($entry)
        if($entry.Id){$byId[[string]$entry.Id]=$entry}
    }
    return @{ByTweak=$byTweak;ById=$byId;Count=$Entries.Count;TweakCount=$byTweak.Count}
}
function Get-UiLastActivity([object[]]$Entries){
    for($i=$Entries.Count-1;$i -ge 0;$i--){
        $stamp=[datetime]::MinValue
        if($Entries[$i].Action -and [datetime]::TryParse([string]$Entries[$i].Timestamp,[ref]$stamp)){
            return @{Action=[string]$Entries[$i].Action;Time=$stamp.ToString('HH:mm');Result=[string]$Entries[$i].Result}
        }
    }
    return $null
}
function Get-UiColumns([double]$Width,[double]$Minimum,[int]$Maximum){
    if($Minimum -le 0 -or $Maximum -lt 1){throw 'Invalid responsive layout bounds'}
    return [math]::Max(1,[math]::Min($Maximum,[math]::Floor($Width/$Minimum)))
}
