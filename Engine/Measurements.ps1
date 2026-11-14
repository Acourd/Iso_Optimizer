# Local, bounded PresentMon CSV analysis. No injection, process tuning or executable downloads.
function Get-MeasurementMedian([double[]]$Values){
    if($Values.Count -eq 0){throw 'Empty measurement'}
    $sorted=@($Values | Sort-Object);$mid=[int][math]::Floor($sorted.Count/2)
    if($sorted.Count%2){return [double]$sorted[$mid]}
    return ([double]$sorted[$mid-1]+[double]$sorted[$mid])/2
}
function Get-FrameMetrics([double[]]$Milliseconds){
    if($Milliseconds.Count -lt 2){throw 'MEASURE_TOO_SHORT'}
    foreach($value in $Milliseconds){if([double]::IsNaN($value) -or [double]::IsInfinity($value) -or $value -le 0 -or $value -gt 60000){throw 'MEASURE_BAD_VALUE'}}
    $sorted=@($Milliseconds | Sort-Object);$sum=0.0
    foreach($value in $Milliseconds){$sum+=$value}
    $tail=[math]::Max(1,[int][math]::Ceiling($sorted.Count*.01));$tailSum=0.0
    for($i=$sorted.Count-$tail;$i -lt $sorted.Count;$i++){$tailSum+=$sorted[$i]}
    return [pscustomobject]@{Frames=$Milliseconds.Count;DurationSeconds=[math]::Round($sum/1000,3);AverageFPS=[math]::Round(1000*$Milliseconds.Count/$sum,3);Low1FPS=[math]::Round(1000/($tailSum/$tail),3);P99Ms=[math]::Round($sorted[[math]::Max(0,[int][math]::Ceiling(.99*$sorted.Count)-1)],3);MedianMs=[math]::Round((Get-MeasurementMedian $Milliseconds),3)}
}
function Read-FrameCaptureFile([string]$Path){
    $file=Get-Item -LiteralPath $Path -ErrorAction Stop
    if($file.PSIsContainer -or $file.Length -gt 20MB -or $file.Extension -ne '.csv'){throw 'MEASURE_FILE_LIMIT'}
    $stream=[IO.File]::Open($file.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        if($stream.Length -gt 20MB){throw 'MEASURE_FILE_LIMIT'}
        $reader=New-Object IO.BinaryReader($stream)
        $bytes=$reader.ReadBytes([int]$stream.Length)
    }finally{$stream.Dispose()}
    $text=[Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF)
    $rows=@(ConvertFrom-Csv -InputObject $text -ErrorAction Stop)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$sourceHash=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','')}finally{$sha.Dispose()}
    if($rows.Count -lt 2 -or $rows.Count -gt 250000){throw 'MEASURE_FILE_LIMIT'}
    $headers=@($rows[0].PSObject.Properties.Name)
    $metric=if($headers -contains 'MsBetweenPresents'){'MsBetweenPresents'}elseif($headers -contains 'FrameTime'){'FrameTime'}elseif($headers -contains 'CPUFrameTime'){'CPUFrameTime'}else{throw 'MEASURE_SCHEMA'}
    foreach($required in @('Application','ProcessID','SwapChainAddress')){if($headers -notcontains $required){throw 'MEASURE_SCHEMA'}}
    $groups=@{};$invalid=0
    foreach($row in $rows){
        $parts=@([string]$row.Application,[string]$row.ProcessID,[string]$row.SwapChainAddress)
        if(@($parts | Where-Object {[string]::IsNullOrWhiteSpace($_) -or $_.Length -gt 260 -or $_ -match '[|\r\n]'}).Count){throw 'MEASURE_SCHEMA'}
        $key=$parts -join '|'
        if(-not $groups.ContainsKey($key)){$groups[$key]=@{Key=$key;Application=[IO.Path]::GetFileName($parts[0]);PID=$parts[1];SwapChain=$parts[2];Values=(New-Object 'System.Collections.Generic.List[double]');Invalid=0;Rows=0;BoundaryOmitted=0}}
        if($groups.Count -gt 64){throw 'MEASURE_STREAM'}
        $first=($groups[$key].Rows -eq 0);$groups[$key].Rows++
        $number=0.0
        if(-not [double]::TryParse([string]$row.$metric,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$number) -or [double]::IsNaN($number) -or [double]::IsInfinity($number) -or $number -le 0 -or $number -gt 60000){
            if($first -and ([string]$row.$metric -in @('0','0.0','NA',''))){$groups[$key].BoundaryOmitted++;continue}
            $groups[$key].Invalid++;$invalid++;continue
        }
        $groups[$key].Values.Add($number)
    }
    return [pscustomobject]@{SourceHash=$sourceHash;Metric=$metric;Streams=@($groups.Values | Sort-Object Key);Invalid=$invalid}
}
function New-FrameCapture {
    param($File,[string]$StreamKey,[hashtable]$Conditions)
    $stream=@($File.Streams | Where-Object Key -ceq $StreamKey)
    if($stream.Count -ne 1){throw 'MEASURE_STREAM'}
    # An invalid row is not silently discarded: it could hide a real long stall.
    if($stream[0].Invalid -gt 0){throw 'MEASURE_BAD_VALUE'}
    foreach($name in @('Game','Scenario','Settings','Machine')){if([string]::IsNullOrWhiteSpace([string]$Conditions[$name]) -or ([string]$Conditions[$name]).Length -gt 240){throw 'MEASURE_CONDITIONS'}}
    $metrics=Get-FrameMetrics $stream[0].Values.ToArray()
    return [pscustomobject]@{SchemaVersion=1;SourceHash=$File.SourceHash;Metric=$File.Metric;Application=$stream[0].Application;Conditions=[pscustomobject]@{Game=$Conditions.Game.Trim();Scenario=$Conditions.Scenario.Trim();Settings=$Conditions.Settings.Trim();Machine=$Conditions.Machine.Trim()};Metrics=$metrics;BoundaryRowsOmitted=$stream[0].BoundaryOmitted;CreatedUtc=[datetime]::UtcNow.ToString('o')}
}
function Compare-FrameCaptures {
    param([object[]]$Baseline,[object[]]$After)
    $all=@($Baseline)+@($After)
    if($Baseline.Count -eq 0 -or $After.Count -eq 0){throw 'MEASURE_NEED_BOTH'}
    $reference=$all[0];$hashes=@{}
    foreach($capture in $all){
        if($hashes.ContainsKey($capture.SourceHash)){throw 'MEASURE_DUPLICATE'};$hashes[$capture.SourceHash]=$true
        if($capture.Metric -cne $reference.Metric -or $capture.Application -ine $reference.Application){throw 'MEASURE_MISMATCH'}
        foreach($name in @('Game','Scenario','Settings','Machine')){if($capture.Conditions.$name -cne $reference.Conditions.$name){throw 'MEASURE_MISMATCH'}}
        if($capture.Metrics.Frames -lt 300 -or $capture.Metrics.DurationSeconds -lt 10){throw 'MEASURE_TOO_SHORT'}
        $ratio=$capture.Metrics.DurationSeconds/$reference.Metrics.DurationSeconds
        if($ratio -lt .8 -or $ratio -gt 1.25){throw 'MEASURE_DURATION'}
    }
    $baseFPS=Get-MeasurementMedian @($Baseline | ForEach-Object {$_.Metrics.AverageFPS})
    $afterFPS=Get-MeasurementMedian @($After | ForEach-Object {$_.Metrics.AverageFPS})
    $baseP99=Get-MeasurementMedian @($Baseline | ForEach-Object {$_.Metrics.P99Ms})
    $afterP99=Get-MeasurementMedian @($After | ForEach-Object {$_.Metrics.P99Ms})
    $baseLow=Get-MeasurementMedian @($Baseline | ForEach-Object {$_.Metrics.Low1FPS})
    $afterLow=Get-MeasurementMedian @($After | ForEach-Object {$_.Metrics.Low1FPS})
    $fpsDelta=100*($afterFPS/$baseFPS-1);$p99Delta=100*($afterP99/$baseP99-1);$lowDelta=100*($afterLow/$baseLow-1)
    $conclusion='MEASURE_EXPLORATORY'
    if($Baseline.Count -ge 3 -and $After.Count -ge 3){
        $baseRange=@($Baseline | ForEach-Object {$_.Metrics.AverageFPS} | Measure-Object -Minimum -Maximum)[0]
        $afterRange=@($After | ForEach-Object {$_.Metrics.AverageFPS} | Measure-Object -Minimum -Maximum)[0]
        if($fpsDelta -gt 3 -and $p99Delta -lt -3 -and $lowDelta -gt 3 -and $afterRange.Minimum -gt $baseRange.Maximum){$conclusion='MEASURE_BETTER'}
        elseif($fpsDelta -lt -3 -and $p99Delta -gt 3 -and $lowDelta -lt -3 -and $afterRange.Maximum -lt $baseRange.Minimum){$conclusion='MEASURE_WORSE'}
        elseif(($fpsDelta -gt 3 -and ($p99Delta -gt 3 -or $lowDelta -lt -3)) -or ($fpsDelta -lt -3 -and ($p99Delta -lt -3 -or $lowDelta -gt 3))){$conclusion='MEASURE_MIXED'}
        else{$conclusion='MEASURE_UNCLEAR'}
    }
    return [pscustomobject]@{SchemaVersion=1;BaselineRuns=$Baseline.Count;AfterRuns=$After.Count;Metric=$reference.Metric;Conditions=$reference.Conditions;Baseline=[pscustomobject]@{AverageFPS=$baseFPS;Low1FPS=$baseLow;P99Ms=$baseP99};After=[pscustomobject]@{AverageFPS=$afterFPS;Low1FPS=$afterLow;P99Ms=$afterP99};FPSDeltaPercent=[math]::Round($fpsDelta,2);Low1DeltaPercent=[math]::Round($lowDelta,2);P99DeltaPercent=[math]::Round($p99Delta,2);Conclusion=$conclusion;CausalClaim=$false;ConditionsSource='UserDeclared';Runs=@($all | ForEach-Object {[pscustomobject]@{SourceHash=$_.SourceHash;Frames=$_.Metrics.Frames;DurationSeconds=$_.Metrics.DurationSeconds;AverageFPS=$_.Metrics.AverageFPS;Low1FPS=$_.Metrics.Low1FPS;P99Ms=$_.Metrics.P99Ms;BoundaryRowsOmitted=$_.BoundaryRowsOmitted}});SourceHashes=@($all.SourceHash);CreatedUtc=[datetime]::UtcNow.ToString('o')}
}
