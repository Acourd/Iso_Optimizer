$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$PSScriptRoot\Test-Environment.ps1"
Initialize-TestEnvironment
. "$root\Engine\Core.ps1"
. "$root\Engine\Catalog.ps1"
. "$root\Engine\Planning.ps1"
. "$root\Engine\Measurements.ps1"
$script:pass=0;$script:fail=0
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
function Reject([scriptblock]$Body,[string]$Code){$blocked=$false;try{& $Body | Out-Null}catch{$blocked=($_.Exception.Message -match [regex]::Escape($Code))};Assert $blocked "Expected rejection: $Code"}
function Test-Case($Name,[scriptblock]$Body){try{& $Body;$script:pass++;Write-Host "[OK] $Name"}catch{$script:fail++;Write-Host "[FAIL] $Name : $($_.Exception.Message)"}}
function Test-Context {[pscustomobject]@{Build=22631;Power='AC';Hardware=[pscustomobject]@{Available=$true;CPU='Fixture';GPUs=@('Fixture GPU');RamGB=16;IsLaptop=$true;HasNvidia=$true;HasAMDGpu=$false;IsAMD=$true;IsIntel=$false}}}
function Tweak([string]$Id){$script:Catalog | Where-Object Id -eq $Id | Select-Object -First 1}
function Capture([string]$Hash,[double]$FPS=60,[double]$P99=20,[double]$Low=50){
    [pscustomobject]@{SourceHash=$Hash;Metric='MsBetweenPresents';Application='game.exe';Conditions=[pscustomobject]@{Game='Fixture';Scenario='Route';Settings='1080p';Machine='fixture'};Metrics=[pscustomobject]@{AverageFPS=$FPS;P99Ms=$P99;Low1FPS=$Low;Frames=1800;DurationSeconds=30}}
}
try{
    Test-Case 'Compatibility rejects unavailable detection and unsupported Windows' {
        $context=Test-Context;$context.Hardware.Available=$false
        Assert (-not (Get-TweakEligibility (Tweak 'game-mode-on') $context).Allowed) 'Unknown hardware accepted'
        $context.Hardware.Available=$true;$context.Build=18000
        Assert (-not (Get-TweakEligibility (Tweak 'game-mode-on') $context).Allowed) 'Unsupported Windows accepted'
    }
    Test-Case 'Aggressive laptop power options require known AC power' {
        foreach($power in @('Battery','Unknown')){foreach($id in @('power-highperf','power-plan-ultimate','power-boost-aggressive','cpu-unpark')){
            $context=Test-Context;$context.Power=$power
            Assert ((Get-TweakEligibility (Tweak $id) $context).Reasons -contains 'POLICY_AC') "Power guard missing: $id"
        }}
        Assert (Get-TweakEligibility (Tweak 'power-highperf') (Test-Context)).Allowed 'AC option incorrectly blocked'
    }
    Test-Case 'Hardware and Windows 11 eligibility enforced independently' {
        $context=Test-Context;$context.Hardware.HasNvidia=$false
        Assert ((Get-TweakEligibility (Tweak 'nv-hags') $context).Reasons -contains 'POLICY_HARDWARE') 'Wrong GPU accepted'
        $context.Build=19045
        Assert ((Get-TweakEligibility (Tweak 'sys-global-timer-res') $context).Reasons -contains 'POLICY_WIN11') 'Win11 option accepted on Win10'
    }
    Test-Case 'Plan rejects unknown and informational IDs without running an Apply' {
        Reject {New-OptimizationPlan -Ids @('unknown') -Context (Test-Context)} 'Unknown adjustment'
        $info=$script:Catalog | Where-Object Informational | Select-Object -First 1
        $plan=New-OptimizationPlan -Ids @($info.Id) -Context (Test-Context)
        Assert (-not $plan.CanApply -and $plan.Blocked -eq 1) 'Informational tweak accepted'
    }
    Test-Case 'Two active power plans conflict and duplicates normalize in catalog order' {
        $plan=New-OptimizationPlan -Ids @('power-plan-ultimate','power-highperf','power-highperf') -Context (Test-Context)
        Assert ($plan.Items.Count -eq 2 -and $plan.Items[0].Id -eq 'power-highperf' -and $plan.Conflicts -contains 'POLICY_POWER_CONFLICT' -and -not $plan.CanApply) 'Plan conflict/order missing'
    }
    Test-Case 'Preview reads exact literals including zero without executing Apply' {
        $t=[pscustomobject]@{Id='fixture';Apply={Set-RegValue -Path 'HKCU:\Fixture' -Name 'N' -Value 0 -Type DWord;throw 'Must not run'}}
        function Get-JournalContracts {@{fixture=@{Reg=@(@{Path='HKCU:\Fixture';Name='N';Type='DWord'});Service=@();Action=@()}}}
        function Get-RegistrySnapshot {param($Path,$Name) @{Existed=$true;Value=5}}
        $resource=@(Get-TweakPlannedResources $t -ReadCurrent)[0]
        Assert ($resource.Exact -and $resource.After -eq 0 -and $resource.Before -eq 5 -and $resource.Readable) 'Literal preview incorrect'
    }
    Test-Case 'Dynamic targets are explicit and never expanded during preview' {
        $t=[pscustomobject]@{Id='fixture';Apply={Set-RegValue -Path $dynamic -Name 'N' -Value 1 -Type DWord}}
        function Get-JournalContracts {@{fixture=@{Reg=@(@{Path='HKLM:\SYSTEM\*';Name='N';Type='DWord'});Service=@();Action=@()}}}
        function Get-RegistrySnapshot {throw 'Dynamic target read attempted'}
        $resource=@(Get-TweakPlannedResources $t -ReadCurrent)[0]
        Assert ($resource.Dynamic -and -not $resource.Exact -and -not $resource.Readable) 'Dynamic preview misrepresented'
    }
    Test-Case 'Conflicting exact writes are blocked before mutation' {
        $saved=$script:Catalog
        try{
            $script:Catalog=@([pscustomobject]@{Id='one';Hardware='All';Apply={Set-RegValue -Path 'HKCU:\Fixture' -Name 'N' -Value 1}},[pscustomobject]@{Id='two';Hardware='All';Apply={Set-RegValue -Path 'HKCU:\Fixture' -Name 'N' -Value 2}})
            function Get-JournalContracts {@{one=@{Reg=@(@{Path='HKCU:\Fixture';Name='N'})};two=@{Reg=@(@{Path='HKCU:\Fixture';Name='N'})}}}
            $plan=New-OptimizationPlan -Ids @('two','one') -Context (Test-Context)
            Assert (-not $plan.CanApply -and $plan.Conflicts -contains 'POLICY_RESOURCE_CONFLICT') 'Conflicting writes accepted'
        }finally{$script:Catalog=$saved}
    }
    Test-Case 'Diagnostic excludes journal content paths keys and unknown IDs' {
        $record=[pscustomobject]@{TweakId='game-mode-on';OldValue='PRIVATE_SECRET';Path='PRIVATE_PATH';Key='PRIVATE_KEY'}
        $json=New-SupportDiagnostic (Test-Context) @('game-mode-on','PRIVATE_ID') @($record) | ConvertTo-Json -Depth 7
        Assert ($json -notmatch 'PRIVATE_' -and $json -match 'RecordCount') 'Diagnostic leaked private fields'
    }
    Test-Case 'Per-game profiles round-trip IDs and reject executable paths and foreign IDs' {
        $file=Join-Path $script:TestSandbox 'games.json'
        Save-GameProfile $file 'game.exe' @('game-mode-on','game-mode-on')
        $profiles=@(Read-GameProfiles $file)
        Assert ($profiles.Count -eq 1 -and $profiles[0].Ids.Count -eq 1) 'Profile did not round-trip'
        Reject {Save-GameProfile $file '..\bad.exe' @('game-mode-on')} 'Invalid game'
        Reject {Save-GameProfile $file 'game.exe' @('unknown')} 'Invalid game'
    }
    Test-Case 'Frame metrics use reciprocal mean time and slowest one percent' {
        $metrics=Get-FrameMetrics @(10,10,20,40)
        Assert ($metrics.AverageFPS -eq 50 -and $metrics.Low1FPS -eq 25 -and $metrics.P99Ms -eq 40 -and $metrics.MedianMs -eq 15) 'Frame formulas incorrect'
        Reject {Get-FrameMetrics @(10,0)} 'MEASURE_BAD_VALUE'
        Reject {Get-FrameMetrics @(10,[double]::NaN)} 'MEASURE_BAD_VALUE'
    }
    Test-Case 'CSV importer retains stream identity and reports omitted boundary row' {
        $file=Join-Path $script:TestSandbox 'capture.csv'
        $lines=@('Application,ProcessID,SwapChainAddress,MsBetweenPresents','game.exe,42,0x1,0')+@(1..1200 | ForEach-Object {'game.exe,42,0x1,10'})
        [IO.File]::WriteAllLines($file,$lines)
        $parsed=Read-FrameCaptureFile $file
        $capture=New-FrameCapture $parsed $parsed.Streams[0].Key @{Game='Fixture';Scenario='Route';Settings='1080p';Machine='fixture'}
        Assert ($capture.Metrics.Frames -eq 1200 -and $capture.Metrics.DurationSeconds -eq 12 -and $capture.BoundaryRowsOmitted -eq 1) 'CSV boundary/metrics incorrect'
    }
    Test-Case 'PresentMon FrameTime schema is accepted without mixing metric types' {
        $file=Join-Path $script:TestSandbox 'v2.csv'
        [IO.File]::WriteAllLines($file,(@('Application,ProcessID,SwapChainAddress,FrameTime')+@(1..1200 | ForEach-Object {'game.exe,42,0x1,10'})))
        $parsed=Read-FrameCaptureFile $file
        $capture=New-FrameCapture $parsed $parsed.Streams[0].Key @{Game='Fixture';Scenario='Route';Settings='1080p';Machine='fixture'}
        Assert ($capture.Metric -eq 'FrameTime' -and $capture.Metrics.AverageFPS -eq 100) 'FrameTime schema not recognized'
    }
    Test-Case 'Invalid times after boundary fail instead of hiding stalls' {
        $file=Join-Path $script:TestSandbox 'bad.csv'
        [IO.File]::WriteAllLines($file,@('Application,ProcessID,SwapChainAddress,MsBetweenPresents','game.exe,42,0x1,10','game.exe,42,0x1,0'))
        $parsed=Read-FrameCaptureFile $file
        Reject {New-FrameCapture $parsed $parsed.Streams[0].Key @{Game='G';Scenario='S';Settings='C';Machine='M'}} 'MEASURE_BAD_VALUE'
    }
    Test-Case 'Different streams remain separate and unsupported schemas fail' {
        $file=Join-Path $script:TestSandbox 'streams.csv'
        [IO.File]::WriteAllLines($file,@('Application,ProcessID,SwapChainAddress,MsBetweenPresents','game.exe,42,0x1,10','game.exe,43,0x2,12'))
        $parsed=Read-FrameCaptureFile $file
        Assert ($parsed.Streams.Count -eq 2) 'Streams merged'
        Reject {New-FrameCapture $parsed 'not-a-stream' @{}} 'MEASURE_STREAM'
        [IO.File]::WriteAllLines($file,@('Application,Whatever','game.exe,3','game.exe,4'))
        Reject {Read-FrameCaptureFile $file} 'MEASURE_SCHEMA'
    }
    Test-Case 'Duplicate files and mismatched settings cannot produce improvement claims' {
        Reject {Compare-FrameCaptures @((Capture 'a')) @((Capture 'a'))} 'MEASURE_DUPLICATE'
        $after=Capture 'b';$after.Conditions.Settings='4K'
        Reject {Compare-FrameCaptures @((Capture 'a')) @($after)} 'MEASURE_MISMATCH'
        $after=Capture 'b';$after.Metric='CPUFrameTime'
        Reject {Compare-FrameCaptures @((Capture 'a')) @($after)} 'MEASURE_MISMATCH'
    }
    Test-Case 'Short or differently timed sessions are not comparable' {
        $after=Capture 'b';$after.Metrics.DurationSeconds=5
        Reject {Compare-FrameCaptures @((Capture 'a')) @($after)} 'MEASURE_TOO_SHORT'
        $after=Capture 'b';$after.Metrics.DurationSeconds=60
        Reject {Compare-FrameCaptures @((Capture 'a')) @($after)} 'MEASURE_DURATION'
    }
    Test-Case 'Single-run comparison is exploratory and never claims causality' {
        $report=Compare-FrameCaptures @((Capture 'a')) @((Capture 'b' 75 15 65))
        Assert ($report.Conclusion -eq 'MEASURE_EXPLORATORY' -and -not $report.CausalClaim) 'Single run treated as proof'
    }
    Test-Case 'Repeated consistent improvement and regression are distinguished' {
        $base=@((Capture 'a'),(Capture 'b'),(Capture 'c'))
        $better=@((Capture 'd' 75 15 65),(Capture 'e' 76 15 66),(Capture 'f' 74 15 65))
        $worse=@((Capture 'g' 45 30 35),(Capture 'h' 44 30 35),(Capture 'i' 46 30 35))
        Assert ((Compare-FrameCaptures $base $better).Conclusion -eq 'MEASURE_BETTER') 'Improvement not observed'
        Assert ((Compare-FrameCaptures $base $worse).Conclusion -eq 'MEASURE_WORSE') 'Regression hidden'
    }
    Test-Case 'Mixed metrics and overlapping run variation stay inconclusive' {
        $base=@((Capture 'a'),(Capture 'b'),(Capture 'c'))
        $mixed=@((Capture 'd' 75 30 40),(Capture 'e' 76 30 40),(Capture 'f' 74 30 40))
        Assert ((Compare-FrameCaptures $base $mixed).Conclusion -eq 'MEASURE_MIXED') 'Mixed result hidden'
        $varied=@((Capture 'd' 50 15 65),(Capture 'e' 80 15 65),(Capture 'f' 75 15 65))
        Assert ((Compare-FrameCaptures $base $varied).Conclusion -eq 'MEASURE_UNCLEAR') 'Overlapping variation declared a gain'
    }
}finally{Remove-TestEnvironment}
Write-Host "WORKFLOW: $script:pass passed; $script:fail failed"
if($script:fail){exit 1}
