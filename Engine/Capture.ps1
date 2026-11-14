$script:CaptureToolVersion='2.6.0'
$script:CaptureToolSHA256='B2A706BC6AD475749E3B7E3409263AA1E6906D45BDCF993F6DBC0F660188F1AF'
function Get-CaptureTool {
    $file=Join-Path $script:Root 'tools\PresentMon\PresentMon-2.6.0-x64.exe'
    if(-not (Test-Path -LiteralPath $file -PathType Leaf)){throw 'CAPTURE_TOOL_MISSING'}
    if((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $script:CaptureToolSHA256){throw 'CAPTURE_TOOL_INTEGRITY'}
    return $file
}
function Invoke-NativeGameCapture {
    param([int]$ProcessId,[long]$StartTicks,[int]$Duration=30,$State=$null)
    if($Duration -lt 15 -or $Duration -gt 120){throw 'CAPTURE_DURATION'}
    $process=Get-Process -Id $ProcessId -ErrorAction Stop
    if($process.SessionId -ne [Diagnostics.Process]::GetCurrentProcess().SessionId -or $process.StartTime.ToUniversalTime().Ticks -ne $StartTicks){throw 'SESSION_PROCESS_GONE'}
    $tool=Get-CaptureTool
    $dir=Join-Path $script:ProfDir 'Captures';New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null
    $id=[guid]::NewGuid().ToString('N');$out=Join-Path $dir ($id+'.csv')
    $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$tool;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true;$psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
    $psi.Arguments='--process_id '+$ProcessId+' --v1_metrics --timed '+$Duration+' --terminate_after_timed --terminate_on_proc_exit --no_console_stats --session_name ISOMETRY_'+$id+' --output_file "'+$out+'"'
    $native=New-Object Diagnostics.Process;$native.StartInfo=$psi
    try{
        if(-not $native.Start()){throw 'CAPTURE_START_FAILED'}
        $stdout=$native.StandardOutput.ReadToEndAsync();$stderr=$native.StandardError.ReadToEndAsync();$clock=[Diagnostics.Stopwatch]::StartNew()
        while(-not $native.WaitForExit(100)){
            if($State){$State.Total=$Duration;$State.Completed=[math]::Min($Duration,[int]$clock.Elapsed.TotalSeconds)}
            # Cooperative stop waits for this bounded capture; never terminates a game process.
            if($clock.Elapsed.TotalSeconds -gt $Duration+30){$native.Kill();throw 'CAPTURE_TIMEOUT'}
        }
        $native.WaitForExit();$err=$stderr.Result;$text=$stdout.Result
        if($native.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $out) -or (Get-Item -LiteralPath $out).Length -eq 0){throw 'CAPTURE_FAILED'}
        return [pscustomobject]@{File=$out;ToolVersion=$script:CaptureToolVersion;CreatedUtc=[datetime]::UtcNow.ToString('o');ProcessId=$ProcessId;StartTicks=$StartTicks;Seconds=$Duration}
    }finally{$native.Dispose()}
}
