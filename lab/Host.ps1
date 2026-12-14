# Host orchestration. Functions only; no VM is modified on import.
function Resolve-LabVM([string]$VMName){
    if([string]::IsNullOrWhiteSpace($VMName) -or $VMName -match '[*?\[\]]'){throw 'An exact VM name is required; wildcards are forbidden'}
    $machines=@(Get-VM -Name $VMName -ErrorAction Stop | Where-Object Name -eq $VMName)
    if($machines.Count -ne 1){throw 'VM selection must resolve to one exact machine'}
    if($machines[0].State -ne 'Running'){throw 'The disposable guest must be running before starting the lab'}
    return $machines[0]
}
function Assert-LabCheckpoint($VM,$Checkpoint,[string]$RunId){
    if(-not $Checkpoint -or "$($Checkpoint.VMId)" -ne "$($VM.Id)" -or $Checkpoint.Name -ne ('ISOMETRY-LAB-'+$RunId) -or -not $Checkpoint.Id){throw 'Checkpoint identity does not belong to this VM and lab run'}
}
function New-LabPayload([string]$ProductRoot,[string]$Destination){
    $files=@('ISOMETRY_v5_AETHER.exe','IsometryProtocol.ps1','Engine\Core.ps1','Engine\Catalog.ps1','Engine\Contracts.json','Engine\Locales.json','Engine\Lang.txt','Engine\icon.png','Engine\Presentation.ps1','Engine\Planning.ps1','Engine\Measurements.ps1','Engine\WorkflowUI.ps1','Engine\GameSession.ps1','Engine\GameConfig.ps1','Engine\Gaming.ps1','Engine\Capture.ps1','Engine\ExperienceUI.ps1','Engine\Network.ps1','Engine\NetworkUI.ps1','tools\PresentMon\PresentMon-2.6.0-x64.exe','tools\PresentMon\LICENSE.txt','Engine\Operations.ps1','Engine\Worker.ps1','Engine\WorkerBootstrap.ps1','Profiles\uso_general.json','Profiles\gaming_competitivo.json','Profiles\streaming.json','Profiles\avanzado.json','lab\Common.ps1','lab\Run-GuestCase.ps1','lab\Matrix.json')
    New-Item -ItemType Directory -Path $Destination -Force -ErrorAction Stop | Out-Null
    foreach($name in $files){$source=Join-Path $ProductRoot $name;$target=Join-Path $Destination $name;if(-not (Test-Path -LiteralPath $source -PathType Leaf)){throw "Missing payload: $name"};New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force -ErrorAction Stop | Out-Null;Copy-Item -LiteralPath $source -Destination $target -ErrorAction Stop}
    return (Get-LabPayloadHash $Destination)
}
function Get-LabRemotePlatform($Session){
    Invoke-Command -Session $Session -ScriptBlock {
        $computer=Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
        $product=Get-CimInstance Win32_ComputerSystemProduct -ErrorAction Stop
        $os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $bootEvent=Get-WinEvent -FilterHashtable @{LogName='System';ProviderName='Microsoft-Windows-Kernel-General';Id=12} -MaxEvents 1 -ErrorAction Stop
        if(-not $bootEvent -or -not $bootEvent.TimeCreated){throw 'Kernel boot event unavailable'}
        $bootIdentity=('{0}:{1}' -f $bootEvent.RecordId,$bootEvent.TimeCreated.ToUniversalTime().Ticks)
        $principal=New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        [pscustomobject]@{Manufacturer=$computer.Manufacturer;Model=$computer.Model;UUID="$($product.UUID)";Boot=$bootIdentity;BootUtc=$os.LastBootUpTime.ToUniversalTime().ToString('o');OS=$os.Caption;Build=$os.BuildNumber;Admin=$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)}
    } -ErrorAction Stop
}
function Connect-LabGuest($Context,[string]$PreviousBoot=''){
    $timer=[Diagnostics.Stopwatch]::StartNew();$last='Guest not ready'
    while($timer.Elapsed.TotalSeconds -lt $Context.BootTimeout){
        $session=$null
        try {
            $session=New-PSSession -VMId $Context.VM.Id -Credential $Context.Credential -ErrorAction Stop
            $platform=Get-LabRemotePlatform $session
            if($platform.Manufacturer -ne 'Microsoft Corporation' -or $platform.Model -ne 'Virtual Machine' -or -not $platform.Admin){throw 'Guest identity or administrator requirement failed'}
            if($Context.UUID -and $platform.UUID -ne $Context.UUID){throw 'Guest UUID changed'}
            if($PreviousBoot -and $platform.Boot -eq $PreviousBoot){throw 'Guest has not rebooted yet'}
            $Context.UUID=$platform.UUID;$Context.Platform=$platform;$Context.Session=$session
            return
        } catch {$last=$_.Exception.Message;if($session){Remove-PSSession $session -ErrorAction SilentlyContinue};Start-Sleep -Seconds 2}
    }
    throw "Guest connection/reboot timeout: $last"
}
function Invoke-LabGuestPhase($Context,[string]$Phase,[string]$CaseId){
    $job=Invoke-Command -Session $Context.Session -ScriptBlock {
        param($RunId,$ExpectedUUID,$Phase,$CaseId)
        $productRoot=Join-Path (Join-Path ($env:SystemDrive+'\IsometryLab') ([guid]$RunId).ToString('N')) 'Product'
        & (Join-Path $productRoot 'lab\Run-GuestCase.ps1') -Phase $Phase -RunId $RunId -ExpectedUUID $ExpectedUUID -CaseId $CaseId
    } -ArgumentList $Context.RunId,$Context.UUID,$Phase,$CaseId -AsJob -ErrorAction Stop
    try {
        $done=Wait-Job -Job $job -Timeout $Context.PhaseTimeout
        if(-not $done){Stop-Job -Job $job -ErrorAction SilentlyContinue;throw "Guest phase timed out: $Phase"}
        $result=@(Receive-Job -Job $job -ErrorAction Stop)
        if($result.Count -ne 1){throw 'Guest phase did not return one structured result'}
        return $result[0]
    } finally {Remove-Job -Job $job -Force -ErrorAction SilentlyContinue}
}
function Restore-LabCheckpoint($Context){
    if(-not $Context.Checkpoint){return}
    if($Context.Session){Remove-PSSession $Context.Session -ErrorAction SilentlyContinue;$Context.Session=$null}
    $vm=Get-VM -Id $Context.VM.Id -ErrorAction Stop
    $snapshot=@(Get-VMSnapshot -VM $vm -ErrorAction Stop | Where-Object Id -eq $Context.Checkpoint.Id)
    if($snapshot.Count -ne 1){throw 'Owned checkpoint disappeared; refusing a guessed restore'}
    Assert-LabCheckpoint $vm $snapshot[0] $Context.RunId
    Restore-VMSnapshot -VMSnapshot $snapshot[0] -Confirm:$false -ErrorAction Stop
    $vm=Get-VM -Id $Context.VM.Id -ErrorAction Stop
    if($vm.State -eq 'Off'){Start-VM -VM $vm -ErrorAction Stop | Out-Null}
    Connect-LabGuest $Context
}
function New-HyperVLabBackend {
    return @{
        Mode='HyperV'
        Prepare={param($c)
            foreach($command in @('Get-VM','Checkpoint-VM','Get-VMSnapshot','Restore-VMSnapshot')){[void](Get-Command $command -ErrorAction Stop)}
            $platform=Get-LabPlatform
            if(-not $platform.Admin){throw 'Run the Hyper-V controller in an elevated PowerShell session'}
            $c.VM=Resolve-LabVM $c.VMName
            Connect-LabGuest $c
            if($c.UUID -eq $platform.UUID){throw 'Host and guest UUID are identical; refusing lab execution'}
            $c.Checkpoint=Checkpoint-VM -VM $c.VM -SnapshotName ('ISOMETRY-LAB-'+$c.RunId) -Passthru -ErrorAction Stop
            Assert-LabCheckpoint $c.VM $c.Checkpoint $c.RunId
        }
        Reset={param($c) Restore-LabCheckpoint $c}
        Stage={param($c)
            $guestRoot=Invoke-Command -Session $c.Session -ScriptBlock {param($RunId,$UUID)
                $computer=Get-CimInstance Win32_ComputerSystem -ErrorAction Stop;$id=(Get-CimInstance Win32_ComputerSystemProduct -ErrorAction Stop).UUID
                if($computer.Manufacturer -ne 'Microsoft Corporation' -or $computer.Model -ne 'Virtual Machine' -or $id -ne $UUID){throw 'Guest copy guard failed'}
                $root=Join-Path ($env:SystemDrive+'\IsometryLab') ([guid]$RunId).ToString('N')
                if(Test-Path -LiteralPath $root){throw 'Lab directory already exists after checkpoint restore'}
                New-Item -ItemType Directory -Path $root -ErrorAction Stop | Out-Null
                return $root
            } -ArgumentList $c.RunId,$c.UUID -ErrorAction Stop
            Copy-Item -LiteralPath $c.Payload -Destination (Join-Path $guestRoot 'Product') -ToSession $c.Session -Recurse -ErrorAction Stop
            $marker=@{RunId=$c.RunId;UUID=$c.UUID;VMId="$($c.VM.Id)";CheckpointId="$($c.Checkpoint.Id)";PayloadHash=$c.PayloadHash;IncludeHighRisk=[bool]$c.IncludeHighRisk}
            Invoke-Command -Session $c.Session -ScriptBlock {param($Root,$Marker)
                $destination=Join-Path $Root 'authorization.json'
                [IO.File]::WriteAllText($destination,($Marker | ConvertTo-Json -Depth 5),(New-Object Text.UTF8Encoding($false)))
            } -ArgumentList $guestRoot,$marker -ErrorAction Stop
        }
        Phase={param($c,$phase,$caseId) Invoke-LabGuestPhase $c $phase $caseId}
        Reboot={param($c)
            $before=$c.Platform.Boot
            try {
                Invoke-Command -Session $c.Session -ScriptBlock {param($UUID)
                    $computer=Get-CimInstance Win32_ComputerSystem -ErrorAction Stop;$id=(Get-CimInstance Win32_ComputerSystemProduct -ErrorAction Stop).UUID
                    if($computer.Manufacturer -ne 'Microsoft Corporation' -or $computer.Model -ne 'Virtual Machine' -or $id -ne $UUID){throw 'Guest reboot guard failed'}
                    shutdown.exe /r /t 0
                    if($LASTEXITCODE -ne 0){throw 'Guest reboot request failed'}
                } -ArgumentList $c.UUID -ErrorAction Stop
            } catch {
                # A reboot can close the transport. Only a changed boot identity confirms it.
                $c.RebootTransportMessage=$_.Exception.Message
            }
            Remove-PSSession $c.Session -ErrorAction SilentlyContinue;$c.Session=$null
            Connect-LabGuest $c $before
        }
        Finalize={param($c)
            if($c.Checkpoint){Restore-LabCheckpoint $c;$c.Restored=$true}
            if($c.Session){Remove-PSSession $c.Session -ErrorAction SilentlyContinue;$c.Session=$null}
        }
    }
}
function Get-LabPhaseStatus($Result){if($Result.Status){return $Result.Status};return $Result.LastStatus}
function Invoke-LabMatrix {
    param([string[]]$CaseIds,[hashtable]$Backend,[hashtable]$Context,[string]$EvidenceRoot)
    foreach($id in $CaseIds){if($id -notmatch '^[a-z0-9][a-z0-9_.-]*$'){throw 'Invalid lab case id'}}
    $report=[pscustomobject]@{RunId=$Context.RunId;Execution=$Backend.Mode;Status='Running';StartedUtc=[datetime]::UtcNow.ToString('o');CompletedUtc='';VMName=$Context.VMName;UUID='';CheckpointId='';CheckpointRetained=$false;VMRestored=$false;PayloadHash=$Context.PayloadHash;Preflight=$null;Cases=@();Error='';RestoreError=''}
    $reportPath=Join-Path $EvidenceRoot 'summary.json'
    try {
        & $Backend.Prepare $Context
        $report.UUID=$Context.UUID;$report.CheckpointId="$($Context.Checkpoint.Id)";$report.CheckpointRetained=[bool]$Context.Checkpoint
        foreach($id in $CaseIds){
            $case=[pscustomobject]@{Id=$id;Status='Running';Phases=@();Error=''}
            try {
                & $Backend.Reset $Context
                & $Backend.Stage $Context
                if(-not $report.Preflight){
                    $report.Preflight=& $Backend.Phase $Context 'Preflight' ''
                    if((Get-LabPhaseStatus $report.Preflight) -ne 'Passed'){throw 'Guest source/EXE preflight failed'}
                }
                $applied=& $Backend.Phase $Context 'Apply' $id;$case.Phases+=,$applied
                $status=Get-LabPhaseStatus $applied
                if($status -in @('Skipped','Unsupported','NoOp')){$case.Status=$status}
                elseif($status -ne 'Passed'){
                    $case.Status='Failed'
                    if($applied.Stage -eq 'ApplyFailed'){$case.Phases+=,(& $Backend.Phase $Context 'Revert' $id)}
                } else {
                    & $Backend.Reboot $Context
                    $case.Phases+=,(& $Backend.Phase $Context 'VerifyAppliedBoot' $id)
                    $reverted=& $Backend.Phase $Context 'Revert' $id;$case.Phases+=,$reverted
                    if((Get-LabPhaseStatus $reverted) -eq 'Passed'){
                        & $Backend.Reboot $Context
                        $case.Phases+=,(& $Backend.Phase $Context 'VerifyRevertedBoot' $id)
                    }
                    $case.Status=if($case.Phases.Count -eq 4 -and @($case.Phases | Where-Object {(Get-LabPhaseStatus $_) -ne 'Passed'}).Count -eq 0){'Passed'}else{'Failed'}
                }
            } catch {$case.Status='Failed';$case.Error=$_.Exception.Message}
            $report.Cases+=,$case
            # Evidence is persisted before any checkpoint restoration can erase the guest.
            Write-LabJson (Join-Path $EvidenceRoot ('case-'+$id+'.json')) $case
            Write-LabJson $reportPath $report
            if($report.Preflight -and (Get-LabPhaseStatus $report.Preflight) -ne 'Passed'){throw 'Guest preflight failed; the remaining cases were not executed'}
            try {& $Backend.Reset $Context}catch{throw "Cannot restore baseline after $id : $($_.Exception.Message)"}
        }
        $report.Status=if(@($report.Cases | Where-Object Status -eq 'Failed').Count){'Failed'}elseif(@($report.Cases | Where-Object Status -eq 'Passed').Count){'PassedWithCoverageLimits'}else{'NoCasesValidated'}
    } catch {$report.Status='Blocked';$report.Error=$_.Exception.Message}
    finally {
        try {& $Backend.Finalize $Context;$report.VMRestored=[bool]$Context.Restored}catch{$report.Status='Blocked';$report.RestoreError=$_.Exception.Message}
        foreach($id in $CaseIds){if($id -notin @($report.Cases | ForEach-Object Id)){$report.Cases+=,[pscustomobject]@{Id=$id;Status='NotRun';Phases=@();Error=$report.Error}}}
        $report.CompletedUtc=[datetime]::UtcNow.ToString('o')
        Write-LabJson $reportPath $report
    }
    return $report
}
