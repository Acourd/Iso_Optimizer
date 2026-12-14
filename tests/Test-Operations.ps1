$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$PSScriptRoot\Test-Environment.ps1"
Initialize-TestEnvironment
. "$root\Engine\Core.ps1"
. "$root\Engine\Operations.ps1"
$script:pass=0;$script:fail=0
$realWorker=Get-EngineWorkerSource
$workerBody=Get-Content "$root\Engine\Worker.ps1" -Raw -Encoding UTF8
$fakePrelude=@'
param($Context,$Request,$State)
$ErrorActionPreference='Stop'
$State.BeginCount=0
$State.CapturedRoot=$Context.Root
function Get-Locale {param($Key) $Key}
function Add-HistoryEntry {param($Action,$Result,$Detail,$DurationMs)}
function Invoke-TweakTransaction {param($TweakId,$Apply,$ApplyArgs)
    $State.BeginCount++
    & $Apply | Out-Null
    [pscustomobject]@{Ok=$true;Skipped=$false;Error=''}
}
$script:Catalog=@(
    [pscustomobject]@{Id='A';Name='First';Informational=$false;Apply={Start-Sleep -Milliseconds 250}},
    [pscustomobject]@{Id='B';Name='Second';Informational=$false;Apply={Start-Sleep -Milliseconds 250}}
)
'@
$policyCode=Get-Content "$root\Engine\Planning.ps1" -Raw -Encoding UTF8
$paramLine='param($Context,$Request,$State)'
$fakePrelude=$paramLine+[Environment]::NewLine+$policyCode+[Environment]::NewLine+$fakePrelude.Substring($paramLine.Length)+[Environment]::NewLine+@'
function Get-CompatibilityContext {[pscustomobject]@{Build=22631;Power='AC';Hardware=[pscustomobject]@{Available=$true;IsLaptop=$false;HasNvidia=$true;HasAMDGpu=$true;IsAMD=$true;IsIntel=$true}}}
function Get-AcPowerState {'AC'}
function Get-JournalContracts {@{}}
function Get-Journal {@()}
'@
$fakeWorker=$fakePrelude+[Environment]::NewLine+$workerBody
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
function Wait-Operation {
    $timer=[Diagnostics.Stopwatch]::StartNew()
    while($script:EngineOperation -and -not $script:EngineOperation.Handle.IsCompleted){
        if($timer.Elapsed.TotalSeconds -gt 15){throw 'Operation test timed out'}
        Start-Sleep -Milliseconds 20
    }
    Receive-EngineOperation
}
function Test-Case($Name,[scriptblock]$Body){
    try {& $Body;$script:pass++;Write-Host "[OK] $Name"}
    catch {$script:fail++;Write-Host "[FAIL] $Name : $($_.Exception.Message)"}
    finally {
        if($script:EngineOperation){
            [void](Request-EngineCancellation)
            try {Wait-Operation | Out-Null}catch{}
        }
    }
}
try {
    Test-Case 'Real worker bootstraps and rejects unknown ids before mutation' {
        $state=Start-EngineOperation apply @{Ids=@('unknown-test-id')}
        $result=Wait-Operation
        Assert ($result.Error -match 'unknown-test-id' -and $result.OkCount -eq 0 -and -not $script:EngineOperation) 'Real worker failed to bootstrap or clean up'
    }
    Test-Case 'Execution returns immediately and refuses a concurrent operation' {
        function Get-EngineWorkerSource {$fakeWorker}
        $state=Start-EngineOperation apply @{Ids=@('A','B')}
        Assert (-not $script:EngineOperation.Handle.IsCompleted) 'Start blocked until completion'
        $rejected=$false;try {Start-EngineOperation apply @{Ids=@('A')} | Out-Null}catch{$rejected=$true}
        Assert $rejected 'Concurrent engine operation accepted'
        $result=Wait-Operation
        Assert ($result.OkCount -eq 2 -and $result.Completed -eq 2 -and $state.Events.Count -eq 2 -and -not $script:EngineOperation) 'Progress, result or disposal missing'
    }
    Test-Case 'Cancellation waits for current tweak and skips the next one' {
        function Get-EngineWorkerSource {$fakeWorker}
        $state=Start-EngineOperation apply @{Ids=@('A','B')}
        $timer=[Diagnostics.Stopwatch]::StartNew()
        while($state.BeginCount -ne 1){if($timer.Elapsed.TotalSeconds -gt 5){throw 'Worker did not start'};Start-Sleep -Milliseconds 5}
        Assert (Request-EngineCancellation) 'Cancel request rejected'
        $result=Wait-Operation
        Assert ($result.Cancelled -and $result.Completed -eq 1 -and $result.OkCount -eq 1 -and $state.BeginCount -eq 1 -and $result.SuccessIds[0] -eq 'A') 'Cancelled inside a step or ran another step'
    }
    Test-Case 'Whole selection is validated before any tweak starts' {
        function Get-EngineWorkerSource {$fakeWorker}
        $state=Start-EngineOperation apply @{Ids=@('A','unknown')}
        $result=Wait-Operation
        Assert ($result.Error -and $state.BeginCount -eq 0 -and $result.Completed -eq 0) 'Partial execution before validation'
    }
    Test-Case 'Bootstrap failure is surfaced and releases the runspace' {
        function Get-EngineWorkerSource { 'throw "Injected bootstrap failure"' }
        $state=Start-EngineOperation apply @{Ids=@('A')}
        $threw=$false;try {Wait-Operation | Out-Null}catch{$threw=$_.Exception.Message -match 'bootstrap failure'}
        Assert ($threw -and -not $script:EngineOperation) 'Bootstrap failure hidden or runspace leaked'
    }
    Test-Case 'Root paths are arguments and remain literal' {
        function Get-EngineWorkerSource {$fakeWorker}
        $previousRoot=$script:Root
        try {
            $script:Root=Join-Path $script:TestSandbox "a folder with 'quotes'"
            $state=Start-EngineOperation apply @{Ids=@('A')};$result=Wait-Operation
            Assert ($result.OkCount -eq 1 -and $state.CapturedRoot -ceq $script:Root) 'Root was interpolated as code'
        } finally {$script:Root=$previousRoot}
    }
    Test-Case 'Backup cancellation preserves the restore point and does not start export' {
        function Get-EngineWorkerSource {
            $prelude=$fakePrelude+[Environment]::NewLine+@'
function New-RestorePointSafe {param($Description) $State.CancelRequested=$true; return $true}
function Backup-RegistryHives {throw 'Export must not start after cancellation'}
'@
            return $prelude+[Environment]::NewLine+$workerBody
        }
        $state=Start-EngineOperation backup
        $result=Wait-Operation
        Assert ($result.Cancelled -and $result.Completed -eq 1 -and $result.Data.RestorePoint -and -not $result.Data.RegistryBackup -and -not $result.Error) 'Backup cancellation lost completed point or started export'
    }
    Test-Case 'Compatibility is enforced by worker before any mutation' {
        function Get-EngineWorkerSource {
            return $fakePrelude+[Environment]::NewLine+@'
function Get-CompatibilityContext {[pscustomobject]@{Build=10000;Power='AC';Hardware=[pscustomobject]@{Available=$true}}}
'@+[Environment]::NewLine+$workerBody
        }
        $state=Start-EngineOperation apply @{Ids=@('A','B')};$result=Wait-Operation
        Assert ($result.Error -match 'Compatibility' -and $state.BeginCount -eq 0) 'Unsupported Windows reached transaction'
    }
    Test-Case 'Battery transition is rechecked immediately before a power mutation' {
        function Get-EngineWorkerSource {
            return $fakePrelude+[Environment]::NewLine+@'
$script:Catalog=@([pscustomobject]@{Id='power-boost-aggressive';Name='Power';Hardware='All';Apply={}})
function Get-CompatibilityContext {[pscustomobject]@{Build=22631;Power='AC';Hardware=[pscustomobject]@{Available=$true;IsLaptop=$true}}}
function Get-AcPowerState {'Battery'}
'@+[Environment]::NewLine+$workerBody
        }
        $state=Start-EngineOperation apply @{Ids=@('power-boost-aggressive')};$result=Wait-Operation
        Assert ($result.Error -match 'POLICY_AC' -and $state.BeginCount -eq 0) 'Battery transition reached transaction'
    }
    Test-Case 'Real measurement worker imports bounded synthetic CSV without optimizations' {
        $file=Join-Path $script:TestSandbox 'measure.csv'
        [IO.File]::WriteAllLines($file,(@('Application,ProcessID,SwapChainAddress,MsBetweenPresents')+@(1..1200 | ForEach-Object {'game.exe,42,0x1,10'})))
        $state=Start-EngineOperation measure-import @{Files=@($file);Group='Baseline';Conditions=@{Game='Fixture';Scenario='Route';Settings='1080p';Machine='fixture'}}
        $result=Wait-Operation
        Assert (-not $result.Error -and $result.Data.Captures.Count -eq 1 -and $result.Data.Captures[0].Metrics.AverageFPS -eq 100) 'Measurement worker failed'
    }
    Test-Case 'Ambiguous CSV requests a stream choice and honors the exact selected stream' {
        $file=Join-Path $script:TestSandbox 'multi.csv'
        $lines=@('Application,ProcessID,SwapChainAddress,MsBetweenPresents')+@(1..1200 | ForEach-Object {'game.exe,42,0x1,10';'game.exe,43,0x2,20'})
        [IO.File]::WriteAllLines($file,$lines)
        $payload=@{Files=@($file);Group='Baseline';Conditions=@{Game='Fixture';Scenario='Route';Settings='1080p';Machine='fixture'}}
        $state=Start-EngineOperation measure-import $payload;$result=Wait-Operation
        Assert (-not $result.Error -and $result.Data.Choices.Count -eq 1 -and $result.Data.Captures.Count -eq 0) 'Ambiguous data was mixed or selected silently'
        $choice=$result.Data.Choices[0];$payload.StreamSelections=@{};$payload.StreamSelections[$choice.SourceHash]=$choice.Streams[0].Key
        $state=Start-EngineOperation measure-import $payload;$result=Wait-Operation
        Assert (-not $result.Error -and $result.Data.Captures.Count -eq 1 -and $result.Data.Captures[0].Metrics.AverageFPS -eq 100) 'Wrong frame stream imported'
    }
    Test-Case 'Embedded worker uses the exact source payload' {
        $script:EmbeddedWorkerSourceBase64=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($realWorker))
        try {Assert ((Get-EngineWorkerSource) -ceq $realWorker) 'Embedded source differs'}finally{$script:EmbeddedWorkerSourceBase64=$null}
    }
} finally {Remove-TestEnvironment}
Write-Host "Operations: $script:pass passed, $script:fail failed"
if($script:fail){exit 1}
