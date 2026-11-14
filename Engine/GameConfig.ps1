function Get-GameConfigId($Game){if($Game.Key -eq 'steam:824270'){return 'kovaaks'};if($Game.Platform -eq 'Epic' -and $Game.PlatformId -match ':Fortnite$'){return 'fortnite'};return ''}
function Get-GameConfigFile([string]$GameId,[string]$Variant){
    $folder=switch($GameId){'kovaaks'{'FPSAimTrainer'};'fortnite'{'FortniteGame'};default{throw 'GAME_CONFIG_UNSUPPORTED'}}
    if($Variant -notin @('Windows','WindowsNoEditor','WindowsClient')){throw 'GAME_CONFIG_PARAMS'}
    $current=[IO.Path]::GetFullPath($env:LOCALAPPDATA).TrimEnd('\')
    foreach($part in ("$folder\Saved\Config\$Variant\GameUserSettings.ini" -split '\\')){
        $current=Join-Path $current $part
        if((Test-Path -LiteralPath $current) -and ((Get-Item -LiteralPath $current -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'GAME_CONFIG_LINK'}
    }
    return $current
}
function Find-GameConfig([string]$GameId){foreach($variant in @('WindowsClient','WindowsNoEditor','Windows')){try{$file=Get-GameConfigFile $GameId $variant;if(Test-Path -LiteralPath $file -PathType Leaf){return [pscustomobject]@{GameId=$GameId;Variant=$variant;File=$file}}}catch{}};return $null}
function Get-GameConfigSchema {return @{'ScalabilityGroups|sg.ShadowQuality'='quality';'ScalabilityGroups|sg.PostProcessQuality'='quality';'ScalabilityGroups|sg.TextureQuality'='quality';'ScalabilityGroups|sg.EffectsQuality'='quality';'ScalabilityGroups|sg.FoliageQuality'='quality';'/Script/Engine.GameUserSettings|bUseVSync'='bool';'/Script/Engine.GameUserSettings|FrameRateLimit'='cap';'/Script/FortniteGame.FortGameUserSettings|bUseVSync'='bool';'/Script/FortniteGame.FortGameUserSettings|FrameRateLimit'='cap'}}
function Test-GameConfigValue([string]$Type,[string]$Value){switch($Type){'quality'{return $Value -match '^[0-4]$'};'bool'{return $Value -match '^(?i:True|False)$'};'cap'{$n=0.0;return ([double]::TryParse($Value,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$n) -and $n -ge 0 -and $n -le 1000)};default{return $false}}}
function Test-GameConfigParams($p){
    if($p.GameId -notin @('kovaaks','fortnite') -or $p.Variant -notin @('Windows','WindowsNoEditor','WindowsClient') -or $p.Changes -isnot [Collections.IDictionary] -or $p.Changes.Count -lt 1 -or $p.Changes.Count -gt 9){return $false}
    $schema=Get-GameConfigSchema
    foreach($key in $p.Changes.Keys){
        if(-not $schema.ContainsKey($key)){return $false};$change=$p.Changes[$key]
        foreach($side in @('Target','Expected')){if($change[$side+'Exists'] -isnot [bool]){return $false};if($change[$side+'Exists'] -and -not (Test-GameConfigValue $schema[$key] ([string]$change[$side]))){return $false}}
    };return $true
}
function Read-GameIni([string]$File){
    $info=Get-Item -LiteralPath $File -ErrorAction Stop;if($info.Length -gt 1MB){throw 'GAME_CONFIG_SIZE'}
    $bytes=[IO.File]::ReadAllBytes($File);$encoding=New-Object Text.UTF8Encoding($false,$true)
    if($bytes.Length -ge 2 -and $bytes[0] -eq 255 -and $bytes[1] -eq 254){$encoding=[Text.Encoding]::Unicode}
    elseif($bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191){$encoding=New-Object Text.UTF8Encoding($true,$true)}
    $text=$encoding.GetString($bytes).TrimStart([char]0xFEFF);$lines=@($text -split '\r?\n');if($lines.Count -gt 10000){throw 'GAME_CONFIG_SIZE'}
    $values=@{};$indexes=@{};$section='';$schema=Get-GameConfigSchema
    for($i=0;$i -lt $lines.Count;$i++){
        if($lines[$i] -match '^\s*\[([^\]]+)\]\s*$'){$section=$matches[1]}
        elseif($lines[$i] -match '^\s*([^;#=\s][^=]*)=(.*)$'){
            $key=$section+'|'+$matches[1].Trim();$value=$matches[2].Trim()
            if($schema.ContainsKey($key)){if($values.ContainsKey($key)){throw 'GAME_CONFIG_DUPLICATE'};$values[$key]=$value;$indexes[$key]=$i}
        }
    }
    $crlf=[string][char]13+[char]10
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$hash=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','')}finally{$sha.Dispose()}
    return @{Lines=$lines;Values=$values;Indexes=$indexes;Encoding=$encoding;NewLine=$(if($text.Contains($crlf)){$crlf}else{[string][char]10});Hash=$hash}
}
function New-GameConfigPlan([string]$GameId,[string]$Preset,[int]$FrameCap=144){
    if($Preset -notin @('Competitive','Balanced','Quality') -or $FrameCap -lt 30 -or $FrameCap -gt 1000){throw 'GAME_CONFIG_PARAMS'}
    $location=Find-GameConfig $GameId;if(-not $location){throw 'GAME_CONFIG_MISSING'};$ini=Read-GameIni $location.File
    $level=switch($Preset){'Competitive'{0};'Balanced'{2};'Quality'{3}}
    $desired=@{};foreach($key in (Get-GameConfigSchema).Keys){if($key -like 'ScalabilityGroups|*'){$desired[$key]=[string]$level}}
    $section=if($GameId -eq 'fortnite'){'/Script/FortniteGame.FortGameUserSettings'}else{'/Script/Engine.GameUserSettings'}
    if(-not $ini.Values.ContainsKey($section+'|bUseVSync') -and -not $ini.Values.ContainsKey($section+'|FrameRateLimit')){throw 'GAME_CONFIG_UNSUPPORTED'}
    $desired[$section+'|bUseVSync']=if($Preset -eq 'Quality'){'True'}else{'False'};$desired[$section+'|FrameRateLimit']=[string]$FrameCap
    $changes=@{};$rows=@();$schema=Get-GameConfigSchema
    foreach($key in $desired.Keys){$exists=$ini.Values.ContainsKey($key);$old=if($exists){$ini.Values[$key]}else{''}
        if($exists -and -not (Test-GameConfigValue $schema[$key] $old)){throw 'GAME_CONFIG_PARAMS'}
        $rows+=,[pscustomobject]@{Key=$key;Before=$old;Existed=$exists;After=$desired[$key]}
        if(-not $exists -or $old -cne $desired[$key]){$changes[$key]=@{Target=$desired[$key];TargetExists=$true;Expected=$old;ExpectedExists=$exists}}
    };return [pscustomobject]@{GameId=$GameId;Variant=$location.Variant;Preset=$Preset;FrameCap=$FrameCap;SourceHash=$ini.Hash;Changes=$changes;Rows=$rows}
}
function Set-GameConfigValues([string]$Payload,[switch]$Revert){
    $p=ConvertTo-ParamTable ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Payload)) | ConvertFrom-Json -ErrorAction Stop)
    if(-not (Test-GameConfigParams $p)){throw 'GAME_CONFIG_PARAMS'}
    $file=Get-GameConfigFile $p.GameId $p.Variant;$ini=Read-GameIni $file;$lines=New-Object 'System.Collections.Generic.List[string]';foreach($line in $ini.Lines){$lines.Add($line)};$pending=New-Object 'System.Collections.Generic.List[object]'
    foreach($key in $p.Changes.Keys){$change=$p.Changes[$key];$exists=$ini.Values.ContainsKey($key);$current=if($exists){$ini.Values[$key]}else{''}
        if($exists -eq $change.TargetExists -and (-not $exists -or $current -ceq $change.Target)){continue}
        $expected=($exists -eq $change.ExpectedExists -and (-not $exists -or $current -ceq $change.Expected))
        if(-not $expected){if($Revert){continue};throw 'GAME_CONFIG_CHANGED'}
        $pending.Add(@{Key=$key;Change=$change;Index=$(if($exists){$ini.Indexes[$key]}else{-1})})
    }
    foreach($entry in @($pending | Sort-Object -Property {[int]$_.Index} -Descending)){
        $parts=$entry.Key -split '\|',2;$change=$entry.Change
        if($entry.Index -ge 0){if($change.TargetExists){$lines[$entry.Index]=$parts[1]+'='+$change.Target}else{$lines.RemoveAt($entry.Index)}}
        elseif($change.TargetExists){
            $header='['+$parts[0]+']';$insert=-1
            for($i=0;$i -lt $lines.Count;$i++){if($lines[$i].Trim() -ieq $header){$insert=$i+1;while($insert -lt $lines.Count -and $lines[$insert] -notmatch '^\s*\['){$insert++};break}}
            if($insert -ge 0){$lines.Insert($insert,$parts[1]+'='+$change.Target)}else{$lines.Add($header);$lines.Add($parts[1]+'='+$change.Target)}
        }
    }
    if($pending.Count -eq 0){return};if((Get-FileHash -LiteralPath $file).Hash -ne $ini.Hash){throw 'GAME_CONFIG_CHANGED'}
    $backup=Join-Path $script:ProfDir 'GameBackups';New-Item -ItemType Directory -Path $backup -Force | Out-Null;$backupFile=Join-Path $backup ([guid]::NewGuid().ToString('N')+'.ini')
    $tmp=$file+'.isometry.tmp';try{[IO.File]::WriteAllText($tmp,($lines -join $ini.NewLine),$ini.Encoding);[IO.File]::Replace($tmp,$file,$backupFile)}finally{if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue}}
}
function Test-GameConfigState($p,[bool]$Revert){
    try{$ini=Read-GameIni (Get-GameConfigFile $p.GameId $p.Variant)}catch{return $false}
    foreach($key in $p.Changes.Keys){$change=$p.Changes[$key];$exists=$ini.Values.ContainsKey($key);$value=if($exists){$ini.Values[$key]}else{''}
        if($exists -eq $change.TargetExists -and (-not $exists -or $value -ceq $change.Target)){continue}
        if($Revert -and ($exists -ne $change.ExpectedExists -or ($exists -and $value -cne $change.Expected))){continue};return $false
    };return $true
}
Register-CmdAction -Key 'game.config' -Validate {param($p) Test-GameConfigParams $p} -Build {param($p) $data=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($p | ConvertTo-Json -Depth 8 -Compress)));"Set-GameConfigValues -Payload '$data'"} -BuildRevert {param($p) $data=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($p | ConvertTo-Json -Depth 8 -Compress)));"Set-GameConfigValues -Payload '$data' -Revert"} -VerifyApply {param($p) Test-GameConfigState $p $false} -VerifyRevert {param($p) Test-GameConfigState $p $true}
function Apply-GameConfigPlan($Plan){
    $ap=@{GameId=$Plan.GameId;Variant=$Plan.Variant;Changes=$Plan.Changes};if(-not (Test-GameConfigParams $ap)){throw 'GAME_CONFIG_PARAMS'}
    $reverse=@{};foreach($key in $ap.Changes.Keys){$c=$ap.Changes[$key];$reverse[$key]=@{Target=$c.Expected;TargetExists=$c.ExpectedExists;Expected=$c.Target;ExpectedExists=$c.TargetExists}}
    $rp=@{GameId=$ap.GameId;Variant=$ap.Variant;Changes=$reverse};$tx=Invoke-TweakTransaction -TweakId 'util-game-config' -Apply {Invoke-TweakCmd -TweakId 'util-game-config' -Action 'game.config' -ApplyParams $ap -RevertParams $rp}
    if(-not $tx.Ok){throw $tx.Error};return $tx
}
