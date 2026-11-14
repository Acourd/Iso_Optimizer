$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$PSScriptRoot\Test-Environment.ps1"
Initialize-TestEnvironment
. "$root\Engine\Core.ps1"
. "$root\Engine\Catalog.ps1"
. "$root\Engine\Planning.ps1"
. "$root\Engine\Network.ps1"
$script:Journal=Join-Path $script:TestSandbox 'network.json';$script:JournalValidationWarned=$true
$script:pass=0;$script:fail=0
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
function Reject([scriptblock]$Body,[string]$Code){$blocked=$false;try{& $Body | Out-Null}catch{$blocked=($_.Exception.Message -match [regex]::Escape($Code))};Assert $blocked "Expected rejection: $Code"}
function Test-Case($Name,[scriptblock]$Body){try{& $Body;$script:pass++;Write-Host "[OK] $Name"}catch{$script:fail++;Write-Host "[FAIL] $Name : $($_.Exception.Message)"}}
function Fixture-Snapshot {[pscustomobject]@{AutoTuning='disabled';DefaultIndex=7;Interfaces=@([pscustomobject]@{Index=7;Name='Fixture';DNS=@('192.0.2.53');Gateway='192.0.2.1';LinkSpeed='1 Gbps';MTU=1500;RSS=$true;Description='Fixture NIC'})}}
function Fixture-Response([byte[]]$Query){
    $reply=[byte[]]($Query+[byte[]]@(192,12,0,1,0,1,0,0,0,60,0,4,192,0,2,5))
    $reply[2]=129;$reply[3]=128;$reply[6]=0;$reply[7]=1;return ,$reply
}
try{
    Test-Case 'Network targets accept explicit IPv4 and reject schemes, host names and multicast' {
        Assert (Test-NetworkIPv4 '192.0.2.5') 'Valid IPv4 rejected'
        foreach($bad in @('1.1.1.1;whoami','https://example.com','example.com','1.1.1','224.0.0.1','0.0.0.0','255.255.255.255','999.1.1.1','::1')){Assert (-not (Test-NetworkIPv4 $bad)) "Unsafe target: $bad"}
    }
    Test-Case 'TCP reading uses the named Internet setting instead of the first netsh status' {
        function Get-NetTCPSetting {param($SettingName) Assert ($SettingName -eq 'Internet') 'Wrong template';[pscustomobject]@{AutoTuningLevelLocal='Normal'}}
        function netsh {throw 'Localized text parsing used'}
        Assert ((Get-TcpAutotuningLevel) -eq 'normal') 'Structured normal not read'
    }
    Test-Case 'Unknown TCP state remains unknown instead of silently selecting a level' {
        function Get-NetTCPSetting {[pscustomobject]@{AutoTuningLevelLocal='Unsupported'}}
        Assert ($null -eq (Get-TcpAutotuningLevel)) 'Unknown value inferred'
    }
    Test-Case 'Auto-Tuning build rejects injection and normal and disabled plans conflict' {
        $action=$script:CmdActions['tcp.autotuning']
        Assert ((& $action.Build @{Level='normal'}) -match 'autotuninglevel=normal') 'Wrong normal target'
        Reject {& $action.Build @{Level='normal;whoami'}} 'TCP_PARAMS'
        $context=[pscustomobject]@{Build=22631;Power='AC';Hardware=@{Available=$true;IsLaptop=$false}}
        $plan=New-OptimizationPlan @('net-autotuning-normal','net-autotuning-off') $context
        Assert (-not $plan.CanApply -and $plan.Conflicts -contains 'POLICY_TCP_CONFLICT') 'Contradictory TCP settings accepted'
    }
    Test-Case 'Normal TCP action journals exact prior state and recovers with read-back' {
        $script:FakeTcp='restricted'
        function Get-TcpAutotuningLevel {return $script:FakeTcp}
        function netsh {param($a,$b,$c,$d,$e) if($e -match '^autotuninglevel=(disabled|normal|restricted|highlyrestricted|experimental)$'){$script:FakeTcp=$matches[1];$global:LASTEXITCODE=0}else{throw 'Unexpected native command'}}
        $tweak=$script:Catalog | Where-Object Id -eq 'net-autotuning-normal'
        $tx=Invoke-TweakTransaction -TweakId $tweak.Id -Apply $tweak.Apply -ApplyArgs @($tweak.Id)
        Assert ($tx.Ok -and $script:FakeTcp -eq 'normal' -and @(Get-Journal).Count -eq 1) 'Normal TCP not journaled'
        $restore=Restore-Tweak $tweak.Id
        Assert ($restore.Failed -eq 0 -and $script:FakeTcp -eq 'restricted' -and @(Get-Journal).Count -eq 0) 'Prior TCP state lost'
    }
    Test-Case 'ICMP metrics retain missing replies and use valid adjacent samples for variation' {
        $m=Get-NetworkSampleMetrics @(10.0,$null,20.0,30.0)
        Assert ($m.Sent -eq 4 -and $m.Received -eq 3 -and $m.NoReplyPercent -eq 25 -and $m.MedianMs -eq 20 -and $m.P95Ms -eq 30 -and $m.JitterMs -eq 10 -and $m.AdjacentPairs -eq 1) 'Incorrect metric handling'
    }
    Test-Case 'No ICMP response does not invent zero latency or jitter' {
        $m=Get-NetworkSampleMetrics @($null,$null,$null)
        Assert ($m.Received -eq 0 -and $m.NoReplyPercent -eq 100 -and $null -eq $m.MedianMs -and $null -eq $m.JitterMs) 'Failure appears fast'
        $m=Get-NetworkSampleMetrics @();Assert ($null -eq $m.NoReplyPercent -and $m.Sent -eq 0) 'Empty sample implies loss'
    }
    Test-Case 'Probe cancellation sends no subsequent traffic' {
        function Send-NetworkProbe {throw 'Probe sent after cancellation'}
        $state=@{CancelRequested=$true;Completed=0}
        $r=Measure-NetworkEndpoint '192.0.2.1' 10 $state
        Assert ($r.Metrics.Sent -eq 0) 'Cancelled probes counted'
        Reject {Measure-NetworkEndpoint '1.1.1.1' 99} 'NET_PARAMS'
    }
    Test-Case 'A local loopback probe exercises the actual ICMP implementation without Internet traffic' {
        $sample=Send-NetworkProbe '127.0.0.1'
        Assert ($null -ne $sample -and $sample -ge 0) 'Loopback did not reply'
    }
    Test-Case 'Diagnosis uses Windows best route and reports gateway filtering without blaming the ISP' {
        function Get-NetworkSnapshot {Fixture-Snapshot}
        function Find-NetRoute {[pscustomobject]@{DestinationPrefix='0.0.0.0/0';InterfaceIndex=7;NextHop='192.0.2.1'}}
        function Send-NetworkProbe {param($Address) if($Address -eq '192.0.2.1'){return $null};return 15.0}
        function Start-Sleep {}
        $r=Invoke-NetworkDiagnosis '192.0.2.9'
        Assert ($r.RouteVerified -and $r.RouteIndex -eq 7 -and $r.Findings -contains 'NET_GATEWAY_NO_REPLY' -and -not $r.CausalClaim) 'Filtering treated as causal fault'
        Assert ($r.Remote.Metrics.Received -eq 10 -and $null -eq $r.Gateway.Metrics.MedianMs) 'Route samples lost'
    }
    Test-Case 'Unknown route does not fabricate gateway or adapter identity' {
        function Get-NetworkSnapshot {Fixture-Snapshot}
        function Find-NetRoute {throw 'Unavailable'}
        function Send-NetworkProbe {return 10.0}
        function Start-Sleep {}
        $r=Invoke-NetworkDiagnosis '192.0.2.9'
        Assert (-not $r.RouteVerified -and $null -eq $r.Gateway -and $r.RouteIndex -eq 0 -and $r.Findings -contains 'NET_ROUTE_UNKNOWN') 'Route inferred from arbitrary adapter'
    }
    Test-Case 'DNS question and valid A answer framing agree on transaction and name' {
        $q=New-NetworkDnsQuery 'www.microsoft.com' 1234
        Assert ($q[0] -eq 4 -and $q[1] -eq 210 -and $q[5] -eq 1) 'Incorrect DNS header'
        $r=Fixture-Response $q
        Assert (Test-NetworkDnsReply $q $r) 'Valid A response rejected'
        Reject {New-NetworkDnsQuery 'arbitrary.invalid' 1} 'NET_PARAMS'
    }
    Test-Case 'DNS rejects wrong transaction, question, negative and truncated replies' {
        $q=New-NetworkDnsQuery 'www.microsoft.com' 1234
        foreach($kind in @('id','question','rcode','truncated','short','noanswer','rdlength')){
            $r=Fixture-Response $q
            switch($kind){'id'{$r[0]=9};'question'{$r[13]=120};'rcode'{$r[3]=131};'truncated'{$r[2]=131};'short'{$r=[byte[]]@(0,1)};'noanswer'{$r[7]=0};'rdlength'{$r[$r.Length-6]=1}}
            Assert (-not (Test-NetworkDnsReply $q $r)) "Invalid response accepted: $kind"
        }
    }
    Test-Case 'DNS UDP roundtrip validates an actual local fixture response on an ephemeral port' {
        $server=New-Object Net.Sockets.UdpClient([Net.IPEndPoint]::new([Net.IPAddress]::Loopback,0));$server.Client.ReceiveTimeout=2500
        $port=$server.Client.LocalEndPoint.Port;$worker=[powershell]::Create()
        [void]$worker.AddScript({
            param($socket)
            $from=[Net.IPEndPoint]::new([Net.IPAddress]::Any,0);$q=$socket.Receive([ref]$from)
            $r=[byte[]]($q+[byte[]]@(192,12,0,1,0,1,0,0,0,60,0,4,192,0,2,5));$r[2]=129;$r[3]=128;$r[7]=1
            [void]$socket.Send($r,$r.Length,$from)
        }).AddArgument($server)
        $handle=$worker.BeginInvoke()
        try{$ms=Measure-NetworkDnsQuery '127.0.0.1' 'www.microsoft.com' $port;Assert ($null -ne $ms -and $ms -ge 0) 'DNS socket path failed';$worker.EndInvoke($handle) | Out-Null}
        finally{$server.Dispose();$worker.Dispose()}
    }
    Test-Case 'DNS providers need every sample and current DNS is never an apply candidate' {
        function Get-NetworkSnapshot {Fixture-Snapshot}
        function Measure-NetworkDnsQuery {param($Server,$Domain) if($Server -eq '8.8.8.8' -and $Domain -eq 'www.microsoft.com'){return $null};return 12.0}
        $r=Invoke-NetworkDnsBenchmark 7
        $google=$r.Results | Where-Object Name -eq 'Google';$current=$r.Results | Where-Object Name -eq 'Current'
        Assert ($r.Results.Count -eq 4 -and -not $google.Eligible -and -not $current.Eligible -and @($r.Results | Where-Object Eligible).Count -eq 2) 'Incomplete provider can be applied'
        Assert (-not $r.CausalClaim -and $r.QueriesPerProvider -eq 4) 'Unsupported performance claim'
    }
    Test-Case 'DNS benchmark cancellation performs no queries and rejects missing adapter' {
        function Get-NetworkSnapshot {Fixture-Snapshot}
        function Measure-NetworkDnsQuery {throw 'Query after cancellation'}
        $r=Invoke-NetworkDnsBenchmark 7 @{CancelRequested=$true}
        Assert ($r.Cancelled -and $r.Results.Count -eq 0) 'Cancelled DNS work continued'
        Reject {Invoke-NetworkDnsBenchmark 99} 'NET_ADAPTER_GONE'
    }
    Test-Case 'DNS change map includes only the chosen live adapter and preserves DHCP state' {
        function Get-NetAdapter {param($InterfaceIndex) [pscustomobject]@{Name='Fixture';Status='Up'}}
        function Get-DnsRevertMap {@{Fixture=@{Mode='dhcp';Servers=@()};Other=@{Mode='static';Servers=@('192.0.2.53')}}}
        $map=Get-NetworkDnsChangeMap 7
        Assert ($map.Count -eq 1 -and $map.ContainsKey('Fixture') -and $map.Fixture.Mode -eq 'dhcp') 'DNS scope or DHCP recovery lost'
    }
    Test-Case 'Network report export keeps raw sample counts and explicit no-causality field' {
        $report=@{Target='192.0.2.5';CausalClaim=$false;Metrics=(Get-NetworkSampleMetrics @(10,$null,30))}
        $file=Join-Path $script:TestSandbox 'network-report.json';Export-NetworkReport $report $file
        $saved=Get-Content $file -Raw | ConvertFrom-Json
        Assert ($saved.Metrics.Sent -eq 3 -and $saved.Metrics.Received -eq 2 -and -not $saved.CausalClaim) 'Export lost sample evidence'
    }
}finally{Remove-TestEnvironment}
Write-Host "NETWORK: $script:pass passed, $script:fail failed"
if($script:fail){exit 1}
