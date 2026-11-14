# Runs only on the engine thread; never references WPF controls.
$script:Lang=$Context.Lang
$script:PolicyContext=$null
$clock=[Diagnostics.Stopwatch]::StartNew()
$result=[pscustomobject]@{Kind=$Request.Kind;RequestedIds=@();SuccessIds=@();FailIds=@();OkCount=0;FailCount=0;SkipCount=0;Completed=0;Total=0;Cancelled=$false;Data=@{};Error='';DurationMs=0}
if($Request.Kind -eq 'apply'){$result.RequestedIds=@($Request.Payload.Ids);$result.Total=$result.RequestedIds.Count;$State.Total=$result.Total}
function Send-OperationEvent($Id,$Status,$Message){ $State.CurrentId=$Id; $State.Events.Enqueue([pscustomobject]@{Id=$Id;Status=$Status;Message=$Message}) }
function Invoke-WorkerTweak($Tweak){
    $State.CurrentId=$Tweak.Id
    # Refresh battery state at the point of mutation; a prior GUI preview grants no bypass.
    if(-not $script:PolicyContext){$script:PolicyContext=Get-CompatibilityContext}
    if($script:PolicyContext.Hardware.IsLaptop){$script:PolicyContext.Power=Get-AcPowerState}
    $eligibility=Get-TweakEligibility $Tweak $script:PolicyContext
    if(-not $eligibility.Allowed){throw ('Compatibility: '+$Tweak.Id+' '+($eligibility.Reasons -join ', '))}
    $tx=Invoke-TweakTransaction -TweakId $Tweak.Id -Apply $Tweak.Apply -ApplyArgs @($Tweak.Id)
    if($tx.Ok -and $tx.Skipped){$result.SkipCount++; Send-OperationEvent $Tweak.Id 'SKIP' (Get-Locale 'UI_TWEAK_SKIPPED')}
    elseif($tx.Ok){$result.OkCount++;$result.SuccessIds+=,$Tweak.Id; Send-OperationEvent $Tweak.Id 'OK' $Tweak.Name}
    else{$result.FailCount++;$result.FailIds+=,$Tweak.Id; Send-OperationEvent $Tweak.Id 'ERROR' $tx.Error}
    $result.Completed++;$State.Completed=$result.Completed
}
try {
    $payload=$Request.Payload
    if($State.CancelRequested){$result.Cancelled=$true}
    else {
        switch($Request.Kind){
            'apply' {
                if(@(Get-Journal | Where-Object TweakId -eq 'util-game-session').Count){throw 'SESSION_STOP_FIRST'}
                $ids=@($payload.Ids | Select-Object -Unique)
                if($ids.Count -eq 0){throw 'Seleccion vacia'}
                foreach($id in $ids){
                    $tweak=$script:Catalog | Where-Object Id -eq $id | Select-Object -First 1
                    if(-not $tweak -or $tweak.Informational){throw "Ajuste no aplicable: $id"}
                }
                $script:PolicyContext=Get-CompatibilityContext
                Assert-OptimizationPlan (New-OptimizationPlan -Ids $ids -Context $script:PolicyContext)
                $result.RequestedIds=$ids; $result.Total=$ids.Count; $State.Total=$ids.Count
                foreach($tweak in @($script:Catalog | Where-Object {$_.Id -in $ids})){
                    if($State.CancelRequested){$result.Cancelled=$true;break}
                    Invoke-WorkerTweak $tweak
                }
            }
            {$_ -in @('revert-selected','revert-all')} {
                $entries=@(Get-Journal)
                if($Request.Kind -eq 'revert-selected'){$entries=@($entries | Where-Object {$_.TweakId -in @($payload.Ids)})}
                $result.Total=$entries.Count; $State.Total=$entries.Count
                $restored=if($Request.Kind -eq 'revert-all'){Restore-AllTweaks -CancellationState $State}else{Restore-SelectedTweaks -TweakIds @($payload.Ids) -CancellationState $State}
                $result.OkCount=$restored.Reverted; $result.FailCount=$restored.Failed; $result.Completed=$restored.Reverted+$restored.Failed
                $result.Cancelled=[bool]$restored.Cancelled
            }
            'game-config-apply' {
                if(@(Get-Journal | Where-Object TweakId -eq 'util-game-session').Count){throw 'SESSION_STOP_FIRST'}
                $game=@((Get-GameLibrary -ManualFile (Join-Path $script:ProfDir 'library_local.json')).Games | Where-Object Key -ceq $payload.GameKey)
                if($game.Count -ne 1 -or (Get-GameConfigId $game[0]) -ne $payload.GameId){throw 'GAME_CONFIG_UNSUPPORTED'}
                if(@(Get-GamingProcesses $game[0]).Count){throw 'GAME_CONFIG_RUNNING'}
                $plan=New-GameConfigPlan $payload.GameId $payload.Preset ([int]$payload.FrameCap)
                if($payload.SourceHash -notmatch '^[A-Fa-f0-9]{64}$' -or $plan.SourceHash -ne $payload.SourceHash){throw 'GAME_CONFIG_CHANGED'}
                $result.Data.Applied=Apply-GameConfigPlan $plan;$result.OkCount=1
            }
            'game-config-revert' {
                if(@(Get-Journal | Where-Object TweakId -eq 'util-game-session').Count){throw 'SESSION_STOP_FIRST'}
                $library=Get-GameLibrary -ManualFile (Join-Path $script:ProfDir 'library_local.json')
                foreach($game in $library.Games){if((Get-GameConfigId $game) -and @(Get-GamingProcesses $game).Count){throw 'GAME_CONFIG_RUNNING'}}
                $result.Data.Recovery=Restore-SelectedTweaks -TweakIds @('util-game-config') -CancellationState $State
                $result.OkCount=$result.Data.Recovery.Reverted;$result.FailCount=$result.Data.Recovery.Failed
            }
            'network-scan' {$result.Data.Network=Get-NetworkSnapshot;$result.OkCount=1}
            'network-diagnose' {$result.Data.Network=Invoke-NetworkDiagnosis -Target $payload.Target -State $State;$result.Cancelled=$result.Data.Network.Cancelled;$result.OkCount=1}
            'network-dns' {$result.Data.Network=Invoke-NetworkDnsBenchmark -InterfaceIndex ([int]$payload.InterfaceIndex) -State $State;$result.Cancelled=$result.Data.Network.Cancelled;$result.OkCount=1}
            'product-scan' {$result.Data.Snapshot=Get-GamingSnapshot $payload.Goal;$result.OkCount=1}
            'session-start' {
                $result.Data.Session=Start-GamingSession -Goal $payload.Goal -BackgroundNames @($payload.BackgroundNames) -PowerBoost ([bool]$payload.PowerBoost) -CancellationState $State
                $result.OkCount=$result.Data.Session.Changes
            }
            'session-end' {
                $result.Data.Recovery=Stop-GamingSession -CancellationState $State
                $result.OkCount=$result.Data.Recovery.Reverted;$result.FailCount=$result.Data.Recovery.Failed
            }
            'capture-native' {
                $capture=Invoke-NativeGameCapture -ProcessId ([int]$payload.ProcessId) -StartTicks ([long]$payload.StartTicks) -Duration ([int]$payload.Duration) -State $State
                $result.Data.Capture=$capture
                if($State.CancelRequested){$result.Cancelled=$true;$result.Data.SavedOnly=$true;break}
                $parsed=Read-FrameCaptureFile $capture.File
                $result.Data.Group=$payload.Group;$result.Data.Captures=@();$result.Data.Choices=@()
                $result.Data.Request=@{Files=@($capture.File);Group=$payload.Group;Conditions=$payload.Conditions}
                if($parsed.Streams.Count -eq 1){
                    $measured=New-FrameCapture -File $parsed -StreamKey $parsed.Streams[0].Key -Conditions $payload.Conditions
                    if($measured.Metrics.Frames -lt 300 -or $measured.Metrics.DurationSeconds -lt 10){throw 'MEASURE_TOO_SHORT'}
                    $result.Data.Captures=@($measured)
                }else{
                    $result.Data.Choices=@([pscustomobject]@{SourceHash=$parsed.SourceHash;FileName=[IO.Path]::GetFileName($capture.File);Streams=@($parsed.Streams | ForEach-Object {[pscustomobject]@{Key=$_.Key;Application=$_.Application;PID=$_.PID;SwapChain=$_.SwapChain;Frames=$_.Values.Count}})})
                }
                $result.OkCount=1
            }
            'measure-import' {
                $files=@($payload.Files | Select-Object -Unique)
                if($files.Count -eq 0 -or $files.Count -gt 8 -or $payload.Group -notin @('Baseline','After')){throw 'MEASURE_FILE_LIMIT'}
                $result.Total=$files.Count;$State.Total=$files.Count;$result.Data.Group=$payload.Group;$result.Data.Captures=@();$result.Data.Choices=@();$result.Data.Request=$payload
                foreach($file in $files){
                    if($State.CancelRequested){$result.Cancelled=$true;break}
                    $State.CurrentId=[IO.Path]::GetFileName($file)
                    $parsed=Read-FrameCaptureFile $file
                    $streamKey=if($payload.StreamSelections -and $payload.StreamSelections.ContainsKey($parsed.SourceHash)){$payload.StreamSelections[$parsed.SourceHash]}elseif($parsed.Streams.Count -eq 1){$parsed.Streams[0].Key}else{$null}
                    if(-not $streamKey){
                        $result.Data.Choices+=,[pscustomobject]@{SourceHash=$parsed.SourceHash;FileName=[IO.Path]::GetFileName($file);Streams=@($parsed.Streams | ForEach-Object {[pscustomobject]@{Key=$_.Key;Application=$_.Application;PID=$_.PID;SwapChain=$_.SwapChain;Frames=$_.Values.Count}})}
                        $result.Completed++;$State.Completed=$result.Completed;continue
                    }
                    $capture=New-FrameCapture -File $parsed -StreamKey $streamKey -Conditions $payload.Conditions
                    if($capture.Metrics.Frames -lt 300 -or $capture.Metrics.DurationSeconds -lt 10){throw 'MEASURE_TOO_SHORT'}
                    $result.Data.Captures+=,$capture;$result.OkCount++;$result.Completed++;$State.Completed=$result.Completed
                }
            }
            'backup' {
                $State.CurrentId='restore-point'
                $result.Total=2;$State.Total=2
                $result.Data.RestorePoint=New-RestorePointSafe -Description 'ISOMETRY'
                $result.Completed=1;$State.Completed=1
                if($result.Data.RestorePoint){$result.OkCount++}else{$result.FailCount++}
                if($State.CancelRequested){$result.Cancelled=$true}
                else {
                    $State.CurrentId='registry-backup'
                    $result.Data.RegistryBackup=Backup-RegistryHives
                    $result.Completed=2;$State.Completed=2;$result.OkCount++
                }
            }
            'clean-analyze' { $State.CurrentId='clean-analyze'; $result.Data.Bytes=Get-CleanerAnalysis @($payload.Items); $result.OkCount=1 }
            'clean' {
                $State.CurrentId='clean'
                $result.Data.Cleaner=Invoke-Cleaner -Items @($payload.Items) -CancellationState $State
                $result.OkCount=$result.Data.Cleaner.Deleted; $result.FailCount=$result.Data.Cleaner.Failed; $result.Cancelled=[bool]$result.Data.Cleaner.Cancelled
            }
            'rescue' {
                $ids=@('net-ncsi-repair','net-ntp-sync','net-root-ca-update'); $result.Total=4; $State.Total=4
                foreach($id in $ids){
                    if($State.CancelRequested){$result.Cancelled=$true;break}
                    Invoke-WorkerTweak ($script:Catalog | Where-Object Id -eq $id | Select-Object -First 1)
                }
                if(-not $State.CancelRequested){
                    $State.CurrentId='winsock'
                    $tx=Invoke-TweakTransaction -TweakId 'util-network-rescue' -Apply { Invoke-TweakCmd -TweakId 'util-network-rescue' -Action 'net.winsock-reset' -ApplyParams @{} -NoRevert }
                    if($tx.Ok){$result.OkCount++}else{$result.FailCount++; Send-OperationEvent 'winsock' 'ERROR' $tx.Error}
                    $result.Completed++;$State.Completed=$result.Completed
                } else {$result.Cancelled=$true}
            }
            'dns' {
                $State.CurrentId='dns'
                $servers=@($payload.Servers)
                if($servers.Count -eq 0 -or @($servers | Where-Object {-not (Test-IPv4Address $_)}).Count -gt 0){throw 'Servidores DNS invalidos'}
                $map=if($payload.InterfaceIndex){Get-NetworkDnsChangeMap ([int]$payload.InterfaceIndex)}else{Get-DnsRevertMap}
                if($map.Count -eq 0){throw 'No hay adaptadores activos'}
                $tx=Invoke-TweakTransaction -TweakId 'util-dns-benchmark' -Apply {
                    param($servers,$map)
                    Invoke-TweakCmd -TweakId 'util-dns-benchmark' -Action 'dns.set-servers' -ApplyParams @{Servers=$servers;Adapters=@($map.Keys)} -RevertParams @{Map=$map}
                } -ApplyArgs @($servers,$map)
                if(-not $tx.Ok){throw $tx.Error};$result.OkCount=1;$result.Data.Servers=$servers
            }
            'ram' {$State.CurrentId='ram';$result.Data.Ram=Clear-StandbyMemory;$result.OkCount=1}
            'maintenance' {$State.CurrentId='maintenance';$result.Data.Maintenance=Invoke-AppMaintenance -Days 30 -CancellationState $State;$result.OkCount=$result.Data.Maintenance.Items;$result.FailCount=$result.Data.Maintenance.Failed;$result.Cancelled=$result.Data.Maintenance.Cancelled}
            default {throw "Operacion desconocida: $($Request.Kind)"}
        }
    }
} catch {
    $result.Error=$_.Exception.Message; $result.FailCount++
    Send-OperationEvent $State.CurrentId 'ERROR' $result.Error
} finally {
    $clock.Stop();$result.DurationMs=[int]$clock.ElapsedMilliseconds
    $State.Completed=$result.Completed
    try { Add-HistoryEntry $Request.Kind $(if($result.Error -or $result.FailCount){'ERROR'}elseif($result.Cancelled){'CANCELLED'}else{'OK'}) "ok $($result.OkCount) | fail $($result.FailCount) | skip $($result.SkipCount) | cancelled $($result.Cancelled)" $result.DurationMs } catch {}
    $State.Result=$result;$State.Complete=$true
}
