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

$script:Themes = [ordered]@{
    IsoGold = @{
        Name='IsoGold'; Label='ISO Gold'; IsLight=$false; UseBackdrop=$false
        Bg='#0B0F14'; Panel='#11171E'; Card='#171F29'
        Accent='#E4C37C'; AccentHi='#F3D99E'; Accent2='#AD925A'
        Text='#F2F5F9'; TextDim='#A5B0BE'; TextFaint='#7D8B9C'
        Hover='#202B38'; Fill1='#11171E'; Divider='#2B3848'; HoverCard='#202B38'
        TrackOff='#202B38'; TrackBorder='#485B70'; ComboPop='#11171E'; ComboItemHover='#263647'
    }
    Win11Dark = @{
        Name='Win11Dark'; Label='Win11 Dark'; IsLight=$false; UseBackdrop=$true
        Bg='#D90E1218'; Panel='#E6161B24'; Card='#CC1C2330'
        Accent='#60CDFF'; AccentHi='#99E0FF'; Accent2='#3B9ED6'
        Text='#F3F6FA'; TextDim='#AAB6C5'; TextFaint='#7B899B'
        Hover='#252E3E'; Fill1='#CC141922'; Divider='#33FFFFFF'; HoverCard='#E6242E3F'
        TrackOff='#242E3F'; TrackBorder='#495B75'; ComboPop='#161B24'; ComboItemHover='#273347'
    }
    FluentGlass = @{
        Name='FluentGlass'; Label='Fluent Glass'; IsLight=$false; UseBackdrop=$true
        Bg='#A6090D12'; Panel='#BF111822'; Card='#B816202C'
        Accent='#60CDFF'; AccentHi='#A6E3FF'; Accent2='#3B9ED6'
        Text='#F5F8FC'; TextDim='#B4C0CF'; TextFaint='#8392A5'
        Hover='#CC243040'; Fill1='#B8121923'; Divider='#38FFFFFF'; HoverCard='#D4222D3D'
        TrackOff='#263242'; TrackBorder='#4E617B'; ComboPop='#131B26'; ComboItemHover='#263345'
    }
    Win11Light = @{
        Name='Win11Light'; Label='Win11 Light'; IsLight=$true; UseBackdrop=$true
        Bg='#E6F3F5F8'; Panel='#F2FFFFFF'; Card='#E8FFFFFF'
        Accent='#005FB8'; AccentHi='#0078D4'; Accent2='#004C94'
        Text='#181C22'; TextDim='#4B5563'; TextFaint='#6B7280'
        Hover='#E6ECF4'; Fill1='#DDEAEFF5'; Divider='#CBD5E1'; HoverCard='#F5E9EFF7'
        TrackOff='#D8E0EA'; TrackBorder='#94A3B8'; ComboPop='#FFFFFF'; ComboItemHover='#E6EFFA'
    }
}

function Get-ThemeConfigPath {
    if ($script:IsConsolidated) {
        $dir = Join-Path $env:LOCALAPPDATA 'IsometryProtocol'
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        return (Join-Path $dir 'theme.txt')
    }
    return (Join-Path $PSScriptRoot 'Theme.txt')
}

function Get-ActiveThemeName {
    $p = Get-ThemeConfigPath
    if (Test-Path -LiteralPath $p) {
        $val = (Get-Content -LiteralPath $p -TotalCount 1 -ErrorAction SilentlyContinue).Trim()
        if ($val -and $script:Themes.Contains($val)) { return $val }
    }
    return 'IsoGold'
}

function Set-ActiveThemeName([string]$Name) {
    if (-not $script:Themes.Contains($Name)) { $Name = 'IsoGold' }
    $p = Get-ThemeConfigPath
    [System.IO.File]::WriteAllText($p, $Name, [System.Text.Encoding]::UTF8)
}

function Get-ThemePalette([string]$Name) {
    if (-not $Name -or -not $script:Themes.Contains($Name)) { $Name = 'IsoGold' }
    return $script:Themes[$Name]
}

$script:VectorIconPaths = @{
    'home'    = 'M 3 10.5 L 12 3 L 21 10.5 V 20 A 1 1 0 0 1 20 21 H 15 V 14 H 9 V 21 H 4 A 1 1 0 0 1 3 20 Z'
    'tuner'   = 'M 4 7 H 20 M 4 12 H 20 M 4 17 H 20 M 9 5 V 9 M 15 10 V 14 M 11 15 V 19'
    'games'   = 'M 6.5 8 H 17.5 A 3.5 3.5 0 0 1 21 11.5 L 20.2 16.5 A 2 2 0 0 1 16.8 17.3 L 14.5 15 H 9.5 L 7.2 17.3 A 2 2 0 0 1 3.8 16.5 L 3 11.5 A 3.5 3.5 0 0 1 6.5 8 Z M 7.5 11.5 H 10.5 M 9 10 V 13 M 15.5 11.5 H 15.6 M 17.5 12.5 H 17.6'
    'network' = 'M 12 3 A 9 9 0 1 0 12 21 A 9 9 0 1 0 12 3 Z M 3.5 9 H 20.5 M 3.5 15 H 20.5 M 12 3 C 14.5 6 14.5 18 12 21 C 9.5 18 9.5 6 12 3'
    'live'    = 'M 4 13 H 8 L 10.5 6 L 13.5 18 L 16 11 L 17.5 13 H 20'
    'maint'   = 'M 14.7 6.3 A 4.5 4.5 0 0 0 9.4 11.6 L 4.5 16.5 A 1.5 1.5 0 0 0 6.6 18.6 L 11.5 13.7 A 4.5 4.5 0 0 0 16.8 8.4 L 14 11.2 L 11.9 9.1 Z'
    'history' = 'M 4 12 A 8 8 0 1 0 6.3 6.3 M 4 4 V 8 H 8 M 12 8 V 12 L 15 14'
    'refresh' = 'M 20 11 A 8 8 0 0 0 6.3 6.3 L 4 8.5 M 4 4 V 8.5 H 8.5 M 4 13 A 8 8 0 0 0 17.7 17.7 L 20 15.5 M 20 20 V 15.5 H 15.5'
    'theme'   = 'M 12 3 A 9 9 0 0 0 12 21 A 1.5 1.5 0 0 0 13.5 19.5 V 18 A 1.5 1.5 0 0 1 15 16.5 H 16.5 A 4.5 4.5 0 0 0 21 12 A 9 9 0 0 0 12 3 Z'
    'shield'  = 'M 12 3 L 19 6 V 11.5 C 19 16.2 16 19.8 12 21 C 8 19.8 5 16.2 5 11.5 V 6 Z'
    'check'   = 'M 5 12.5 L 9.5 17 L 19 7.5'
    'warning' = 'M 12 4 L 21 19.5 H 3 Z M 12 10 V 14 M 12 16.8 V 17'
    'gpu'     = 'M 5 7 H 19 A 2 2 0 0 1 21 9 V 16 A 2 2 0 0 1 19 18 H 5 A 2 2 0 0 1 3 16 V 9 A 2 2 0 0 1 5 7 Z M 8 12.5 A 2 2 0 1 0 12 12.5 A 2 2 0 1 0 8 12.5 M 15 11 H 18 M 15 14 H 18'
    'bolt'    = 'M 13 3 L 5 14 H 11.5 L 10.5 21 L 19 10 H 12.5 Z'
    'star-on' = 'M 12 3.5 L 14.6 8.8 L 20.5 9.6 L 16.2 13.8 L 17.2 19.6 L 12 16.8 L 6.8 19.6 L 7.8 13.8 L 3.5 9.6 L 9.4 8.8 Z'
    'library' = 'M 4 5 A 2 2 0 0 1 6 3 H 10 L 12 5 H 18 A 2 2 0 0 1 20 7 V 18 A 2 2 0 0 1 18 20 H 6 A 2 2 0 0 1 4 18 Z'
    'chart'   = 'M 4 19 H 20 M 7 16 V 11 M 12 16 V 7 M 17 16 V 13'
    'grid'    = 'M 4 4 H 10 V 10 H 4 Z M 14 4 H 20 V 10 H 14 Z M 4 14 H 10 V 20 H 4 Z M 14 14 H 20 V 20 H 14 Z'
    'cpu'     = 'M 7 7 H 17 V 17 H 7 Z M 10 3 V 7 M 14 3 V 7 M 10 17 V 21 M 14 17 V 21 M 3 10 H 7 M 3 14 H 7 M 17 10 H 21 M 17 14 H 21'
    'sys'     = 'M 4 6 H 20 V 14 H 4 Z M 8 18 H 16 M 12 14 V 18'
    'flask'   = 'M 9 3 H 15 M 10 3 V 9 L 5 18 A 2 2 0 0 0 6.8 21 H 17.2 A 2 2 0 0 0 19 18 L 14 9 V 3 M 8 15 H 16'
}

function New-VectorIcon {
    param(
        [Parameter(Mandatory)][string]$Name,
        [double]$Size = 16,
        [string]$Color = '#E4C37C',
        [double]$StrokeThickness = 1.8,
        [switch]$Filled
    )
    $data = $script:VectorIconPaths[$Name]
    if (-not $data) { $data = $script:VectorIconPaths['shield'] }
    $vb = New-Object Windows.Controls.Viewbox
    $vb.Width = $Size; $vb.Height = $Size
    $vb.Stretch = 'Uniform'
    $vb.SnapsToDevicePixels = $true
    $canvas = New-Object Windows.Controls.Canvas
    $canvas.Width = 24; $canvas.Height = 24
    $path = New-Object Windows.Shapes.Path
    $path.Data = [Windows.Media.Geometry]::Parse($data)
    $brush = Get-UiBrush $Color
    if ($Filled) {
        $path.Fill = $brush
    } else {
        $path.Stroke = $brush
        $path.StrokeThickness = $StrokeThickness
        $path.StrokeStartLineCap = 'Round'
        $path.StrokeEndLineCap = 'Round'
        $path.StrokeLineJoin = 'Round'
    }
    [void]$canvas.Children.Add($path)
    $vb.Child = $canvas
    return $vb
}
