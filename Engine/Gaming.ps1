# Game discovery and preparation. No application is launched during discovery.
function Get-LocalGamePath([string]$Base,[string]$Relative=''){
    if($Base -notmatch '^[A-Za-z]:[\\/]' -or $Base -match '[\r\n]'){throw 'GAME_PATH'}
    $basePath=[IO.Path]::GetFullPath($Base.Replace('/','\')).TrimEnd('\')
    if(-not $Relative){return $basePath}
    if([IO.Path]::IsPathRooted($Relative) -or $Relative -match '(^|[\\/])\.\.([\\/]|$)'){throw 'GAME_PATH'}
    $result=[IO.Path]::GetFullPath([IO.Path]::Combine($basePath,$Relative))
    if(-not $result.StartsWith($basePath+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'GAME_PATH'}
    return $result
}
function Read-GameText([string]$Path){
    $file=Get-Item -LiteralPath $Path -ErrorAction Stop
    if($file.Length -gt 256KB){throw 'GAME_MANIFEST_LIMIT'}
    return [IO.File]::ReadAllText($file.FullName)
}
function Get-VdfString([string]$Text,[string]$Name){
    $match=[regex]::Match($Text,'(?m)^\s*"'+[regex]::Escape($Name)+'"\s*"([^"\r\n]*)"')
    if($match.Success){return $match.Groups[1].Value.Replace('\\','\')}
    return ''
}
function Get-SteamRoots {
    $roots=New-Object 'System.Collections.Generic.List[string]'
    foreach($reg in @('HKCU:\Software\Valve\Steam','HKLM:\SOFTWARE\WOW6432Node\Valve\Steam')){
        try{$item=Get-ItemProperty -LiteralPath $reg -ErrorAction Stop;$candidate=if($item.SteamPath){$item.SteamPath}else{$item.InstallPath};if($candidate){$roots.Add((Get-LocalGamePath $candidate))}}catch{}
    }
    $programFiles=[Environment]::GetFolderPath('ProgramFilesX86')
    if($programFiles){$roots.Add((Join-Path $programFiles 'Steam'))}
    foreach($first in @($roots.ToArray())){
        $vdf=[IO.Path]::Combine($first,'steamapps\libraryfolders.vdf')
        if([IO.File]::Exists($vdf)){
            try{
                $text=Read-GameText $vdf
                foreach($match in [regex]::Matches($text,'(?m)^\s*"path"\s*"([^"\r\n]*)"')){
                    $roots.Add((Get-LocalGamePath $match.Groups[1].Value.Replace('\\','\')))
                }
            }catch{}
        }
    }
    return @($roots.ToArray() | Select-Object -Unique)
}
function Get-GameLibrary {
    param([string[]]$SteamRoots=$null,[string]$EpicRoot='', [string]$ManualFile='', [string]$RiotFile='')
    $games=@{};$errors=0
    $allowAutoRiot = ($null -eq $SteamRoots) -or (-not [string]::IsNullOrWhiteSpace($RiotFile))
    if($null -eq $SteamRoots){$SteamRoots=@(Get-SteamRoots)}
    foreach($steam in $SteamRoots){
        try{$steam=Get-LocalGamePath $steam}catch{$errors++;continue}
        $steamApps=[IO.Path]::Combine($steam,'steamapps')
        if(-not [IO.Directory]::Exists($steamApps)){continue}
        foreach($manifest in @(Get-ChildItem -LiteralPath $steamApps -Filter 'appmanifest_*.acf' -File -ErrorAction SilentlyContinue | Select-Object -First 1000)){
            try{
                $text=Read-GameText $manifest.FullName;$appId=Get-VdfString $text 'appid';$name=Get-VdfString $text 'name';$folder=Get-VdfString $text 'installdir'
                if($appId -notmatch '^[0-9]{1,12}$' -or $appId -eq '228980' -or -not $name -or $name.Length -gt 180 -or -not $folder){continue}
                $install=Get-LocalGamePath ([IO.Path]::Combine($steam,'steamapps\common')) $folder
                if(-not [IO.Directory]::Exists($install)){continue}
                $key='steam:'+ $appId
                $art=[IO.Path]::Combine($steam,("appcache\librarycache\$appId"+'\library_600x900.jpg'))
                if(-not [IO.File]::Exists($art)){$art=[IO.Path]::Combine($steam,("appcache\librarycache\$appId"+'_library_600x900.jpg'))}
                if(-not [IO.File]::Exists($art)){
                    $folderArt=[IO.Path]::Combine($steam,("appcache\librarycache\$appId"))
                    if([IO.Directory]::Exists($folderArt)){
                        $foundArt=Get-ChildItem -LiteralPath $folderArt -Filter 'library_600x900*' -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1
                        if($foundArt){$art=$foundArt.FullName}
                    }
                }
                $games[$key]=[pscustomobject]@{Key=$key;Name=$name;Platform='Steam';PlatformId=$appId;InstallDir=$install;Executable='';LaunchTarget="steam://rungameid/$appId";ArtPath=$(if([IO.File]::Exists($art)){$art}else{''})}
            }catch{$errors++}
        }
    }
    if(-not $EpicRoot -and $env:ProgramData){$EpicRoot=Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'}
    if($EpicRoot -and (Test-Path -LiteralPath $EpicRoot -PathType Container)){foreach($manifest in @(Get-ChildItem -LiteralPath $EpicRoot -Filter '*.item' -File -ErrorAction SilentlyContinue | Select-Object -First 1000)){
        try{
            $item=Read-GameText $manifest.FullName | ConvertFrom-Json -ErrorAction Stop
            if($item.bIsIncompleteInstall -or -not $item.DisplayName -or $item.DisplayName.Length -gt 180){continue}
            $install=Get-LocalGamePath $item.InstallLocation
            if(-not [IO.Directory]::Exists($install)){continue}
            $parts=@($item.CatalogNamespace,$item.CatalogItemId,$item.AppName)
            if(@($parts | Where-Object {$_ -notmatch '^[A-Za-z0-9_-]{1,150}$'}).Count){continue}
            $key='epic:'+$item.AppName
            $games[$key]=[pscustomobject]@{Key=$key;Name=[string]$item.DisplayName;Platform='Epic';PlatformId=($parts -join ':');InstallDir=$install;Executable='';LaunchTarget=('com.epicgames.launcher://apps/'+[uri]::EscapeDataString(($parts -join ':'))+'?action=launch&silent=true');ArtPath=''}
        }catch{$errors++}
    }}
    if($allowAutoRiot){
        if(-not $RiotFile -and $env:ProgramData){$RiotFile=Join-Path $env:ProgramData 'Riot Games\RiotClientInstalls.json'}
        if($RiotFile -and (Test-Path -LiteralPath $RiotFile)){
            try{
                $riot=Read-GameText $RiotFile | ConvertFrom-Json -ErrorAction Stop
                if($riot.associated_client){
                    foreach($prop in $riot.associated_client.PSObject.Properties){
                        try{
                            $dir=Get-LocalGamePath $prop.Name
                            if(-not (Test-Path -LiteralPath $dir -PathType Container)){continue}
                            $exe=''
                            foreach($cand in @('VALORANT.exe','LeagueClient.exe','RiotClientServices.exe')){
                                $cPath=Join-Path $dir $cand
                                if(Test-Path -LiteralPath $cPath -PathType Leaf){$exe=$cPath;break}
                            }
                            if(-not $exe){
                                $found=Get-ChildItem -LiteralPath $dir -Filter '*.exe' -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch '(?i)unins|crash|helper' } | Select-Object -First 1
                                if($found){$exe=$found.FullName}
                            }
                            if(-not $exe){continue}
                            $gName=[IO.Path]::GetFileNameWithoutExtension($exe)
                            if($gName -eq 'LeagueClient'){$gName='League of Legends'}
                            $key='riot:'+$gName.ToLowerInvariant().Replace(' ','_')
                            $games[$key]=[pscustomobject]@{Key=$key;Name=$gName;Platform='Riot';PlatformId=$gName;InstallDir=$dir;Executable=$exe;LaunchTarget=$exe;ArtPath=''}
                        }catch{$errors++}
                    }
                }
            }catch{$errors++}
        }
    }
    if($ManualFile -and (Test-Path -LiteralPath $ManualFile)){
        try{
            $data=Read-GameText $ManualFile | ConvertFrom-Json -ErrorAction Stop
            if($data.Version -ne 1 -or @($data.Games).Count -gt 100){throw 'GAME_LIBRARY'}
            foreach($item in $data.Games){
                $exe=Get-LocalGamePath $item.Executable
                if([IO.Path]::GetExtension($exe) -ne '.exe' -or -not (Test-Path -LiteralPath $exe -PathType Leaf)){continue}
                $key='local:'+([IO.Path]::GetFileName($exe)).ToLowerInvariant()
                $games[$key]=[pscustomobject]@{Key=$key;Name=[IO.Path]::GetFileNameWithoutExtension($exe);Platform='Local';PlatformId='';InstallDir=[IO.Path]::GetDirectoryName($exe);Executable=$exe;LaunchTarget=$exe;ArtPath=''}
            }
        }catch{$errors++}
    }
    return [pscustomobject]@{Games=@($games.Values | Sort-Object Name);IgnoredManifests=$errors}
}
function Save-ManualGame([string]$File,[string]$Executable){
    $exe=Get-LocalGamePath $Executable
    if([IO.Path]::GetExtension($exe) -ne '.exe' -or -not (Test-Path -LiteralPath $exe -PathType Leaf)){throw 'GAME_PATH'}
    $items=@()
    if(Test-Path -LiteralPath $File){$data=Read-GameText $File | ConvertFrom-Json -ErrorAction Stop;if($data.Version -ne 1){throw 'GAME_LIBRARY'};$items=@($data.Games | Where-Object Executable -ine $exe)}
    if($items.Count -ge 100){throw 'GAME_MANIFEST_LIMIT'}
    $items+=,[pscustomobject]@{Executable=$exe}
    $json=@{Version=1;Games=$items} | ConvertTo-Json -Depth 4
    [IO.File]::WriteAllText($File,$json,(New-Object Text.UTF8Encoding($true)))
}
function Test-GameLaunchTarget($Game){
    if($Game.Platform -eq 'Steam'){return ($Game.PlatformId -match '^[0-9]{1,12}$' -and $Game.LaunchTarget -ceq "steam://rungameid/$($Game.PlatformId)")}
    if($Game.Platform -eq 'Epic'){return ($Game.PlatformId -match '^[A-Za-z0-9_-]{1,150}:[A-Za-z0-9_-]{1,150}:[A-Za-z0-9_-]{1,150}$' -and $Game.LaunchTarget -ceq ('com.epicgames.launcher://apps/'+[uri]::EscapeDataString($Game.PlatformId)+'?action=launch&silent=true'))}
    if($Game.Platform -eq 'Riot'){try{return ((Get-LocalGamePath $Game.LaunchTarget) -eq $Game.Executable -and [IO.Path]::GetExtension($Game.Executable) -eq '.exe' -and (Test-Path -LiteralPath $Game.Executable -PathType Leaf))}catch{return $false}}
    try{return ($Game.Platform -eq 'Local' -and (Get-LocalGamePath $Game.LaunchTarget) -eq $Game.Executable -and [IO.Path]::GetExtension($Game.Executable) -eq '.exe' -and (Test-Path -LiteralPath $Game.Executable -PathType Leaf))}catch{return $false}
}
function Start-GameFromLibrary($Game){
    if(-not (Test-GameLaunchTarget $Game)){throw 'GAME_LAUNCH_INVALID'}
    $shell=New-Object -ComObject Shell.Application
    $handle=0;$desktop=$shell.Windows().FindWindowSW(0,0,8,[ref]$handle,1)
    if(-not $desktop){throw 'GAME_DESKTOP_UNAVAILABLE'}
    $desktop.Document.Application.ShellExecute($Game.LaunchTarget,'','','open',1)
}
function Get-GamingProcesses($Game){
    $currentSession=[Diagnostics.Process]::GetCurrentProcess().SessionId
    $root=([IO.Path]::GetFullPath($Game.InstallDir)).TrimEnd('\')+'\';$result=@()
    foreach($process in @(Get-Process -ErrorAction SilentlyContinue)){
        try{
            if($process.SessionId -ne $currentSession -or $process.ProcessName -match '(?i)crashreport|anticheat|easyanticheat|beservice|launcher|unins'){continue}
            $file=$process.MainModule.FileName
            $matches=if($Game.Executable){$file -ieq $Game.Executable}else{$file.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)}
            if($matches){$result+=,[pscustomobject]@{PID=$process.Id;StartTicks=$process.StartTime.ToUniversalTime().Ticks;Executable=[IO.Path]::GetFileName($file);MemoryMB=[math]::Round($process.WorkingSet64/1MB);Path=$file}}
        }catch{}
    }
    return @($result | Sort-Object MemoryMB -Descending)
}
function Get-GamingRecommendations($Context,[string]$Goal='Balanced'){
    $items=New-Object 'System.Collections.Generic.List[object]'
    foreach($def in @(@{Id='game-mode-on';Path='HKCU:\Software\Microsoft\GameBar';Name='AutoGameModeEnabled';Desired=1;Key='GAME_RECOMMEND_MODE'},@{Id='game-dvr-off';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR';Name='AppCaptureEnabled';Desired=0;Key='GAME_RECOMMEND_DVR'})){
        if($Goal -eq 'Streaming' -and $def.Id -eq 'game-dvr-off'){continue}
        $state='unknown';$current=$null
        try{$snap=Get-RegistrySnapshot $def.Path $def.Name;if($snap.Existed){$current=$snap.Value;$state=if(Test-ValueEqual $current $def.Desired){'ready'}else{'opportunity'}}}catch{}
        $tweak=$script:Catalog | Where-Object Id -eq $def.Id | Select-Object -First 1
        if(-not (Get-TweakEligibility $tweak $Context).Allowed){$state='unavailable'}
        $items.Add([pscustomobject]@{TweakId=$def.Id;TitleKey=$def.Key;State=$state;Current=$current;Desired=$def.Desired})
    }
    return $items.ToArray()
}
function Get-GamingSnapshot([string]$Goal='Balanced'){
    if($Goal -notin @('Balanced','Competitive','Streaming')){throw 'GAME_GOAL'}
    $context=Get-CompatibilityContext;$library=Get-GameLibrary -ManualFile (Join-Path $script:ProfDir 'library_local.json')
    $ram=Get-RamStats;$cpu=$null;$disk=$null
    try{$cpu=[double](Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -Property PercentProcessorTime -ErrorAction Stop).PercentProcessorTime}catch{}
    try{$disk=Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='"+$env:SystemDrive+"'") -Property Size,FreeSpace -ErrorAction Stop}catch{}
    $powerAvailable=$false
    try{$plans=(& powercfg /list 2>$null | Out-String);$powerAvailable=$plans -match '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'}catch{}
    return [pscustomobject]@{PowerBoostAvailable=$powerAvailable;CapturedUtc=[datetime]::UtcNow.ToString('o');Context=$context;Library=$library;Goal=$Goal;Recommendations=@(Get-GamingRecommendations $context $Goal);Ram=$ram;CPUPercent=$cpu;DiskFreeGB=$(if($disk){[math]::Round($disk.FreeSpace/1GB,1)}else{$null});Background=@(Get-SessionCandidates)}
}

function Read-GamePreparation([string]$File,[string]$GameKey){
    if(-not (Test-Path -LiteralPath $File)){return $null}
    try{
        $data=Read-GameText $File | ConvertFrom-Json -ErrorAction Stop
        if($data.Version -ne 1 -or @($data.Items).Count -gt 200){return $null}
        $item=@($data.Items | Where-Object GameKey -ceq $GameKey | Select-Object -First 1)
        if($item.Count -ne 1 -or $item[0].PowerBoost -isnot [bool] -or $item[0].Goal -notin @('Balanced','Competitive','Streaming')){return $null}
        if(@($item[0].Background | Where-Object {$script:SessionBackgroundNames -notcontains $_}).Count){return $null}
        return $item[0]
    }catch{return $null}
}
function Save-GamePreparation([string]$File,[string]$GameKey,[string]$Goal,[string[]]$Background,[bool]$PowerBoost){
    if($GameKey.Length -gt 240 -or $GameKey -match '[\r\n]' -or $Goal -notin @('Balanced','Competitive','Streaming') -or @($Background | Where-Object {$script:SessionBackgroundNames -notcontains $_}).Count){throw 'SESSION_PARAMS'}
    $items=@()
    if(Test-Path -LiteralPath $File){$data=Read-GameText $File | ConvertFrom-Json -ErrorAction Stop;if($data.Version -ne 1){throw 'GAME_LIBRARY'};$items=@($data.Items | Where-Object GameKey -cne $GameKey)}
    if($items.Count -ge 200){throw 'GAME_MANIFEST_LIMIT'}
    $items+=,[pscustomobject]@{GameKey=$GameKey;Goal=$Goal;Background=@($Background | Select-Object -Unique);PowerBoost=$PowerBoost}
    [IO.File]::WriteAllText($File,(@{Version=1;Items=$items} | ConvertTo-Json -Depth 5),(New-Object Text.UTF8Encoding($true)))
}
