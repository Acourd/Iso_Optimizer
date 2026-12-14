$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$PSScriptRoot\Test-Environment.ps1"
Initialize-TestEnvironment
. "$root\lab\Common.ps1"
. "$root\lab\Host.ps1"
. "$root\Engine\Core.ps1"
$script:pass=0;$script:fail=0
$uuid=[guid]::NewGuid().ToString();$runId=[guid]::NewGuid().ToString()
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
function Test-Case($Name,[scriptblock]$Body){try{& $Body;$script:pass++;Write-Host "[OK] $Name"}catch{$script:fail++;Write-Host "[FAIL] $Name : $($_.Exception.Message)"}}
function New-FixtureContext {
    @{RunId=[guid]::NewGuid().ToString();VMName='Fixture';UUID=$uuid;Checkpoint=$null;PayloadHash='fixture';Restored=$false;ResetCount=0;RebootCount=0;PhaseCalls=0;StageCalls=0;Boot=1;ApplyBoot=0;RevertBoot=0;FailVerify=$false;NoOp=$false;FailPreflight=$false;FailPrepare=$false;FailResetAt=0;EvidenceRoot=(Join-Path $script:TestSandbox ([guid]::NewGuid().ToString('N')));Credential='SECRET-DO-NOT-EXPORT';PendingEvidence='';EvidenceBeforeReset=$false}
}
function New-FixtureBackend {
    @{
        Mode='FixtureOnly-NoVM'
        Prepare={param($c) if($c.FailPrepare){throw 'Checkpoint creation failed'};$c.Checkpoint=[pscustomobject]@{Id=[guid]::NewGuid()}}
        Reset={param($c) $c.ResetCount++;if($c.FailResetAt -eq $c.ResetCount){throw 'Injected restore failure'};if($c.PendingEvidence){$c.EvidenceBeforeReset=Test-Path -LiteralPath (Join-Path $c.EvidenceRoot ('case-'+$c.PendingEvidence+'.json'))}}
        Stage={param($c) $c.StageCalls++}
        Reboot={param($c) $c.RebootCount++;$c.Boot++}
        Finalize={param($c) $c.Restored=[bool]$c.Checkpoint}
        Phase={param($c,$phase,$id)
            $c.PhaseCalls++
            if($phase -eq 'Preflight'){return [pscustomobject]@{Status=$(if($c.FailPreflight){'Failed'}else{'Passed'});Stage='Preflight'}}
            switch($phase){
                'Apply' {$c.ApplyBoot=$c.Boot;$status=if($c.NoOp){'NoOp'}else{'Passed'}}
                'VerifyAppliedBoot' {$status=if($c.FailVerify -or $c.Boot -eq $c.ApplyBoot){'Failed'}else{'Passed'}}
                'Revert' {$c.RevertBoot=$c.Boot;$status='Passed'}
                'VerifyRevertedBoot' {$status=if($c.Boot -eq $c.RevertBoot){'Failed'}else{'Passed'};$c.PendingEvidence=$id}
            }
            return [pscustomobject]@{LastStatus=$status;Stage=$phase;Boot=$c.Boot}
        }
    }
}
try {
    Test-Case 'Physical host is rejected even if its user is administrator' {
        function Get-LabPlatform {[pscustomobject]@{Manufacturer='ASUSTeK COMPUTER INC.';Model='Laptop';UUID=$uuid;Admin=$true}}
        $blocked=$false;try{Assert-LabGuest $uuid $runId | Out-Null}catch{$blocked=$_.Exception.Message -match 'LAB_HOST_GUARD'}
        Assert $blocked 'Physical host accepted'
    }
    Test-Case 'Guest guard validates UUID, run identity and administrator role' {
        function Get-LabPlatform {[pscustomobject]@{Manufacturer='Microsoft Corporation';Model='Virtual Machine';UUID=$uuid;Admin=$true}}
        Assert ((Assert-LabGuest $uuid $runId).UUID -eq $uuid) 'Valid guest rejected'
        foreach($bad in @([guid]::Empty.ToString(),'../bad-run')){$blocked=$false;try{Assert-LabGuest $uuid $bad | Out-Null}catch{$blocked=$true};Assert $blocked 'Bad run id accepted'}
        $blocked=$false;try{Assert-LabGuest ([guid]::NewGuid().ToString()) $runId | Out-Null}catch{$blocked=$true};Assert $blocked 'Wrong guest UUID accepted'
        function Get-LabPlatform {[pscustomobject]@{Manufacturer='Microsoft Corporation';Model='Virtual Machine';UUID=$uuid;Admin=$false}}
        $blocked=$false;try{Assert-LabGuest $uuid $runId | Out-Null}catch{$blocked=$true};Assert $blocked 'Unelevated guest accepted'
    }
    Test-Case 'Guest entry validates identity before loading the optimizer' {
        $text=Get-Content "$root\lab\Run-GuestCase.ps1" -Raw -Encoding UTF8
        Assert ($text.IndexOf('Assert-LabGuest') -lt $text.IndexOf('. "$productRoot\Engine\Core.ps1"')) 'Optimizer loaded before host guard'
    }
    Test-Case 'Clock adjustments cannot masquerade as a kernel boot event' {
        $script:fakeBoot=[datetime]'2026-10-27T10:00:00Z';$script:eventId=99
        function Get-CimInstance {param($ClassName,$ErrorAction)
            switch($ClassName){
                'Win32_ComputerSystem'{[pscustomobject]@{Manufacturer='Microsoft Corporation';Model='Virtual Machine'}}
                'Win32_ComputerSystemProduct'{[pscustomobject]@{UUID=$uuid}}
                'Win32_OperatingSystem'{[pscustomobject]@{LastBootUpTime=$script:fakeBoot;Caption='Fixture';BuildNumber='test'}}
            }
        }
        function Get-WinEvent {param($FilterHashtable,$MaxEvents,$ErrorAction) [pscustomobject]@{RecordId=$script:eventId;TimeCreated=[datetime]'2026-10-27T10:00:00Z'}}
        $first=Get-LabPlatform
        $script:fakeBoot=$script:fakeBoot.AddHours(1);$adjusted=Get-LabPlatform
        Assert ($first.Boot -eq $adjusted.Boot -and $first.BootUtc -ne $adjusted.BootUtc) 'Wall-clock adjustment looked like a reboot'
        $script:eventId=100;$rebooted=Get-LabPlatform
        Assert ($first.Boot -ne $rebooted.Boot) 'New kernel boot event was not recognized'
    }
    Test-Case 'Applied-state verification requires a changed boot identity' {
        $state=[pscustomobject]@{Stage='Applied';ApplyBoot='boot-a'}
        $blocked=$false;try{Assert-LabTransition VerifyAppliedBoot $state 'boot-a'}catch{$blocked=$true};Assert $blocked 'Same boot accepted'
        Assert-LabTransition VerifyAppliedBoot $state 'boot-b'
    }
    Test-Case 'Reverted-state verification also requires a second real reboot' {
        $state=[pscustomobject]@{Stage='Reverted';RevertBoot='boot-b'}
        $blocked=$false;try{Assert-LabTransition VerifyRevertedBoot $state 'boot-b'}catch{$blocked=$true};Assert $blocked 'Second reboot was not required'
        Assert-LabTransition VerifyRevertedBoot $state 'boot-c'
    }
    Test-Case 'Phase order rejects a revert from an unstarted case' {
        $blocked=$false;try{Assert-LabTransition Revert ([pscustomobject]@{Stage='BeforeApply'}) 'boot'}catch{$blocked=$true};Assert $blocked 'Invalid transition accepted'
    }
    Test-Case 'State comparisons ignore property order but preserve arrays and values' {
        Assert (Compare-LabState @{B=2;A=@('a','b')} @{A=@('a','b');B=2}) 'Property order created mismatch'
        Assert (-not (Compare-LabState @{A=@('a,b','c')} @{A=@('a','b,c')})) 'Array boundaries lost'
        Assert (-not (Compare-LabState @{A='on'} @{A='ON'})) 'Case-sensitive registry state ignored'
    }
    Test-Case 'Post-reboot persistence excludes transient service running state only' {
        $before=[pscustomobject]@{Registry=@();Services=@(@{Name='Svc';StartMode='Manual';Running=$true});Actions=@{}}
        $after=[pscustomobject]@{Registry=@();Services=@(@{Name='Svc';StartMode='Manual';Running=$false});Actions=@{}}
        Assert (-not (Compare-LabState $before $after)) 'Immediate runtime state not compared'
        Assert (Compare-LabState (ConvertTo-LabPersistentState $before) (ConvertTo-LabPersistentState $after)) 'Transient running state treated as persistent'
        $after.Services[0].StartMode='Disabled'
        Assert (-not (Compare-LabState (ConvertTo-LabPersistentState $before) (ConvertTo-LabPersistentState $after))) 'Startup change hidden'
    }
    Test-Case 'VM wildcard selectors are refused before resolving any machine' {
        $script:vmLookups=0;function Get-VM {param($Name,$ErrorAction) $script:vmLookups++}
        $blocked=$false;try{Resolve-LabVM '*' | Out-Null}catch{$blocked=$true};Assert ($blocked -and $script:vmLookups -eq 0) 'Wildcard reached VM provider'
    }
    Test-Case 'Checkpoint restoration requires exact ownership by VM and run' {
        $vm=[pscustomobject]@{Id=[guid]::NewGuid()};$checkpoint=[pscustomobject]@{VMId=[guid]::NewGuid();Id=[guid]::NewGuid();Name=('ISOMETRY-LAB-'+$runId)}
        $blocked=$false;try{Assert-LabCheckpoint $vm $checkpoint $runId}catch{$blocked=$true};Assert $blocked 'Foreign checkpoint accepted'
        $checkpoint.VMId=$vm.Id;Assert-LabCheckpoint $vm $checkpoint $runId
        $checkpoint.Name='Another-run';$blocked=$false;try{Assert-LabCheckpoint $vm $checkpoint $runId}catch{$blocked=$true};Assert $blocked 'Foreign run checkpoint accepted'
    }
    Test-Case 'Controller exercises all four phases and two guest reboots per case' {
        $c=New-FixtureContext;$report=Invoke-LabMatrix @('case-a','case-b') (New-FixtureBackend) $c $c.EvidenceRoot
        Assert ($report.Status -eq 'PassedWithCoverageLimits' -and $c.RebootCount -eq 4 -and $report.Cases.Count -eq 2 -and $report.VMRestored -and $report.Execution -eq 'FixtureOnly-NoVM') 'Incomplete lifecycle or simulation mislabeled'
        foreach($case in $report.Cases){Assert ($case.Phases.Count -eq 4 -and $case.Status -eq 'Passed') 'Phase omitted'}
    }
    Test-Case 'Case evidence is written before restoring away the guest state' {
        $c=New-FixtureContext;$report=Invoke-LabMatrix @('case-a') (New-FixtureBackend) $c $c.EvidenceRoot
        Assert $c.EvidenceBeforeReset 'Guest restored before evidence persisted'
        Assert (-not ((Get-Content (Join-Path $c.EvidenceRoot 'summary.json') -Raw) -match 'SECRET-DO-NOT-EXPORT|Credential')) 'Credentials leaked into evidence'
    }
    Test-Case 'Failed persistence cannot be hidden by a successful revert' {
        $c=New-FixtureContext;$c.FailVerify=$true;$report=Invoke-LabMatrix @('case-a') (New-FixtureBackend) $c $c.EvidenceRoot
        Assert ($report.Status -eq 'Failed' -and $report.Cases[0].Status -eq 'Failed' -and $c.RebootCount -eq 2 -and $report.VMRestored) 'Revert hid apply persistence failure'
    }
    Test-Case 'No-op cases are not claimed as real application passes' {
        $c=New-FixtureContext;$c.NoOp=$true;$report=Invoke-LabMatrix @('case-a') (New-FixtureBackend) $c $c.EvidenceRoot
        Assert ($report.Status -eq 'NoCasesValidated' -and $report.Cases[0].Status -eq 'NoOp' -and $c.RebootCount -eq 0) 'No-op counted as tested pass'
    }
    Test-Case 'Missing checkpoint stops all guest execution' {
        $c=New-FixtureContext;$c.FailPrepare=$true;$report=Invoke-LabMatrix @('case-a','case-b') (New-FixtureBackend) $c $c.EvidenceRoot
        Assert ($report.Status -eq 'Blocked' -and $c.PhaseCalls -eq 0 -and $c.StageCalls -eq 0 -and @($report.Cases | Where-Object Status -eq 'NotRun').Count -eq 2) 'Cases ran without checkpoint'
    }
    Test-Case 'A baseline restore failure blocks later cases' {
        $c=New-FixtureContext;$c.FailResetAt=2;$report=Invoke-LabMatrix @('case-a','case-b') (New-FixtureBackend) $c $c.EvidenceRoot
        Assert ($report.Status -eq 'Blocked' -and $report.Cases[1].Status -eq 'NotRun' -and $c.StageCalls -eq 1 -and $report.VMRestored) 'Continued after restore failure'
    }
    Test-Case 'Failed guest source/EXE preflight blocks the rest of the batch' {
        $c=New-FixtureContext;$c.FailPreflight=$true;$report=Invoke-LabMatrix @('case-a','case-b') (New-FixtureBackend) $c $c.EvidenceRoot
        Assert ($report.Status -eq 'Blocked' -and $c.PhaseCalls -eq 1 -and $report.Cases[1].Status -eq 'NotRun' -and $report.VMRestored) 'Ran changes after failed executable preflight'
    }
    Test-Case 'Changed registry values after reboot fail applied-state checks' {
        function Get-Journal {@([pscustomobject]@{Id='entry';TweakId='case-a';Kind='reg';Path='HKCU:\Control Panel\Test';Name='Value';NewValue=1})}
        function Get-RegistrySnapshot {param($Path,$Name) @{Existed=$true;Value=2}}
        $script:JournalIntegrityFailed=$false
        $state=[pscustomobject]@{TweakId='case-a';EntryIds=@('entry');NativeChecks=@()}
        Assert (-not (Test-LabAppliedState $state)) 'Changed value passed'
    }
    Test-Case 'Missing journal entries cannot silently pass persistence' {
        function Get-Journal {@()}
        $script:JournalIntegrityFailed=$false;$blocked=$false
        try{Test-LabAppliedState ([pscustomobject]@{TweakId='case-a';EntryIds=@('entry');NativeChecks=@()})|Out-Null}catch{$blocked=$true}
        Assert $blocked 'Missing journal accepted'
    }
    Test-Case 'Dynamic targets absent before apply are reconstructed from signed original journal state' {
        $snapshot=[pscustomobject]@{Registry=@();Services=@();Actions=@{}}
        $entry=[pscustomobject]@{Kind='reg';Path='HKCU:\Control Panel\Lab\Dynamic';Name='Value';KeyExisted=$false;Existed=$false;OldValue=$null;OldType='DWord'}
        $snapshot=Add-LabJournalTargets $snapshot @($entry)
        Assert ($snapshot.Registry.Count -eq 1 -and -not $snapshot.Registry[0].State.KeyExisted -and -not $snapshot.Registry[0].State.Existed) 'Missing dynamic baseline was fabricated as existing'
    }
    Test-Case 'Native journal entries require matching recorded verification checks' {
        function Get-Journal {@([pscustomobject]@{Id='entry';TweakId='case-a';Kind='cmd';Action='power.setactive'})}
        function Get-JournalContracts {@{'case-a'=[pscustomobject]@{Reg=@();Service=@();Action=@('power.setactive')}}}
        $script:JournalIntegrityFailed=$false
        Assert (-not (Test-LabAppliedState ([pscustomobject]@{TweakId='case-a';EntryIds=@('entry');NativeChecks=@()}))) 'Native verification could be omitted'
    }
    Test-Case 'Foreign native actions and unvalidated native parameters are rejected' {
        function Get-Journal {@([pscustomobject]@{Id='entry';TweakId='case-a';Kind='cmd';Action='power.setactive'})}
        function Get-JournalContracts {@{'case-a'=[pscustomobject]@{Reg=@();Service=@();Action=@('power.setactive')}}}
        $script:JournalIntegrityFailed=$false
        $state=[pscustomobject]@{TweakId='case-a';EntryIds=@('entry');NativeChecks=@(@{Action='power.ultimate';Params=@{Created='bad'};Snapshot=$null})}
        Assert (-not (Test-LabAppliedState $state)) 'Foreign action accepted'
        Assert (-not (Test-LabNativeParameters 'power.setactive' @{Scheme='/delete'})) 'Option injection accepted'
    }
    Test-Case 'Registry persistence checks also enforce the declared value type' {
        function Get-Journal {@([pscustomobject]@{Id='entry';TweakId='case-a';Kind='reg';Path='HKCU:\Control Panel\Test';Name='Value';NewValue=1})}
        function Get-JournalContracts {@{'case-a'=[pscustomobject]@{Reg=@(@{Path='HKCU:\Control Panel\Test';Name='Value';Type='DWord'});Service=@();Action=@()}}}
        function Get-RegistrySnapshot {param($Path,$Name) @{Existed=$true;Value=1;Type='String'}}
        $script:JournalIntegrityFailed=$false
        Assert (-not (Test-LabAppliedState ([pscustomobject]@{TweakId='case-a';EntryIds=@('entry');NativeChecks=@()}))) 'Wrong registry type passed'
    }
    Test-Case 'Payload staging excludes personal journals and signing keys' {
        $payload=Join-Path $script:TestSandbox 'payload';$hash=New-LabPayload $root $payload
        Assert ($hash -and (Test-Path (Join-Path $payload 'ISOMETRY_v5_AETHER.exe'))) 'Payload incomplete'
        Assert (@(Get-ChildItem -LiteralPath $payload -File -Recurse | Where-Object {$_.Name -like 'Journal.json*' -or $_.Name -eq 'journal.key'}).Count -eq 0) 'Personal recovery data included'
    }
} finally {Remove-TestEnvironment}
Write-Host "Lab harness: $script:pass passed, $script:fail failed; real VM cases executed: 0"
if($script:fail){exit 1}
