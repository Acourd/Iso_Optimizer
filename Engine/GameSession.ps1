# Session-only changes: existing signed journal, exact process identity and guarded restoration.
$script:SessionBackgroundNames=@('chrome.exe','msedge.exe','firefox.exe','Discord.exe','Spotify.exe','steamwebhelper.exe','Teams.exe','ms-teams.exe')
function Get-SessionProcessSnapshot([int]$ProcessId){
    try{
        $process=Get-Process -Id $ProcessId -ErrorAction Stop
        if($process.SessionId -ne [Diagnostics.Process]::GetCurrentProcess().SessionId){return $null}
        $name=$process.ProcessName+'.exe'
        $cim=Get-CimInstance Win32_Process -Filter ("ProcessId="+$ProcessId) -ErrorAction Stop
        $owner=Invoke-CimMethod -InputObject $cim -MethodName GetOwnerSid -ErrorAction Stop
        if($owner.ReturnValue -ne 0 -or $owner.Sid -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value){return $null}
        return [pscustomobject]@{ProcessId=$ProcessId;StartTicks=$process.StartTime.ToUniversalTime().Ticks;ExecutableName=$name;Priority=$process.PriorityClass.ToString();MemoryMB=[math]::Round($process.WorkingSet64/1MB)}
    }catch{return $null}
}
function Get-SessionCandidates {
    $names=@{};foreach($name in $script:SessionBackgroundNames){$names[[IO.Path]::GetFileNameWithoutExtension($name)]=$true}
    $groups=@{}
    foreach($process in @(Get-Process -ErrorAction SilentlyContinue)){
        try{
            if($process.SessionId -ne [Diagnostics.Process]::GetCurrentProcess().SessionId -or -not $names.ContainsKey($process.ProcessName)){continue}
            $name=$process.ProcessName+'.exe'
            if(-not $groups.ContainsKey($name)){$groups[$name]=@{Name=$name;Processes=0;MemoryMB=0}}
            $groups[$name].Processes++;$groups[$name].MemoryMB+=[math]::Round($process.WorkingSet64/1MB)
        }catch{}
    }
    return @($groups.Values | Sort-Object MemoryMB -Descending)
}
function Test-SessionPriorityParams($p){
    $ticks=0L
    return ((Test-ParamInt $p.ProcessId 1 2147483647) -and [long]::TryParse([string]$p.StartTicks,[ref]$ticks) -and $ticks -gt 0 -and $script:SessionBackgroundNames -contains [string]$p.ExecutableName -and $p.Target -in @('BelowNormal','Normal','AboveNormal') -and $p.Expected -in @('BelowNormal','Normal','AboveNormal'))
}
function Test-SessionProcessIdentity($Current,$p){return ($Current -and $Current.StartTicks -eq [long]$p.StartTicks -and $Current.ExecutableName -ieq $p.ExecutableName)}
function Set-SessionProcessPriority {
    param([int]$ProcessId,[long]$StartTicks,[string]$ExecutableName,[string]$Target,[string]$Expected,[switch]$Revert)
    $p=@{ProcessId=$ProcessId;StartTicks=$StartTicks;ExecutableName=$ExecutableName;Target=$Target;Expected=$Expected}
    if(-not (Test-SessionPriorityParams $p)){throw 'SESSION_PARAMS'}
    $current=Get-SessionProcessSnapshot $ProcessId
    if(-not (Test-SessionProcessIdentity $current $p)){if($Revert){return};throw 'SESSION_PROCESS_GONE'}
    if($current.Priority -eq $Target){return}
    if($current.Priority -ne $Expected){if($Revert){Write-Log 'Session: preserving a priority changed externally' 'INFO';return};throw 'SESSION_PROCESS_CHANGED'}
    $process=Get-Process -Id $ProcessId -ErrorAction Stop
    # Check PID reuse again on the actual process object used for writing.
    if($process.StartTime.ToUniversalTime().Ticks -ne $StartTicks){if($Revert){return};throw 'SESSION_PROCESS_GONE'}
    $process.PriorityClass=[Diagnostics.ProcessPriorityClass]::$Target
}
function Test-SessionPriorityState($p,[bool]$Revert){
    $current=Get-SessionProcessSnapshot ([int]$p.ProcessId)
    if(-not (Test-SessionProcessIdentity $current $p)){return $Revert}
    if($Revert){return ($current.Priority -ne $p.Expected)}
    return ($current.Priority -eq $p.Target)
}
function Test-SessionPowerParams($p){
    $target=[guid]::Empty;$expected=[guid]::Empty
    return ([guid]::TryParse([string]$p.Target,[ref]$target) -and [guid]::TryParse([string]$p.Expected,[ref]$expected) -and $target -ne [guid]::Empty -and $expected -ne [guid]::Empty)
}
function Set-SessionPower([string]$Target,[string]$Expected,[switch]$Revert){
    if(-not (Test-SessionPowerParams @{Target=$Target;Expected=$Expected})){throw 'SESSION_PARAMS'}
    $current=Get-ActivePowerSchemeGuid
    if($current -eq $Target){return}
    if($current -ne $Expected){if($Revert){Write-Log 'Session: preserving a power plan changed externally' 'INFO';return};throw 'SESSION_POWER_CHANGED'}
    & powercfg /setactive $Target | Out-Null
    if($LASTEXITCODE -ne 0){throw 'SESSION_POWER_FAILED'}
}
Register-CmdAction -Key 'session.priority' -Validate {param($p) Test-SessionPriorityParams $p} -Build {param($p) "Set-SessionProcessPriority -ProcessId $($p.ProcessId) -StartTicks $($p.StartTicks) -ExecutableName '$($p.ExecutableName)' -Target '$($p.Target)' -Expected '$($p.Expected)'"} -BuildRevert {param($p) "Set-SessionProcessPriority -ProcessId $($p.ProcessId) -StartTicks $($p.StartTicks) -ExecutableName '$($p.ExecutableName)' -Target '$($p.Target)' -Expected '$($p.Expected)' -Revert"} -VerifyApply {param($p) Test-SessionPriorityState $p $false} -VerifyRevert {param($p) Test-SessionPriorityState $p $true}
Register-CmdAction -Key 'session.power' -Validate {param($p) Test-SessionPowerParams $p} -Build {param($p) "Set-SessionPower -Target '$($p.Target)' -Expected '$($p.Expected)'"} -BuildRevert {param($p) "Set-SessionPower -Target '$($p.Target)' -Expected '$($p.Expected)' -Revert"} -VerifyApply {param($p) (Get-ActivePowerSchemeGuid) -eq $p.Target} -VerifyRevert {param($p) (Get-ActivePowerSchemeGuid) -ne $p.Expected}
function Start-GamingSession {
    param([string]$Goal,[string[]]$BackgroundNames=@(),[bool]$PowerBoost=$false,$CancellationState=$null)
    if($Goal -notin @('Balanced','Competitive','Streaming')){throw 'GAME_GOAL'}
    if(@(Get-Journal | Where-Object TweakId -eq 'util-game-session').Count){throw 'SESSION_RECOVERY_PENDING'}
    foreach($name in $BackgroundNames){if($script:SessionBackgroundNames -notcontains $name){throw 'SESSION_PARAMS'}}
    $context=Get-CompatibilityContext
    if(-not $context.Hardware.Available -or $context.Build -lt 19041){throw 'POLICY_WINDOWS'}
    if($PowerBoost -and $context.Hardware.IsLaptop -and $context.Power -ne 'AC'){throw 'POLICY_AC'}
    $changes=0;$skipped=0
    $tx=Invoke-TweakTransaction -TweakId 'util-game-session' -Apply {
        if($PowerBoost){
            $old=Get-ActivePowerSchemeGuid;$target='8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
            if($old -ne $target){Invoke-TweakCmd -TweakId 'util-game-session' -Action 'session.power' -ApplyParams @{Target=$target;Expected=$old} -RevertParams @{Target=$old;Expected=$target}}
        }
        foreach($name in @($BackgroundNames | Select-Object -Unique)){
            foreach($process in @(Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($name)) -ErrorAction SilentlyContinue | Select-Object -First 64)){
                if($CancellationState -and $CancellationState.CancelRequested){throw 'SESSION_CANCELLED'}
                $snapshot=Get-SessionProcessSnapshot $process.Id
                if(-not $snapshot -or $snapshot.Priority -notin @('Normal','AboveNormal')){continue}
                $ap=@{ProcessId=$snapshot.ProcessId;StartTicks=$snapshot.StartTicks;ExecutableName=$snapshot.ExecutableName;Target='BelowNormal';Expected=$snapshot.Priority}
                $rp=@{ProcessId=$snapshot.ProcessId;StartTicks=$snapshot.StartTicks;ExecutableName=$snapshot.ExecutableName;Target=$snapshot.Priority;Expected='BelowNormal'}
                Invoke-TweakCmd -TweakId 'util-game-session' -Action 'session.priority' -ApplyParams $ap -RevertParams $rp
            }
        }
    }
    if(-not $tx.Ok){throw $tx.Error}
    return [pscustomobject]@{Goal=$Goal;StartedUtc=[datetime]::UtcNow.ToString('o');Changes=@(Get-Journal | Where-Object TweakId -eq 'util-game-session').Count;Ram=(Get-RamStats)}
}
function Stop-GamingSession($CancellationState=$null){return (Restore-SelectedTweaks -TweakIds @('util-game-session') -CancellationState $CancellationState)}
