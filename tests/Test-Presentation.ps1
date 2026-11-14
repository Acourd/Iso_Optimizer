$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$PSScriptRoot\Test-Environment.ps1"
Initialize-TestEnvironment
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
. "$root\Engine\Presentation.ps1"
. "$root\Engine\Core.ps1"
$script:pass=0;$script:fail=0
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
function Test-Case($Name,[scriptblock]$Body){try{& $Body;$script:pass++;Write-Host "[OK] $Name"}catch{$script:fail++;Write-Host "[FAIL] $Name : $($_.Exception.Message)"}}
try{
    Test-Case 'Brush reuse is case-insensitive and immutable' {
        $a=Get-UiBrush '#abcdef';$b=Get-UiBrush '#ABCDEF'
        Assert ([object]::ReferenceEquals($a,$b) -and $a.IsFrozen) 'Brush was allocated again or remains mutable'
        $clone=$a.Clone();$clone.Color=[Windows.Media.Colors]::Red
        Assert ($a.Color -ne $clone.Color -and -not $clone.IsFrozen) 'Animation clone modified shared brush'
    }
    Test-Case 'Record index groups overlapping tweaks in journal order' {
        $entries=@([pscustomobject]@{Id='a';TweakId='one'},[pscustomobject]@{Id='b';TweakId='two'},[pscustomobject]@{Id='c';TweakId='one'})
        $index=New-UiRecordIndex $entries
        Assert ($index.Count -eq 3 -and $index.TweakCount -eq 2) 'Incorrect record totals'
        Assert (($index.ByTweak.one.Id -join ',') -eq 'a,c' -and $index.ById.b.TweakId -eq 'two') 'Order or lookup changed'
        Assert ((New-UiRecordIndex @()).TweakCount -eq 0) 'Empty journal index failed'
    }
    Test-Case 'Last activity skips malformed records and handles empty history' {
        $entries=@([pscustomobject]@{Action='apply';Timestamp='2026-10-28T10:25:00';Result='OK'},[pscustomobject]@{Action='bad';Timestamp='invalid'},[pscustomobject]@{Timestamp='2026-10-28T11:00:00'})
        Assert ((Get-UiLastActivity $entries).Action -eq 'apply') 'Malformed row hid last valid action'
        Assert ($null -eq (Get-UiLastActivity @())) 'Empty history not handled'
    }
    Test-Case 'Responsive columns fit narrow and wide viewports' {
        Assert ((Get-UiColumns 1200 250 4) -eq 4) 'Wide columns'
        Assert ((Get-UiColumns 720 250 4) -eq 2) 'Medium columns'
        Assert ((Get-UiColumns 80 250 4) -eq 1) 'Narrow columns'
        $blocked=$false;try{Get-UiColumns 1200 0 4 | Out-Null}catch{$blocked=$true};Assert $blocked 'Invalid layout bounds accepted'
    }
    Test-Case 'Display drift reuses supplied journal rather than reading it again' {
        function Get-Journal {throw 'Unexpected second journal read'}
        function Get-RegistrySnapshot {param($Path,$Name) @{Value=1}}
        $entries=@([pscustomobject]@{Kind='reg';TweakId='one';Path='HKCU:\PresentationTest';Name='value';NewValue=2})
        Assert (@(Get-TweakDrift -Entries $entries) -contains 'one') 'Drift not reported from supplied records'
        Assert (@(Get-TweakDrift -Entries @()).Count -eq 0) 'Empty supplied journal not handled'
        $blocked=$false;try{Get-TweakDrift | Out-Null}catch{$blocked=$true};Assert $blocked 'Default path bypassed journal reader'
    }
    Test-Case 'Service drift requests only recorded service names and normalizes Auto' {
        $script:serviceFilter=''
        function Get-CimInstance {param($ClassName,$Filter,$Property,$ErrorAction) $script:serviceFilter=$Filter;[pscustomobject]@{Name='SysMain';StartMode='Auto'}}
        $entries=@([pscustomobject]@{Kind='service';TweakId='svc';Name='SysMain';NewValue='Automatic'})
        Assert (@(Get-TweakDrift -Entries $entries).Count -eq 0) 'Automatic start mode falsely reported as drift'
        Assert ($script:serviceFilter -eq "Name='SysMain'") 'Service enumeration was not scoped'
    }
    Test-Case 'Embedded presets remain flat string arrays on Windows PowerShell 5.1' {
        . "$root\tools\Build-Consolidated.ps1"
        $source=New-ConsolidatedSource $root
        $parseErrors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$null,[ref]$parseErrors)
        Assert (-not $parseErrors) 'Consolidated source has parsing errors'
        $assignment=$ast.Find({param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:EmbeddedPresets'},$true)
        $localesAssignment=$ast.Find({param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:EmbeddedLocalesJson'},$true)
        & ([scriptblock]::Create($localesAssignment.Extent.Text))
        Assert ($script:EmbeddedLocalesJson -ceq (Get-Content (Join-Path $root 'Engine\Locales.json') -Raw -Encoding UTF8)) 'Locale encoding changed punctuation or text'
        # Evaluate only the generated data assignment, never the optimizer.
        & ([scriptblock]::Create($assignment.Extent.Text))
        foreach($file in @('uso_general.json','gaming_competitivo.json','streaming.json','avanzado.json')){
            $expected=Get-Content (Join-Path "$root\Profiles" $file) -Raw -Encoding UTF8 | ConvertFrom-Json
            $actual=$script:EmbeddedPresets[$file]
            Assert ($actual.Count -eq $expected.Count) "Embedded preset count differs: $file"
            foreach($id in $actual){Assert ($id -is [string]) "Nested preset array: $file"}
            Assert (($actual -join '|') -ceq ($expected -join '|')) "Embedded preset differs: $file"
        }
    }
}finally{Remove-TestEnvironment}
Write-Host "PRESENTATION: $script:pass passed; $script:fail failed"
if($script:fail){exit 1}
