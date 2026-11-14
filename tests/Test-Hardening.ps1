$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. "$PSScriptRoot\Test-Environment.ps1"
Initialize-TestEnvironment
. "$root\Engine\Core.ps1"
. "$root\Engine\Catalog.ps1"
$script:Journal = Join-Path $script:TestSandbox 'Journal.json'
$script:LogFile = Join-Path $script:TestSandbox 'test.log'
$script:JournalValidationWarned = $true
$script:pass = 0; $script:fail = 0
$testKey = 'HKCU:\Control Panel\IsometryHardening_' + [guid]::NewGuid().ToString('N')
$script:ExtraTweakIds += @('V_HARD_A','V_HARD_B')
$script:TestContracts = @{}
foreach ($id in @('V_HARD_A','V_HARD_B')) {
    $script:TestContracts[$id] = [pscustomobject]@{
        Reg=@([pscustomobject]@{Path=$testKey;Name='Value';Type='String'})
        Service=@('SysMain'); Action=@('test.hard')
    }
}
function Assert($Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
function Test-Case([string]$Name, [scriptblock]$Body) {
    try { & $Body; $script:pass++; Write-Host "[OK] $Name" }
    catch { $script:fail++; Write-Host "[FAIL] $Name : $($_.Exception.Message)" }
}
function Reset-Hardening {
    foreach($file in @(Get-ChildItem -LiteralPath $script:TestSandbox -File | Where-Object Name -like 'Journal.json*')) { Remove-Item -LiteralPath $file.FullName -Force }
    $script:ConsumedIds=$null; $script:ConsumedIdsStamp=$null; $script:JournalIntegrityFailed=$false
    Remove-Item -LiteralPath $testKey -Recurse -Force -ErrorAction SilentlyContinue
}
try {
    Test-Case 'Exact comparison preserves array boundaries and string case' {
        Assert (-not (Test-ValueEqual @('a,b','c') @('a','b,c'))) 'Ambiguous array comparison'
        Assert (-not (Test-ValueEqual 'Enabled' 'enabled')) 'Case ignored'
        Assert (Test-ValueEqual ([byte[]]@(0,255)) @(0,255)) 'Binary round-trip'
    }
    Test-Case 'Provider-qualified and native registry paths normalize' {
        Assert ((ConvertTo-RegistryPath ('Microsoft.PowerShell.Core\Registry::HKEY_CURRENT_USER\Control Panel\X')) -eq 'HKCU:\Control Panel\X') 'Provider prefix'
        $rejected=$false; try { ConvertTo-RegistryPath 'HKLM:\SYSTEM\..\SOFTWARE' | Out-Null } catch { $rejected=$true }
        Assert $rejected 'Traversal accepted'
    }
    Test-Case 'ExpandString snapshots retain unexpanded original content and type' {
        Reset-Hardening
        New-Item -Path $testKey -Force | Out-Null
        New-ItemProperty -Path $testKey -Name Value -Value '%TEMP%\original' -PropertyType ExpandString | Out-Null
        Set-RegValue 'V_HARD_A' $testKey 'Value' 'replacement' String
        $result=Restore-Tweak 'V_HARD_A'
        $snapshot=Get-RegistrySnapshot $testKey Value
        Assert ($result.Ok -and $snapshot.Type -eq 'ExpandString' -and $snapshot.Value -ceq '%TEMP%\original') 'ExpandString was expanded or type changed'
    }
    Test-Case 'Non-terminating errors trigger rollback' {
        Reset-Hardening
        $result=Invoke-TweakTransaction 'V_HARD_A' {
            Set-RegValue 'V_HARD_A' $testKey Value 'new' String
            Write-Error 'Injected non-terminating failure'
        }
        Assert (-not $result.Ok -and $result.Compensated -and @(Get-Journal).Count -eq 0 -and -not (Test-Path $testKey)) 'Failed write was reported successful'
    }
    Test-Case 'Transaction results exclude incidental output and identify no-ops' {
        Reset-Hardening
        $result=@(Invoke-TweakTransaction 'V_HARD_A' { Write-Output 'noise' })
        Assert ($result.Count -eq 1 -and $result[0].Ok -and $result[0].Skipped) 'Output contaminated result'
    }
    Test-Case 'Selective revert blocks later overlapping tweaks; global revert restores originals' {
        Reset-Hardening
        Set-RegValue 'V_HARD_A' $testKey Value 'A' String
        Set-RegValue 'V_HARD_B' $testKey Value 'B' String
        $rejected=$false; try { Restore-Tweak 'V_HARD_A' | Out-Null } catch { $rejected=$true }
        Assert ($rejected -and (Get-RegValue $testKey Value) -ceq 'B') 'Older tweak overwrote later change'
        $result=Restore-AllTweaks
        Assert ($result.Ok -and $result.Reverted -eq 2 -and -not (Test-Path $testKey) -and @(Get-Journal).Count -eq 0) 'Global reverse order failed'
    }
    Test-Case 'Interleaved A-B-A history reverts in exact reverse order' {
        Reset-Hardening
        Set-RegValue 'V_HARD_A' $testKey Value 'A' String
        Set-RegValue 'V_HARD_B' $testKey Value 'B' String
        Set-RegValue 'V_HARD_A' $testKey Value 'C' String
        $result=Restore-AllTweaks
        Assert ($result.Ok -and $result.Reverted -eq 3 -and -not (Test-Path $testKey)) 'Interleaved entries lost'
    }
    Test-Case 'Selected interleaved tweaks revert together without dependency deadlock' {
        Reset-Hardening
        Set-RegValue 'V_HARD_A' $testKey Value 'A' String
        Set-RegValue 'V_HARD_B' $testKey Value 'B' String
        Set-RegValue 'V_HARD_A' $testKey Value 'C' String
        $result=Restore-SelectedTweaks @('V_HARD_A','V_HARD_B')
        Assert ($result.Ok -and $result.Reverted -eq 3 -and -not (Test-Path $testKey)) 'Selected interleaved history failed'
    }
    Test-Case 'Reapplying an identical registry value does not grow the journal' {
        Reset-Hardening
        Set-RegValue 'V_HARD_A' $testKey Value 'same' String
        $result=Invoke-TweakTransaction V_HARD_A { Set-RegValue 'V_HARD_A' $testKey Value 'same' String }
        Assert ($result.Ok -and $result.Skipped -and @(Get-Journal).Count -eq 1) 'Identical reapply added another snapshot'
    }
    Test-Case 'A failed newer revert retains dependent older entries' {
        Reset-Hardening
        Set-RegValue 'V_HARD_A' $testKey Value 'A' String
        Set-RegValue 'V_HARD_B' $testKey Value 'B' String
        function New-ItemProperty { throw 'Injected persistent restore failure' }
        $result=Restore-AllTweaks
        Assert ($result.Failed -eq 2 -and @(Get-Journal).Count -eq 2 -and (Get-RegValue $testKey Value) -ceq 'B') 'Older entry consumed despite dependency failure'
    }
    Test-Case 'Already-absent registry values revert idempotently' {
        Reset-Hardening
        Set-RegValue 'V_HARD_A' $testKey Value 'A' String
        Remove-ItemProperty -LiteralPath $testKey -Name Value
        $result=Restore-Tweak 'V_HARD_A'
        Assert ($result.Ok -and @(Get-Journal).Count -eq 0) 'Absent value retained forever'
    }
    Test-Case 'Drift uses the latest expectation for each resource' {
        Reset-Hardening
        Set-RegValue 'V_HARD_A' $testKey Value 'A' String
        Set-RegValue 'V_HARD_B' $testKey Value 'B' String
        Assert (@(Get-TweakDrift).Count -eq 0) 'Superseded expectation reported drift'
        Remove-ItemProperty -LiteralPath $testKey -Name Value
        Assert (@(Get-TweakDrift) -contains 'V_HARD_B') 'Missing latest value not detected'
    }
    Test-Case 'Automatic service startup maps to WMI Auto and restores stopped state' {
        Reset-Hardening
        $script:fakeMode='Manual'; $script:fakeRunning=$false
        function Get-Service { param($Name,$ErrorAction) [pscustomobject]@{Status=$(if($script:fakeRunning){'Running'}else{'Stopped'});StartType=$script:fakeMode} }
        function Get-CimInstance { param($ClassName,$Filter,$ErrorAction) [pscustomobject]@{StartMode=$script:fakeMode} }
        function Set-Service { param($Name,$StartupType,$ErrorAction) $script:fakeMode=if($StartupType -eq 'Automatic'){'Auto'}else{$StartupType} }
        function Start-Service { param($Name,$ErrorAction) $script:fakeRunning=$true }
        function Stop-Service { param($Name,[switch]$Force,$ErrorAction) $script:fakeRunning=$false }
        Set-ServiceStartup V_HARD_A SysMain Automatic
        Assert ($script:fakeMode -eq 'Auto') 'Automatic failed verification'
        $script:fakeRunning=$true
        $result=Restore-Tweak V_HARD_A
        Assert ($result.Ok -and $script:fakeMode -eq 'Manual' -and -not $script:fakeRunning) 'Stopped state not restored'
    }
    Test-Case 'Invalid final snapshots keep pending recovery entries' {
        Reset-Hardening
        $script:CmdActions['test.hard']=[pscustomobject]@{
            Build={param($p,$snap) 'cmd /c exit 0'}; BuildRevert={param($p) 'cmd /c exit 0'}
            Validate={param($p) $p.ContainsKey('Thumbs')}
            PreSnapshot={param($p) @{Before=@('before');Expected=@('expected')}}
            PostSnapshot={param($snap,$p) @{Invalid=$true}}; Recover={param($snap) @{Invalid=$true}}
        }
        $result=Invoke-TweakTransaction V_HARD_A { Invoke-TweakCmd V_HARD_A test.hard }
        $entries=@(Get-Journal)
        Assert (-not $result.Ok -and $result.RollbackFailed -eq 1 -and $entries.Count -eq 1 -and $entries[0].Pending) 'Recovery entry lost'
    }
    Test-Case 'Failed commands with invalid recovery do not discard pending entries' {
        Reset-Hardening
        $script:CmdActions['test.hard'].Build={param($p,$snap) 'cmd /c exit 3'}
        $threw=$false; try { Invoke-TweakCmd V_HARD_A test.hard } catch { $threw=$true }
        Assert ($threw -and @(Get-Journal).Count -eq 1) 'Invalid recovery treated as no changes'
    }
    Test-Case 'Power actions bind undo to captured scheme and own their duplicated plan' {
        $scheme='11111111-2222-3333-4444-555555555555'
        foreach($action in @('power.usb-suspend','power.boostmode')) {
            $def=$script:CmdActions[$action]; $p=@{Scheme=$scheme;Ac=1;Dc=2}
            Assert (& $def.Validate $p) 'Valid scheme rejected'
            $command=& $def.BuildRevert $p
            Assert ($command -match $scheme -and $command -notmatch 'SCHEME_CURRENT|/setactive') 'Undo uses currently active plan'
        }
        $cmd=& $script:CmdActions['power.ultimate'].Build @{Created=$scheme}
        Assert ($cmd -match ('/duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 ' + $scheme) -and $cmd -match ('/setactive ' + $scheme)) 'Wrong duplicated GUID activated'
    }
    Test-Case 'Core parking sets the actual plan index and preserves legacy recovery contracts' {
        $scheme='11111111-2222-3333-4444-555555555555'
        $def=$script:CmdActions['power.core-parking']
        $command=& $def.Build @{Scheme=$scheme}
        Assert ($command -match '/setacvalueindex' -and $command -match '0cc5b647-c1df-4637-891a-dec35c318583 100' -and $command -notmatch 'ValueMax|/setdcvalueindex') 'Core parking modifies metadata or battery policy'
        $contract=(Get-JournalContracts)['cpu-unpark']
        Assert (@($contract.Action) -contains 'power.core-parking' -and @($contract.Reg | Where-Object Name -eq 'ValueMax').Count -eq 1) 'Legacy signed journal cannot revert'
    }
    Test-Case 'NIC snapshot preserves individual supported settings without changing wake flags' {
        $def=$script:CmdActions['net.nic-powersave']; $p=@{Map=@{Ethernet=@{SelectiveSuspend='Enabled';DeviceSleepOnDisconnect='Disabled'}}}
        Assert (& $def.Validate $p) 'Valid NIC snapshot rejected'
        $apply=& $def.Build $p; $undo=& $def.BuildRevert $p
        Assert ($apply -match '-SelectiveSuspend Disabled' -and $apply -notmatch 'Disable-NetAdapterPowerManagement' -and $undo -match '-SelectiveSuspend Enabled' -and $undo -match '-DeviceSleepOnDisconnect Disabled' -and $undo -match '-NoRestart') 'NIC state flattened'
        Assert (-not (& $def.Validate @{Map=@{Ethernet=@{'Injected;command'='Enabled'}}})) 'Unapproved property allowed'
    }
    Test-Case 'Cleaner preserves recent files, links and literal bracket names outside deletion targets' {
        $cleanRoot=Join-Path $script:TestSandbox 'cache'; $outside=Join-Path $script:TestSandbox 'outside'
        New-Item -ItemType Directory -Path $cleanRoot,$outside | Out-Null
        $expired=Join-Path $cleanRoot 'old[1].tmp'; $recent=Join-Path $cleanRoot 'recent.tmp'; $sentinel=Join-Path $outside 'keep.tmp'
        foreach($file in @($expired,$recent,$sentinel)){ [IO.File]::WriteAllText($file,'1234') }
        foreach($file in @($expired,$sentinel)){ (Get-Item -LiteralPath $file).LastWriteTime=(Get-Date).AddDays(-2) }
        New-Item -ItemType Junction -Path (Join-Path $cleanRoot 'redirect') -Target $outside | Out-Null
        function Get-CleanerPaths { return @{'test-cache'=@($cleanRoot)} }
        Assert ((Get-CleanerAnalysis @('test-cache','test-cache')) -eq 4) 'Analysis followed link or double counted'
        $result=Invoke-Cleaner @('test-cache')
        Assert ($result.Ok -and $result.Deleted -eq 1 -and $result.Bytes -eq 4 -and -not (Test-Path -LiteralPath $expired) -and (Test-Path -LiteralPath $recent) -and (Test-Path -LiteralPath $sentinel)) 'Cleaner crossed link or deleted recent file'
    }
    Test-Case 'Cleaner rejects unknown categories' {
        $rejected=$false; try { Invoke-Cleaner @('unknown-category') | Out-Null } catch { $rejected=$true }
        Assert $rejected 'Unknown category silently accepted'
    }
    Test-Case 'Warning-only catalog entries remain informational in both languages' {
        foreach($language in @('ES','EN')){
            $script:Lang=$language
            $items=@(Get-Catalog | Where-Object Informational)
            Assert ($items.Count -eq 2) 'Informational metadata lost'
        }
    }
    Test-Case 'Locale keys match in English and Spanish' {
        $locales=Get-Content "$root\Engine\Locales.json" -Raw -Encoding UTF8 | ConvertFrom-Json
        Assert (@(Compare-Object @($locales.ES.PSObject.Properties.Name) @($locales.EN.PSObject.Properties.Name)).Count -eq 0) 'Locale key mismatch'
    }
} finally {
    Reset-Hardening
    Remove-TestEnvironment
}
Write-Host "Hardening: $script:pass passed, $script:fail failed"
if($script:fail -gt 0){ exit 1 }
