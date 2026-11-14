$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$PSScriptRoot\Test-Environment.ps1"
Initialize-TestEnvironment
. "$root\Engine\Core.ps1"
. "$root\Engine\Catalog.ps1"
. "$root\Engine\Planning.ps1"
. "$root\Engine\Measurements.ps1"
. "$root\Engine\GameSession.ps1"
. "$root\Engine\GameConfig.ps1"
. "$root\Engine\Gaming.ps1"
. "$root\Engine\Capture.ps1"
$script:ProfDir=Join-Path $script:TestSandbox 'Profiles';New-Item -ItemType Directory $script:ProfDir | Out-Null
$script:Journal=Join-Path $script:TestSandbox 'gaming.json';$script:JournalValidationWarned=$true
$script:pass=0;$script:fail=0
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
function Reject([scriptblock]$Body,[string]$Code){$blocked=$false;try{& $Body | Out-Null}catch{$blocked=($_.Exception.Message -match [regex]::Escape($Code))};Assert $blocked "Expected rejection: $Code"}
function Test-Case($Name,[scriptblock]$Body){try{& $Body;$script:pass++;Write-Host "[OK] $Name"}catch{$script:fail++;Write-Host "[FAIL] $Name : $($_.Exception.Message)"}}
function Fixture-Ini([Text.Encoding]$Encoding=(New-Object Text.UTF8Encoding($false))){
    $file=Get-GameConfigFile 'kovaaks' 'Windows';New-Item -ItemType Directory (Split-Path $file) -Force | Out-Null
    $lines=@('[/Script/Engine.GameUserSettings]','bUseVSync=True','FrameRateLimit=60.000000','ResolutionSizeX=1920','[ScalabilityGroups]','sg.ShadowQuality=3',';Keep comment','[Other]','Custom=original')
    [IO.File]::WriteAllText($file,($lines -join ([string][char]13+[char]10)),$Encoding);return $file
}
function Payload($Plan,[switch]$Reverse){
    $changes=@{}
    foreach($key in $Plan.Changes.Keys){$c=$Plan.Changes[$key];$changes[$key]=if($Reverse){@{Target=$c.Expected;TargetExists=$c.ExpectedExists;Expected=$c.Target;ExpectedExists=$c.TargetExists}}else{$c}}
    return [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((@{GameId=$Plan.GameId;Variant=$Plan.Variant;Changes=$changes} | ConvertTo-Json -Depth 8 -Compress)))
}
try{
    Test-Case 'Local game paths reject network roots, traversal and rooted relative paths' {
        foreach($arg in @('\\server\game','https://example/game','C:relative')){Reject {Get-LocalGamePath $arg} 'GAME_PATH'}
        Reject {Get-LocalGamePath $script:TestSandbox '..\escape'} 'GAME_PATH'
        Reject {Get-LocalGamePath $script:TestSandbox 'C:\escape'} 'GAME_PATH'
    }
    Test-Case 'Steam discovery finds installed games, ignores redistributables and malformed manifests' {
        $steam=Join-Path $script:TestSandbox 'Steam';$apps=Join-Path $steam 'steamapps'
        New-Item -ItemType Directory (Join-Path $apps 'common\FixtureGame') -Force | Out-Null
        @('"appid" "123"','"name" "Fixture Game"','"installdir" "FixtureGame"') | Set-Content (Join-Path $apps 'appmanifest_123.acf')
        @('"appid" "228980"','"name" "Redistributables"','"installdir" "FixtureGame"') | Set-Content (Join-Path $apps 'appmanifest_228980.acf')
        @('"appid" "999"','"name" "Escape"','"installdir" "..\..\escape"') | Set-Content (Join-Path $apps 'appmanifest_999.acf')
        $library=Get-GameLibrary -SteamRoots @($steam) -EpicRoot (Join-Path $script:TestSandbox 'missing')
        Assert ($library.Games.Count -eq 1 -and $library.Games[0].Key -eq 'steam:123') 'Incorrect library'
        Assert (Test-GameLaunchTarget $library.Games[0]) 'Invalid Steam launch target'
    }
    Test-Case 'Epic discovery constructs a bounded URI from installed manifests' {
        $epic=Join-Path $script:TestSandbox 'Epic';New-Item -ItemType Directory $epic | Out-Null
        @{DisplayName='Epic Fixture';InstallLocation=$epic;CatalogNamespace='ns';CatalogItemId='item';AppName='Fortnite';bIsIncompleteInstall=$false} | ConvertTo-Json | Set-Content (Join-Path $epic 'fixture.item')
        $library=Get-GameLibrary -SteamRoots @() -EpicRoot $epic
        Assert ($library.Games.Count -eq 1 -and (Test-GameLaunchTarget $library.Games[0])) 'Epic missing'
        Assert ($library.Games[0].LaunchTarget -match 'ns%3Aitem%3AFortnite') 'Epic URI not encoded'
        $library.Games[0].LaunchTarget='powershell.exe';Assert (-not (Test-GameLaunchTarget $library.Games[0])) 'Altered launcher accepted'
    }
    Test-Case 'Manual games persist without being executed' {
        $exe=Join-Path $script:TestSandbox 'fixture.exe';[IO.File]::WriteAllText($exe,'Not executable')
        $file=Join-Path $script:TestSandbox 'library.json';Save-ManualGame $file $exe
        $games=(Get-GameLibrary -SteamRoots @() -EpicRoot (Join-Path $script:TestSandbox 'missing') -ManualFile $file).Games
        Assert ($games.Count -eq 1 -and (Test-GameLaunchTarget $games[0])) 'Manual game missing'
        Reject {Save-ManualGame $file (Join-Path $script:TestSandbox 'missing.exe')} 'GAME_PATH'
    }
    Test-Case 'Manifest limits stop oversized data before JSON parsing' {
        $file=Join-Path $script:TestSandbox 'large.item';[IO.File]::WriteAllText($file,('x'*262145))
        Reject {Read-GameText $file} 'GAME_MANIFEST_LIMIT'
    }
    Test-Case 'Recommendations distinguish unknown values and preserve streaming capture' {
        function Get-RegistrySnapshot {@{Existed=$false}}
        $context=[pscustomobject]@{Build=22631;Power='AC';Hardware=[pscustomobject]@{Available=$true;IsLaptop=$false}}
        $rec=@(Get-GamingRecommendations $context)
        Assert (@($rec | Where-Object State -ne 'unknown').Count -eq 0) 'Missing values treated as problems'
        function Get-RegistrySnapshot {param($Path,$Name) @{Existed=$true;Value=0}}
        Assert (@(Get-GamingRecommendations $context | Where-Object State -eq 'opportunity').Count -eq 1) 'Explicit disabled mode not detected'
        Assert (@(Get-GamingRecommendations $context 'Streaming').Count -eq 1) 'Streaming recommends disabling capture'
    }
    Test-Case 'Per-game preparation roundtrips and rejects executable names outside the allowlist' {
        $file=Join-Path $script:TestSandbox 'preparation.json'
        Save-GamePreparation $file 'steam:123' 'Competitive' @('chrome.exe') $true
        $p=Read-GamePreparation $file 'steam:123'
        Assert ($p.Goal -eq 'Competitive' -and $p.PowerBoost -and $p.Background -contains 'chrome.exe') 'Preference changed'
        Reject {Save-GamePreparation $file 'steam:123' 'Balanced' @('antivirus.exe') $false} 'SESSION_PARAMS'
        Assert ($null -eq (Read-GamePreparation $file 'other')) 'Cross-game preference loaded'
    }
    Test-Case 'Preference string false is not interpreted as true' {
        $file=Join-Path $script:TestSandbox 'badpref.json'
        @{Version=1;Items=@(@{GameKey='x';Goal='Balanced';Background=@();PowerBoost='false'})} | ConvertTo-Json -Depth 4 | Set-Content $file
        Assert ($null -eq (Read-GamePreparation $file 'x')) 'Loose boolean accepted'
    }
    Test-Case 'Priority commands reject injection, system processes and invalid identity' {
        $p=@{ProcessId=123;StartTicks=123456L;ExecutableName='chrome.exe';Target='BelowNormal';Expected='Normal'}
        Assert (Test-SessionPriorityParams $p) 'Valid priority rejected'
        $p.ExecutableName="chrome.exe';throw 'injected";Assert (-not (Test-SessionPriorityParams $p)) 'Injection accepted'
        $p.ExecutableName='System.exe';Assert (-not (Test-SessionPriorityParams $p)) 'System process accepted'
        $p.ExecutableName='chrome.exe';$p.StartTicks=0;Assert (-not (Test-SessionPriorityParams $p)) 'Zero identity accepted'
    }
    Test-Case 'PID reuse is rejected during apply and ignored during restore' {
        function Get-SessionProcessSnapshot {[pscustomobject]@{StartTicks=999;ExecutableName='chrome.exe';Priority='Normal'}}
        Reject {Set-SessionProcessPriority 123 123456 'chrome.exe' 'BelowNormal' 'Normal'} 'SESSION_PROCESS_GONE'
        Set-SessionProcessPriority 123 123456 'chrome.exe' 'Normal' 'BelowNormal' -Revert
        Assert (Test-SessionPriorityState @{ProcessId=123;StartTicks=123456;ExecutableName='chrome.exe';Target='Normal';Expected='BelowNormal'} $true) 'Gone identity not safely restored'
    }
    Test-Case 'Restoration preserves external process priority changes' {
        function Get-SessionProcessSnapshot {[pscustomobject]@{StartTicks=123456L;ExecutableName='chrome.exe';Priority='AboveNormal'}}
        Set-SessionProcessPriority 123 123456 'chrome.exe' 'Normal' 'BelowNormal' -Revert
        Reject {Set-SessionProcessPriority 123 123456 'chrome.exe' 'BelowNormal' 'Normal'} 'SESSION_PROCESS_CHANGED'
    }
    Test-Case 'Session resource identity includes process creation time and shares the power resource' {
        $a=Get-JournalResourceKeys @{Kind='cmd';Action='session.priority';Params=@{ProcessId=1;StartTicks=2}}
        $b=Get-JournalResourceKeys @{Kind='cmd';Action='session.priority';Params=@{ProcessId=1;StartTicks=3}}
        Assert ($a -ne $b) 'Reused PID conflicts'
        Assert ((Get-JournalResourceKeys @{Kind='cmd';Action='session.power'}) -eq (Get-JournalResourceKeys @{Kind='cmd';Action='power.highperf'})) 'Power conflict not shared'
    }
    Test-Case 'Power restoration preserves a plan changed externally' {
        function Get-ActivePowerSchemeGuid {'00000000-0000-0000-0000-000000000003'}
        function powercfg {throw 'Unexpected host power mutation'}
        Set-SessionPower '00000000-0000-0000-0000-000000000001' '00000000-0000-0000-0000-000000000002' -Revert
        Reject {Set-SessionPower '00000000-0000-0000-0000-000000000001' '00000000-0000-0000-0000-000000000002'} 'SESSION_POWER_CHANGED'
    }
    Test-Case 'Session start enforces AC and pending recovery before mutations' {
        function Get-Journal {@()}
        function Get-CompatibilityContext {[pscustomobject]@{Build=22631;Power='Battery';Hardware=@{Available=$true;IsLaptop=$true}}}
        Reject {Start-GamingSession 'Competitive' @() $true} 'POLICY_AC'
        function Get-Journal {@{TweakId='util-game-session'}}
        Reject {Start-GamingSession 'Balanced'} 'SESSION_RECOVERY_PENDING'
    }
    Test-Case 'Game config rejects unsupported layout and missing files' {
        Reject {New-GameConfigPlan 'kovaaks' 'Balanced' 144} 'GAME_CONFIG_MISSING'
        $file=Fixture-Ini;[IO.File]::WriteAllText($file,'[Other]'+[char]10+'Custom=1')
        Reject {New-GameConfigPlan 'kovaaks' 'Competitive' 144} 'GAME_CONFIG_UNSUPPORTED'
        Reject {Get-GameConfigFile '..\escape' 'Windows'} 'GAME_CONFIG_UNSUPPORTED'
    }
    Test-Case 'Graphics plan previews exact values and never writes on inspection' {
        $file=Fixture-Ini;$hash=(Get-FileHash $file).Hash;$plan=New-GameConfigPlan 'kovaaks' 'Competitive' 144
        Assert ($plan.Changes.Count -eq 7 -and $plan.Rows.Count -eq 7) 'Incomplete graphics plan'
        Assert ((Get-FileHash $file).Hash -eq $hash) 'Preview changed config'
        Reject {New-GameConfigPlan 'kovaaks' 'Competitive' 2000} 'GAME_CONFIG_PARAMS'
    }
    Test-Case 'Graphics apply/revert preserves unrelated settings and removes inserted keys' {
        $file=Fixture-Ini;$plan=New-GameConfigPlan 'kovaaks' 'Competitive' 144
        Set-GameConfigValues (Payload $plan)
        $ini=Read-GameIni $file;Assert ($ini.Values['ScalabilityGroups|sg.ShadowQuality'] -eq '0') 'Preset not applied'
        [IO.File]::AppendAllText($file,[char]13+[char]10+'Extra=external')
        Set-GameConfigValues (Payload $plan -Reverse) -Revert
        $ini=Read-GameIni $file
        Assert ($ini.Values['ScalabilityGroups|sg.ShadowQuality'] -eq '3' -and -not $ini.Values.ContainsKey('ScalabilityGroups|sg.EffectsQuality')) 'Exact original state not restored'
        $text=[IO.File]::ReadAllText($file);Assert ($text.Contains('ResolutionSizeX=1920') -and $text.Contains('Custom=original') -and $text.Contains('Extra=external') -and $text.Contains(';Keep comment')) 'Unrelated edits lost'
    }
    Test-Case 'Graphics restore does not overwrite values modified by the game' {
        $file=Fixture-Ini;$plan=New-GameConfigPlan 'kovaaks' 'Competitive' 144;Set-GameConfigValues (Payload $plan)
        [IO.File]::WriteAllText($file,([IO.File]::ReadAllText($file).Replace('sg.ShadowQuality=0','sg.ShadowQuality=1')))
        Set-GameConfigValues (Payload $plan -Reverse) -Revert
        Assert ((Read-GameIni $file).Values['ScalabilityGroups|sg.ShadowQuality'] -eq '1') 'External graphics change overwritten'
    }
    Test-Case 'Graphics apply rejects stale preview and duplicate managed keys' {
        $file=Fixture-Ini;$plan=New-GameConfigPlan 'kovaaks' 'Competitive' 144
        [IO.File]::WriteAllText($file,([IO.File]::ReadAllText($file).Replace('sg.ShadowQuality=3','sg.ShadowQuality=1')))
        Reject {Set-GameConfigValues (Payload $plan)} 'GAME_CONFIG_CHANGED'
        [IO.File]::AppendAllText($file,[char]10+'[ScalabilityGroups]'+[char]10+'sg.ShadowQuality=2')
        Reject {Read-GameIni $file} 'GAME_CONFIG_DUPLICATE'
    }
    Test-Case 'Graphics transaction uses signed journal and restores from durable records' {
        $file=Fixture-Ini ([Text.Encoding]::Unicode);$plan=New-GameConfigPlan 'kovaaks' 'Balanced' 165
        Apply-GameConfigPlan $plan | Out-Null
        Assert (@(Get-Journal | Where-Object TweakId -eq 'util-game-config').Count -eq 1) 'Recovery record missing'
        $script:ConsumedIds=$null;$script:ConsumedIdsStamp=$null
        $result=Restore-Tweak -TweakId 'util-game-config'
        Assert ($result.Failed -eq 0 -and @(Get-Journal).Count -eq 0) 'Durable recovery failed'
        $bytes=[IO.File]::ReadAllBytes($file);Assert ($bytes[0] -eq 255 -and $bytes[1] -eq 254 -and (Read-GameIni $file).Values['/Script/Engine.GameUserSettings|FrameRateLimit'] -eq '60.000000') 'Encoding or precise original value lost'
    }
    Test-Case 'Session priority transaction applies and restores through durable journal using fake processes' {
        $script:MockGameProcess=[pscustomobject]@{Id=321;StartTime=[datetime]::UtcNow;PriorityClass=[Diagnostics.ProcessPriorityClass]::Normal}
        function Get-Process {param($Id,$Name) if($Name -eq 'chrome' -or $Id -eq 321){return $script:MockGameProcess};return Microsoft.PowerShell.Management\Get-Process -Id $Id}
        function Get-SessionProcessSnapshot {param($ProcessId) if($ProcessId -eq 321){return [pscustomobject]@{ProcessId=321;StartTicks=$script:MockGameProcess.StartTime.Ticks;ExecutableName='chrome.exe';Priority=$script:MockGameProcess.PriorityClass.ToString()}}}
        function Get-CompatibilityContext {[pscustomobject]@{Build=22631;Power='AC';Hardware=@{Available=$true;IsLaptop=$false}}}
        function Get-RamStats {@{TotalGB=16;UsedGB=8;PctUsed=50}}
        $session=Start-GamingSession 'Balanced' @('chrome.exe')
        Assert ($script:MockGameProcess.PriorityClass -eq 'BelowNormal' -and $session.Changes -eq 1) 'Session not applied'
        $script:ConsumedIds=$null;$script:ConsumedIdsStamp=$null
        $recovered=Stop-GamingSession
        Assert ($recovered.Failed -eq 0 -and $script:MockGameProcess.PriorityClass -eq 'Normal' -and @(Get-Journal).Count -eq 0) 'Session recovery failed'
    }
    Test-Case 'Cancelled preparation compensates already changed fake process priorities' {
        $script:MockGameProcess=[pscustomobject]@{Id=321;StartTime=[datetime]::UtcNow;PriorityClass=[Diagnostics.ProcessPriorityClass]::Normal}
        $script:MockCancel=@{CancelRequested=$false}
        function Get-Process {param($Id,$Name) if($Name -eq 'chrome'){return @($script:MockGameProcess,[pscustomobject]@{Id=322})};if($Id -eq 321){return $script:MockGameProcess};return Microsoft.PowerShell.Management\Get-Process -Id $Id}
        function Get-SessionProcessSnapshot {param($ProcessId) if($ProcessId -eq 321){$script:MockCancel.CancelRequested=$true;return [pscustomobject]@{ProcessId=321;StartTicks=$script:MockGameProcess.StartTime.Ticks;ExecutableName='chrome.exe';Priority=$script:MockGameProcess.PriorityClass.ToString()}}}
        function Get-CompatibilityContext {[pscustomobject]@{Build=22631;Power='AC';Hardware=@{Available=$true;IsLaptop=$false}}}
        Reject {Start-GamingSession 'Balanced' @('chrome.exe') $false $script:MockCancel} 'SESSION_CANCELLED'
        Assert ($script:MockGameProcess.PriorityClass -eq 'Normal' -and @(Get-Journal).Count -eq 0) 'Cancelled session left mutations'
    }
    Test-Case 'Graphics schema refuses arbitrary paths, keys, and loose booleans' {
        $p=@{GameId='kovaaks';Variant='Windows';Changes=@{'ScalabilityGroups|sg.ShadowQuality'=@{Target='0';TargetExists=$true;Expected='3';ExpectedExists=$true}}}
        Assert (Test-GameConfigParams $p) 'Valid config rejected'
        $p.Changes['ScalabilityGroups|sg.ShadowQuality'].TargetExists='false';Assert (-not (Test-GameConfigParams $p)) 'String boolean accepted'
        $p.Changes=@{'Other|LaunchCommand'=@{Target='powershell';TargetExists=$true;Expected='';ExpectedExists=$false}}
        Assert (-not (Test-GameConfigParams $p)) 'Arbitrary key accepted'
    }
    Test-Case 'Bundled capture executable matches the pinned official checksum' {
        Assert ((Get-CaptureTool) -like '*PresentMon-2.6.0-x64.exe') 'Official capture helper missing'
        $originalRoot=$script:Root
        try{$script:Root=$script:TestSandbox;New-Item -ItemType Directory (Join-Path $script:Root 'tools\PresentMon') -Force | Out-Null;[IO.File]::WriteAllText((Join-Path $script:Root 'tools\PresentMon\PresentMon-2.6.0-x64.exe'),'tampered');Reject {Get-CaptureTool} 'CAPTURE_TOOL_INTEGRITY'}finally{$script:Root=$originalRoot}
    }
    Test-Case 'Capture validates bounds and process identity before running helper' {
        Reject {Invoke-NativeGameCapture -ProcessId $PID -StartTicks 1 -Duration 5} 'CAPTURE_DURATION'
        Reject {Invoke-NativeGameCapture -ProcessId $PID -StartTicks 1 -Duration 15} 'SESSION_PROCESS_GONE'
    }
    Test-Case 'Capture pipeline executes a fixture helper and imports its CSV without tracing the host' {
        $script:FakeCaptureTool=Join-Path $script:TestSandbox 'FakeCapture.exe'
        $code='using System;using System.IO;public class FakeCapture{public static int Main(string[] args){string output=null;for(int i=0;i<args.Length-1;i++){if(args[i]=="--output_file")output=args[i+1];}if(output==null)return 2;using(var f=new StreamWriter(output)){f.WriteLine("Application,ProcessID,SwapChainAddress,MsBetweenPresents");for(int j=0;j<900;j++)f.WriteLine("fixture.exe,123,0x1,16.666667");}return 0;}}'
        Add-Type -TypeDefinition $code -OutputAssembly $script:FakeCaptureTool -OutputType ConsoleApplication
        function Get-CaptureTool {return $script:FakeCaptureTool}
        $current=Get-Process -Id $PID
        $capture=Invoke-NativeGameCapture -ProcessId $PID -StartTicks $current.StartTime.ToUniversalTime().Ticks -Duration 15
        $parsed=Read-FrameCaptureFile $capture.File
        Assert ($parsed.Streams.Count -eq 1 -and $parsed.Streams[0].Values.Count -eq 900) 'Native arguments or CSV pipeline failed'
        Assert (Test-Path $capture.File) 'Capture not saved'
    }
}finally{Remove-TestEnvironment}
Write-Host "GAMING: $script:pass passed, $script:fail failed"
if($script:fail){exit 1}
