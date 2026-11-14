$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$PSScriptRoot\Test-Environment.ps1"
Initialize-TestEnvironment
. "$root\Engine\Core.ps1"
. "$root\Engine\Catalog.ps1"
$script:Journal=Join-Path $script:TestSandbox 'Journal.json'
$script:LogFile=Join-Path $script:TestSandbox 'test.log'
$script:JournalValidationWarned=$true
$script:ExtraTweakIds+=@('V_VERIFY')
$script:TestContracts=@{'V_VERIFY'=[pscustomobject]@{Reg=@();Service=@();Action=@('test.verify')}}
$script:pass=0;$script:fail=0
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
function Test-Case($Name,[scriptblock]$Body){try{& $Body;$script:pass++;Write-Host "[OK] $Name"}catch{$script:fail++;Write-Host "[FAIL] $Name : $($_.Exception.Message)"}}
function Reset-Verification {
    foreach($file in @(Get-ChildItem -LiteralPath $script:TestSandbox -File | Where-Object Name -like 'Journal.json*')){Remove-Item -LiteralPath $file.FullName -Force}
    $script:ConsumedIds=$null;$script:ConsumedIdsStamp=$null;$script:JournalIntegrityFailed=$false
    $script:actual=0;$script:mode='ok';$script:cancelState=$null
    Register-CmdAction -Key 'test.verify' -Build {'apply'} -BuildRevert {'undo'} -Validate {param($p) $p.ContainsKey('Expected')} -VerifyApply {param($p) return ($script:actual -eq 1)} -VerifyRevert {param($p) return ($script:actual -eq [int]$p.Expected)}
}
# Synthetic commands never touch the machine.
function Invoke-TweakCommand {param($Command)
    if($Command -eq 'apply' -and $script:mode -ne 'ignore-apply'){$script:actual=1}
    if($Command -eq 'undo' -and $script:mode -ne 'ignore-undo'){$script:actual=0}
    if($Command -eq 'undo' -and $script:cancelState){$script:cancelState.CancelRequested=$true}
    return @{Ok=$true;Message=''}
}
try {
    Test-Case 'Every reversible built-in command has apply and undo read-back checks' {
        $reversible=@($script:CmdActions.Keys | Where-Object {$_ -ne 'net.winsock-reset'})
        Assert ($reversible.Count -eq 18) 'Unexpected built-in action count'
        foreach($key in $reversible){Assert ($script:CmdActions[$key].VerifyApply -and $script:CmdActions[$key].VerifyRevert) "Missing check: $key"}
    }
    Test-Case 'Zero exit code with ignored change is failure and verified compensation cleans journal' {
        Reset-Verification;$script:mode='ignore-apply'
        $tx=Invoke-TweakTransaction V_VERIFY {Invoke-TweakCmd V_VERIFY test.verify -RevertParams @{Expected=0}}
        Assert (-not $tx.Ok -and $tx.Compensated -and @(Get-Journal).Count -eq 0) 'Ignored apply reported as success'
    }
    Test-Case 'A successful apply is journaled until undo also verifies' {
        Reset-Verification
        $tx=Invoke-TweakTransaction V_VERIFY {Invoke-TweakCmd V_VERIFY test.verify -RevertParams @{Expected=0}}
        Assert ($tx.Ok -and @(Get-Journal).Count -eq 1) 'Successful apply lost journal'
        $script:mode='ignore-undo';$reverted=Restore-Tweak V_VERIFY
        Assert (-not $reverted.Ok -and $reverted.Failed -eq 1 -and @(Get-Journal).Count -eq 1) 'Unverified undo consumed journal'
        $script:mode='ok';$reverted=Restore-Tweak V_VERIFY
        Assert ($reverted.Ok -and @(Get-Journal).Count -eq 0) 'Retry did not finish verified undo'
    }
    Test-Case 'Failed apply verification plus ignored undo retains recovery for retry' {
        Reset-Verification;$script:mode='ignore-undo'
        $script:CmdActions['test.verify'].VerifyApply={param($p) return $false}
        $tx=Invoke-TweakTransaction V_VERIFY {Invoke-TweakCmd V_VERIFY test.verify -RevertParams @{Expected=0}}
        Assert (-not $tx.Ok -and $tx.RollbackFailed -eq 1 -and @(Get-Journal).Count -eq 1 -and $script:actual -eq 1) 'Failed compensation lost journal'
    }
    Test-Case 'Native command failures cannot be masked by a successful read-back' {
        function Invoke-TweakCommand {param($Command) @{Ok=$false;Message='Injected native failure'}}
        $def=[pscustomobject]@{VerifyApply={$true};VerifyRevert={$true}}
        $r=Invoke-ActionCommand $def apply @{}
        Assert (-not $r.Ok -and $r.Message -eq 'Injected native failure') 'Native error was hidden'
    }
    Test-Case 'Verification exceptions are failures with useful diagnostics' {
        $def=[pscustomobject]@{VerifyApply={throw 'Injected read failure'};VerifyRevert=$null}
        $r=Invoke-ActionCommand $def apply @{}
        Assert (-not $r.Ok -and $r.Message -match 'Injected read failure') 'Read error hidden'
    }
    Test-Case 'Verification requires one boolean, not truthy incidental output' {
        $def=[pscustomobject]@{VerifyApply={'noise';$true};VerifyRevert=$null}
        Assert (-not (Invoke-ActionCommand $def apply @{}).Ok) 'Incidental output accepted as true'
    }
    Test-Case 'Reversion cancellation retains every unapplied entry' {
        Reset-Verification
        Add-JournalEntry @{TweakId='V_VERIFY';Kind='cmd';Action='test.verify';Params=@{Expected=0};Reversible=$true} | Out-Null
        $r=Restore-AllTweaks -CancellationState @{CancelRequested=$true}
        Assert ($r.Cancelled -and $r.Reverted -eq 0 -and @(Get-Journal).Count -eq 1) 'Cancellation consumed an untouched entry'
    }
    Test-Case 'Reversion cancels only after verified entry completes' {
        Reset-Verification
        foreach($i in 1..2){Add-JournalEntry @{TweakId='V_VERIFY';Kind='cmd';Action='test.verify';Params=@{Expected=0};Reversible=$true} | Out-Null}
        $script:cancelState=@{CancelRequested=$false}
        $r=Restore-AllTweaks -CancellationState $script:cancelState
        Assert ($r.Cancelled -and $r.Reverted -eq 1 -and $r.Pending -eq 1 -and @(Get-Journal).Count -eq 1) 'Cancellation interrupted or lost an entry'
    }
    Test-Case 'Power read-back uses captured scheme and detects wrong indexes' {
        $script:indexes=@{Ac=2;Dc=1};$script:queriedScheme=$null
        function Get-PowerSettingIndex {param($SubGroup,$Setting,$Scheme) $script:queriedScheme=$Scheme;$script:indexes}
        $p=@{Scheme='11111111-2222-3333-4444-555555555555';Ac=1;Dc=1}
        Assert (& $script:CmdActions['power.boostmode'].VerifyApply $p) 'Correct boost not verified'
        Assert ($script:queriedScheme -eq $p.Scheme) 'Read active scheme instead of captured scheme'
        Assert (-not (& $script:CmdActions['power.boostmode'].VerifyRevert $p)) 'Wrong original AC passed'
    }
    Test-Case 'DNS read-back detects server order and preserves static originals' {
        $script:servers=@('1.1.1.1','8.8.8.8')
        function Get-DnsClientServerAddress {param($InterfaceAlias,$AddressFamily,$ErrorAction) [pscustomobject]@{ServerAddresses=$script:servers}}
        Assert (Test-DnsServerState Ethernet @('1.1.1.1','8.8.8.8')) 'Correct DNS failed'
        Assert (-not (Test-DnsServerState Ethernet @('8.8.8.8','1.1.1.1'))) 'Wrong order passed'
        Assert (Test-DnsRestoreState @{Ethernet=@{Mode='static';Servers=$script:servers}}) 'Static DNS undo failed'
    }
    Test-Case 'NIC read-back checks each captured setting' {
        function Get-NetAdapterPowerManagement {param($Name,$ErrorAction) [pscustomobject]@{SelectiveSuspend='Disabled';DeviceSleepOnDisconnect='Enabled'}}
        $map=@{Ethernet=@{SelectiveSuspend='Disabled';DeviceSleepOnDisconnect='Enabled'}}
        Assert (Test-NicPowerState $map $true) 'Exact NIC undo failed'
        Assert (-not (Test-NicPowerState $map $false)) 'Partially applied NIC accepted'
    }
    Test-Case 'MTU and RSS checks reject a driver that ignores requested values' {
        function Get-NetIPInterface {param($InterfaceAlias,$AddressFamily,$ErrorAction) [pscustomobject]@{NlMtu=1500}}
        function Get-NetAdapterRss {param($Name,$ErrorAction) [pscustomobject]@{Profile='Closest'}}
        Assert (-not (& $script:CmdActions['net.mtu'].VerifyApply @{Map=@{Ethernet=1500}})) 'Ignored MTU accepted'
        Assert (& $script:CmdActions['net.mtu'].VerifyRevert @{Map=@{Ethernet=1500}}) 'Restored MTU failed'
        Assert (-not (& $script:CmdActions['net.rss'].VerifyApply @{Map=@{Ethernet='Closest'}})) 'Ignored RSS accepted'
    }
    Test-Case 'Scheduled task read-back rejects an unknown or unchanged state' {
        $script:taskState='Unknown';function Get-ScheduledTaskState {param($Path) $script:taskState}
        Assert (-not (Test-ScheduledTaskStates @(@{Path='test';Enable=$false}))) 'Unknown task accepted'
        $script:taskState='Ready';Assert (-not (Test-ScheduledTaskStates @(@{Path='test';Enable=$false}))) 'Unchanged task accepted'
        $script:taskState='Disabled';Assert (Test-ScheduledTaskStates @(@{Path='test';Enable=$false})) 'Disabled task rejected'
    }
    Test-Case 'BCD and memory compression checks compare actual state' {
        function Get-BcdValue {param($Name) 'yes'}
        function Get-MMAgent {param($ErrorAction) [pscustomobject]@{MemoryCompression=$true}}
        Assert (Test-BcdState @{Name='disabledynamictick';Value='true'}) 'BCD bool alias failed'
        Assert (-not (Test-BcdState @{Name='disabledynamictick';Value='no'})) 'Wrong BCD state accepted'
        Assert (-not (& $script:CmdActions['mmagent.memcompression'].VerifyApply @{})) 'Ignored compression setting accepted'
    }
    Test-Case 'Cancelled cleaner leaves old files intact' {
        $cache=Join-Path $script:TestSandbox 'cache';New-Item -ItemType Directory -Path $cache | Out-Null
        $file=Join-Path $cache 'old.tmp';[IO.File]::WriteAllText($file,'keep');(Get-Item $file).LastWriteTime=(Get-Date).AddDays(-2)
        function Get-CleanerPaths {@{cache=@($cache)}}
        $r=Invoke-Cleaner -Items @('cache') -CancellationState @{CancelRequested=$true}
        Assert ($r.Cancelled -and $r.Deleted -eq 0 -and (Test-Path -LiteralPath $file)) 'Cancelled cleanup deleted a file'
    }
    Test-Case 'NTFS reads and restores the actual fsutil index without fabricating legacy state' {
        function Get-FsutilLastAccessIndex { 2 }
        $def=$script:CmdActions['fsutil.lastaccess']
        Assert (-not (& $def.VerifyApply @{})) 'Unchanged NTFS setting passed'
        Assert (& $def.VerifyRevert @{Value=2;HadValue=$true;Captured=$true}) 'Original system-managed state not recognized'
        $legacy=& $def.BuildRevert @{Value=0;HadValue=$false}
        Assert ($legacy -match '^throw' -and $legacy -notmatch 'Remove-ItemProperty') 'Unknown legacy original state fabricated'
    }
    Test-Case 'Maintenance preserves history, latest backup and redirected backup targets' {
        $previousRoot=$script:Root;$previousLogs=$script:LogDir;$previousBackups=$script:BackupDir;$previousLog=$script:LogFile
        try {
            $script:Root=Join-Path $script:TestSandbox 'maintenance'
            $script:LogDir=Join-Path $script:Root 'Logs';$script:BackupDir=Join-Path $script:Root 'Backups';$script:LogFile=Join-Path $script:LogDir 'session_active.log'
            New-Item -ItemType Directory -Path $script:LogDir,$script:BackupDir | Out-Null
            $history=Join-Path $script:LogDir 'history.jsonl';$oldLog=Join-Path $script:LogDir 'session_old[1].log'
            foreach($file in @($history,$oldLog)){[IO.File]::WriteAllText($file,'test');(Get-Item -LiteralPath $file).LastWriteTime=(Get-Date).AddDays(-90)}
            $old=Join-Path $script:BackupDir 'reg_20200101_000000';$latest=Join-Path $script:BackupDir 'reg_20210101_000000';$outside=Join-Path $script:TestSandbox 'outside-maint'
            New-Item -ItemType Directory -Path $old,$latest,$outside | Out-Null
            foreach($dir in @($old,$latest,$outside)){$file=Join-Path $dir 'state.reg';[IO.File]::WriteAllText($file,'state');(Get-Item -LiteralPath $file).LastWriteTime=(Get-Date).AddDays(-90)}
            (Get-Item -LiteralPath $old).LastWriteTime=(Get-Date).AddDays(-80);(Get-Item -LiteralPath $latest).LastWriteTime=(Get-Date).AddDays(-60)
            New-Item -ItemType Junction -Path (Join-Path $script:BackupDir 'reg_20220101_000000') -Target $outside | Out-Null
            $r=Invoke-AppMaintenance
            Assert ($r.Failed -eq 0 -and $r.Items -eq 2 -and -not (Test-Path -LiteralPath $oldLog) -and -not (Test-Path -LiteralPath $old) -and (Test-Path -LiteralPath $history) -and (Test-Path -LiteralPath (Join-Path $latest 'state.reg')) -and (Test-Path -LiteralPath (Join-Path $outside 'state.reg'))) 'Maintenance deleted history, newest backup, or junction target'
        } finally {$script:Root=$previousRoot;$script:LogDir=$previousLogs;$script:BackupDir=$previousBackups;$script:LogFile=$previousLog}
    }
    Test-Case 'Maintenance counts only confirmed removals when a file is locked' {
        $previousLogs=$script:LogDir;$previousBackups=$script:BackupDir;$previousLog=$script:LogFile
        try {
            $folder=Join-Path $script:TestSandbox 'locked-maint';New-Item -ItemType Directory -Path $folder | Out-Null
            $script:LogDir=$folder;$script:BackupDir=Join-Path $folder 'Backups';New-Item -ItemType Directory -Path $script:BackupDir | Out-Null
            $script:LogFile=Join-Path $folder 'session_active.log';$file=Join-Path $folder 'session_locked.log';[IO.File]::WriteAllText($file,'locked');(Get-Item $file).LastWriteTime=(Get-Date).AddDays(-90)
            $held=[IO.File]::Open($file,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
            $r=Invoke-AppMaintenance
            Assert ($r.Items -eq 0 -and $r.Bytes -eq 0 -and $r.Failed -eq 1 -and (Test-Path $file)) 'Locked file reported as removed'
        } finally {if($held){$held.Dispose()};$script:LogDir=$previousLogs;$script:BackupDir=$previousBackups;$script:LogFile=$previousLog}
    }
    Test-Case 'Maintenance cancellation preserves pending files' {
        $previousLogs=$script:LogDir;$previousBackups=$script:BackupDir;$previousLog=$script:LogFile
        try {
            $folder=Join-Path $script:TestSandbox 'cancel-maint';New-Item -ItemType Directory -Path $folder | Out-Null
            $script:LogDir=$folder;$script:BackupDir=Join-Path $folder 'Backups';New-Item -ItemType Directory -Path $script:BackupDir | Out-Null
            $script:LogFile=Join-Path $folder 'session_active.log';$file=Join-Path $folder 'session_pending.log';[IO.File]::WriteAllText($file,'keep');(Get-Item $file).LastWriteTime=(Get-Date).AddDays(-90)
            $r=Invoke-AppMaintenance -CancellationState @{CancelRequested=$true}
            Assert ($r.Cancelled -and $r.Items -eq 0 -and (Test-Path $file)) 'Cancelled maintenance deleted pending file'
        } finally {$script:LogDir=$previousLogs;$script:BackupDir=$previousBackups;$script:LogFile=$previousLog}
    }
    Test-Case 'DNS apply cannot target an adapter missing from its snapshot' {
        Reset-Verification
        $rejected=$false
        try {Invoke-TweakCmd util-dns-benchmark dns.set-servers -ApplyParams @{Servers=@('1.1.1.1');Adapters=@('Foreign')} -RevertParams @{Map=@{Ethernet=@{Mode='dhcp';Servers=@()}}}} catch {$rejected=$_.Exception.Message -match 'snapshot'}
        Assert ($rejected -and @(Get-Journal).Count -eq 0) 'Uncaptured adapter could be changed'
    }
} finally {Remove-TestEnvironment}
Write-Host "Verification: $script:pass passed, $script:fail failed"
if($script:fail){exit 1}
