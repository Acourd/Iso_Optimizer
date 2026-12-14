[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Preflight','Apply','VerifyAppliedBoot','Revert','VerifyRevertedBoot')][string]$Phase,
    [Parameter(Mandatory)][string]$RunId,
    [Parameter(Mandatory)][string]$ExpectedUUID,
    [string]$CaseId=''
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Common.ps1"
# This guard runs BEFORE loading the optimizer or creating any directory.
$platform=Assert-LabGuest -ExpectedUUID $ExpectedUUID -RunId $RunId
$runRoot=Get-LabRunPath $RunId
$markerPath=Join-Path $runRoot 'authorization.json'
if(-not (Test-Path -LiteralPath $markerPath)){throw 'LAB_AUTH: missing controller authorization'}
$marker=Get-Content -LiteralPath $markerPath -Raw -Encoding UTF8 | ConvertFrom-Json
$productRoot=Split-Path $PSScriptRoot -Parent
$checkpointId=[guid]::Empty;$vmId=[guid]::Empty
if($marker.IncludeHighRisk -isnot [bool] -or -not [guid]::TryParse("$($marker.CheckpointId)",[ref]$checkpointId) -or $checkpointId -eq [guid]::Empty -or -not [guid]::TryParse("$($marker.VMId)",[ref]$vmId) -or $vmId -eq [guid]::Empty){throw 'LAB_AUTH: invalid checkpoint or risk opt-in'}
if($marker.RunId -ne $RunId -or $marker.UUID -ne $ExpectedUUID -or $marker.PayloadHash -ne (Get-LabPayloadHash $productRoot) -or -not $marker.CheckpointId){throw 'LAB_AUTH: invalid controller authorization or changed payload'}
if($Phase -eq 'Preflight'){
    $sourceResult=Join-Path $runRoot 'source-selftest.txt';$exeResult=Join-Path $runRoot 'exe-selftest.txt'
    $previousNoShow=$env:ISOMETRIA_NOSHOW;$previousResult=$env:ISOMETRIA_SELFTEST_FILE
    try {
        $env:ISOMETRIA_NOSHOW='1'
        $env:ISOMETRIA_SELFTEST_FILE=$sourceResult
        $source=Join-Path $productRoot 'IsometryProtocol.ps1'
        $process=Start-Process -FilePath "$PSHOME\powershell.exe" -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',('"'+$source+'"')) -WindowStyle Hidden -PassThru
        if(-not $process.WaitForExit(60000)){$process.Kill();throw 'Source selftest timed out'}
        if($process.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $sourceResult)){throw 'Source selftest failed in guest'}
        $env:ISOMETRIA_SELFTEST_FILE=$exeResult
        $process=Start-Process -FilePath (Join-Path $productRoot 'ISOMETRY_v5_AETHER.exe') -WindowStyle Hidden -PassThru
        if(-not $process.WaitForExit(60000)){$process.Kill();throw 'EXE selftest timed out'}
        if($process.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $exeResult)){throw 'EXE selftest failed in guest'}
        $left=(Get-Content -LiteralPath $sourceResult -Raw).Trim();$right=(Get-Content -LiteralPath $exeResult -Raw).Trim()
        if($left -notmatch '^SELFTEST:' -or $left -ne $right){throw 'Guest source/EXE behavior differs'}
        return [pscustomobject]@{Status='Passed';Stage='Preflight';Platform=$platform;Selftest=$left;ExeHash=(Get-FileHash -LiteralPath (Join-Path $productRoot 'ISOMETRY_v5_AETHER.exe')).Hash}
    } finally {$env:ISOMETRIA_NOSHOW=$previousNoShow;$env:ISOMETRIA_SELFTEST_FILE=$previousResult}
}
$env:LOCALAPPDATA=Join-Path $runRoot 'LocalAppData'
$script:RuntimeRoot=$productRoot
. "$productRoot\Engine\Core.ps1"
. "$productRoot\Engine\Catalog.ps1"
$tweak=$script:Catalog | Where-Object Id -eq $CaseId | Select-Object -First 1
if(-not $tweak){throw 'LAB_CASE: unknown catalog case'}
$CaseId=$tweak.Id
$matrix=Get-Content "$PSScriptRoot\Matrix.json" -Raw -Encoding UTF8 | ConvertFrom-Json
if($matrix.Excluded.PSObject.Properties.Name -contains $CaseId -or $tweak.Informational){return [pscustomobject]@{Status='Skipped';Stage=$Phase;TweakId=$CaseId;Reason='No persistent reversible action'}}
if($tweak.Risk -in @('High','Danger') -and -not $marker.IncludeHighRisk){return [pscustomobject]@{Status='Skipped';Stage=$Phase;TweakId=$CaseId;Reason='High-risk opt-in required'}}
$script:Journal=Join-Path $runRoot ('journal-'+$CaseId+'.json')
$statePath=Join-Path $runRoot ('case-'+$CaseId+'.json')
$contract=(Get-JournalContracts)[$CaseId]
if($Phase -eq 'Apply'){
    if(Test-Path -LiteralPath $statePath){throw 'LAB_STATE: case already started; restore checkpoint first'}
    if(-not (Test-LabHardware $tweak (Get-HardwareInfo))){return [pscustomobject]@{Status='Skipped';Stage=$Phase;TweakId=$CaseId;Reason='Required hardware is not exposed to this guest'}}
    try {$before=Get-LabSnapshot $contract} catch {return [pscustomobject]@{Status='Unsupported';Stage=$Phase;TweakId=$CaseId;Reason=$_.Exception.Message}}
    $state=[pscustomobject]@{RunId=$RunId;UUID=$ExpectedUUID;PayloadHash=$marker.PayloadHash;TweakId=$CaseId;Stage='BeforeApply';ApplyBoot=$platform.Boot;RevertBoot='';Before=$before;After=$null;EntryIds=@();NativeChecks=@();Results=@();LastStatus='Running'}
    Write-LabJson $statePath $state
    $script:LabOriginalCommand=(Get-Item Function:Invoke-TweakCmd).ScriptBlock
    $script:LabNativeChecks=New-Object 'System.Collections.Generic.List[object]'
    function Invoke-TweakCmd {
        param([string]$TweakId,[string]$Action,[hashtable]$ApplyParams=@{},$RevertParams=$null,[switch]$NoRevert)
        if($NoRevert){throw 'LAB_CASE: non-reversible actions are excluded'}
        $script:LabNativeChecks.Add([pscustomobject]@{Action=$Action;Params=(ConvertTo-ParamTable $ApplyParams);Snapshot=$null})
        & $script:LabOriginalCommand @PSBoundParameters
    }
    try {$transaction=Invoke-TweakTransaction -TweakId $CaseId -Apply $tweak.Apply -ApplyArgs @($CaseId)}
    finally {Set-Item Function:Invoke-TweakCmd -Value $script:LabOriginalCommand}
    $entries=@(Get-Journal | Where-Object TweakId -eq $CaseId)
    $state.Before=Add-LabJournalTargets $state.Before $entries
    foreach($check in $script:LabNativeChecks){$entry=$entries | Where-Object {$_.Kind -eq 'cmd' -and $_.Action -eq $check.Action} | Select-Object -Last 1;if($entry.Before){$check.Snapshot=$entry.Before}}
    $state.NativeChecks=@($script:LabNativeChecks.ToArray());$state.EntryIds=@($entries | ForEach-Object Id)
    $state.Stage=if($transaction.Ok){'Applied'}else{'ApplyFailed'}
    $state.LastStatus=if(-not $transaction.Ok){'Failed'}elseif($transaction.Skipped){'NoOp'}else{'Passed'}
    if($transaction.Ok){
        $state.After=Get-LabSnapshot $contract $state.Before
        if(-not $transaction.Skipped -and -not (Test-LabAppliedState $state)){$state.LastStatus='Failed';$state.Stage='ApplyFailed'}
        elseif(Compare-LabState $state.Before $state.After){$state.LastStatus='NoOp'}
    }
    $state.Results+=,[pscustomobject]@{Phase='Apply';Status=$state.LastStatus;Error=$transaction.Error;RollbackFailed=$transaction.RollbackFailed;Boot=$platform.Boot}
    Write-LabJson $statePath $state
    return $state
}
if(-not (Test-Path -LiteralPath $statePath)){throw 'LAB_STATE: missing case state'}
$state=Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
if($state.UUID -ne $ExpectedUUID -or $state.RunId -ne $RunId -or $state.TweakId -ne $CaseId -or $state.PayloadHash -ne $marker.PayloadHash){throw 'LAB_STATE: foreign case state'}
Assert-LabTransition $Phase $state $platform.Boot
switch($Phase){
    'VerifyAppliedBoot' {
        $ok=Test-LabAppliedState $state
        $state.Stage=if($ok){'AppliedBootVerified'}else{'AppliedBootFailed'}
    }
    'Revert' {
        $remaining=@(Get-Journal | Where-Object TweakId -eq $CaseId)
        if($script:JournalIntegrityFailed){throw 'LAB_STATE: cannot revert a journal with failed integrity'}
        $reverted=if($remaining.Count){Restore-Tweak $CaseId}else{[pscustomobject]@{Ok=$true}}
        $current=Get-LabSnapshot $contract $state.Before
        $ok=$reverted.Ok -and (Compare-LabState $state.Before $current) -and @(Get-Journal).Count -eq 0
        $state.Stage='Reverted';$state.RevertBoot=$platform.Boot
    }
    'VerifyRevertedBoot' {
        $current=Get-LabSnapshot $contract $state.Before
        $ok=(Compare-LabState (ConvertTo-LabPersistentState $state.Before) (ConvertTo-LabPersistentState $current)) -and @(Get-Journal).Count -eq 0
        $state.Stage='Complete'
    }
}
$state.LastStatus=if($ok){'Passed'}else{'Failed'}
$state.Results+=,[pscustomobject]@{Phase=$Phase;Status=$state.LastStatus;Boot=$platform.Boot}
Write-LabJson $statePath $state
return $state
