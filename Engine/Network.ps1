# Bounded, read-only network checks. Changes continue through the journaled engine.
function Test-NetworkIPv4([string]$Address){
    $ip=$null
    if($Address -notmatch '^\d{1,3}(\.\d{1,3}){3}$' -or -not [Net.IPAddress]::TryParse($Address,[ref]$ip)){return $false}
    $bytes=$ip.GetAddressBytes()
    return ($ip.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork -and $bytes[0] -gt 0 -and $bytes[0] -lt 224 -and $Address -ne '255.255.255.255')
}
function Get-NetworkSnapshot {
    $interfaces=@();$routes=@();$errors=@()
    try{$routes=@(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop | Sort-Object -Property {[int]$_.RouteMetric+[int]$_.InterfaceMetric})}catch{$errors+='routes'}
    foreach($adapter in @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object Status -eq 'Up' | Select-Object -First 32)){
        $dns=@();$gateway='';$mtu=$null;$rss=$null
        $route=$routes | Where-Object InterfaceIndex -eq $adapter.ifIndex | Select-Object -First 1
        if($route){$gateway=[string]$route.NextHop}
        try{$dns=@((Get-DnsClientServerAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction Stop).ServerAddresses | Where-Object {Test-NetworkIPv4 $_})}catch{}
        try{$mtu=(Get-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction Stop | Select-Object -First 1).NlMtu}catch{}
        try{$rss=(Get-NetAdapterRss -Name $adapter.Name -ErrorAction Stop).Enabled}catch{}
        $interfaces+=,[pscustomobject]@{Index=[int]$adapter.ifIndex;Name=[string]$adapter.Name;Description=[string]$adapter.InterfaceDescription;LinkSpeed=[string]$adapter.LinkSpeed;Gateway=$gateway;DNS=$dns;MTU=$mtu;RSS=$rss}
    }
    $default=if($routes.Count){[int]$routes[0].InterfaceIndex}elseif($interfaces.Count){$interfaces[0].Index}else{0}
    return [pscustomobject]@{CreatedUtc=[datetime]::UtcNow.ToString('o');Interfaces=$interfaces;DefaultIndex=$default;AutoTuning=(Get-TcpAutotuningLevel);Errors=$errors}
}
function Get-NetworkSampleMetrics([object[]]$Samples){
    $good=@($Samples | Where-Object {$null -ne $_ -and [double]$_ -ge 0} | ForEach-Object {[double]$_} | Sort-Object)
    $deltas=@()
    for($i=1;$i -lt $Samples.Count;$i++){if($null -ne $Samples[$i] -and $null -ne $Samples[$i-1]){$deltas+=,[math]::Abs([double]$Samples[$i]-[double]$Samples[$i-1])}}
    $median=$null;$p95=$null;$jitter=$null
    if($good.Count){$middle=[int][math]::Floor($good.Count/2);$median=if($good.Count%2){$good[$middle]}else{($good[$middle-1]+$good[$middle])/2};$p95=$good[[int][math]::Ceiling(.95*$good.Count)-1]}
    if($deltas.Count){$jitter=[math]::Round(($deltas | Measure-Object -Average).Average,2)}
    return [pscustomobject]@{Sent=$Samples.Count;Received=$good.Count;NoReplyPercent=$(if($Samples.Count){[math]::Round(100*($Samples.Count-$good.Count)/$Samples.Count,1)}else{$null});MedianMs=$median;P95Ms=$p95;JitterMs=$jitter;AdjacentPairs=$deltas.Count}
}
function Send-NetworkProbe([string]$Address,[int]$Timeout=700){
    $ping=New-Object Net.NetworkInformation.Ping
    try{$reply=$ping.Send($Address,$Timeout);if($reply.Status -eq 'Success'){return [double]$reply.RoundtripTime};return $null}catch{return $null}finally{$ping.Dispose()}
}
function Measure-NetworkEndpoint([string]$Address,[int]$Count=10,$State=$null){
    if(-not (Test-NetworkIPv4 $Address) -or $Count -lt 3 -or $Count -gt 20){throw 'NET_PARAMS'}
    $samples=New-Object 'System.Collections.Generic.List[object]'
    for($i=0;$i -lt $Count;$i++){
        if($State -and $State.CancelRequested){break}
        $samples.Add((Send-NetworkProbe $Address))
        if($State){$State.Completed++;$State.CurrentId=$Address}
        if($i -lt $Count-1){Start-Sleep -Milliseconds 100}
    }
    return [pscustomobject]@{Address=$Address;Samples=$samples.ToArray();Metrics=(Get-NetworkSampleMetrics $samples.ToArray())}
}
function Invoke-NetworkDiagnosis([string]$Target='1.1.1.1',$State=$null){
    if(-not (Test-NetworkIPv4 $Target)){throw 'NET_PARAMS'}
    $snapshot=Get-NetworkSnapshot;$route=$null;$gateway='';$index=0;$routeVerified=$false
    try{$route=Find-NetRoute -RemoteIPAddress $Target -ErrorAction Stop | Where-Object DestinationPrefix | Select-Object -First 1
        if($route){$index=[int]$route.InterfaceIndex;$gateway=[string]$route.NextHop;$routeVerified=$true}
    }catch{}
    $findings=@()
    if(-not $routeVerified){$findings+='NET_ROUTE_UNKNOWN'}
    $local=$null
    if($State){$State.Total=if(Test-NetworkIPv4 $gateway){20}else{10};$State.Completed=0}
    if(Test-NetworkIPv4 $gateway){$local=Measure-NetworkEndpoint $gateway 10 $State}
    $remote=Measure-NetworkEndpoint $Target 10 $State
    if($local -and $local.Metrics.Received -eq 0){$findings+='NET_GATEWAY_NO_REPLY'}
    elseif($local -and ($local.Metrics.NoReplyPercent -gt 0 -or $local.Metrics.JitterMs -gt 5 -or $local.Metrics.MedianMs -gt 10)){$findings+='NET_LOCAL_VARIATION'}
    if($remote.Metrics.Sent -gt 0 -and $remote.Metrics.Received -eq 0){$findings+='NET_REMOTE_NO_REPLY'}
    elseif($remote.Metrics.NoReplyPercent -gt 0 -or $remote.Metrics.JitterMs -gt 10){$findings+='NET_REMOTE_VARIATION'}
    if(-not $findings.Count){$findings+=if($remote.Metrics.Sent -eq 10 -and (-not $local -or $local.Metrics.Sent -eq 10)){'NET_SAMPLE_STABLE'}else{'NET_SAMPLE_INCOMPLETE'}}
    return [pscustomobject]@{Version=1;CreatedUtc=[datetime]::UtcNow.ToString('o');Target=$Target;RouteIndex=$index;RouteVerified=$routeVerified;Gateway=$local;Remote=$remote;Findings=$findings;Snapshot=$snapshot;CausalClaim=$false;Cancelled=[bool]($State -and $State.CancelRequested)}
}
function New-NetworkDnsQuery([string]$Domain,[int]$Id){
    if($Id -lt 0 -or $Id -gt 65535 -or $Domain -notin @('www.microsoft.com','www.cloudflare.com')){throw 'NET_PARAMS'}
    $list=New-Object 'System.Collections.Generic.List[byte]'
    foreach($byte in @([byte]($Id -shr 8),[byte]($Id -band 255),1,0,0,1,0,0,0,0,0,0)){$list.Add([byte]$byte)}
    foreach($label in $Domain.Split('.')){$list.Add([byte]$label.Length);$list.AddRange([Text.Encoding]::ASCII.GetBytes($label))}
    $list.AddRange([byte[]]@(0,0,1,0,1));return ,$list.ToArray()
}
function Test-NetworkDnsReply([byte[]]$Query,[byte[]]$Reply){
    if($Reply.Length -lt $Query.Length -or $Reply.Length -gt 4096){return $false}
    if($Reply[0] -ne $Query[0] -or $Reply[1] -ne $Query[1] -or ($Reply[2] -band 128) -eq 0 -or ($Reply[2] -band 2) -ne 0 -or ($Reply[3] -band 15) -ne 0 -or $Reply[4] -ne 0 -or $Reply[5] -ne 1 -or ($Reply[6]*256+$Reply[7]) -lt 1){return $false}
    for($i=12;$i -lt $Query.Length;$i++){if($Reply[$i] -ne $Query[$i]){return $false}}
    $offset=$Query.Length;$hasAddress=$false;$answerCount=$Reply[6]*256+$Reply[7]
    if($answerCount -gt 64){return $false}
    for($record=0;$record -lt $answerCount;$record++){
        $labels=0
        while($true){
            if($offset -ge $Reply.Length -or $labels++ -gt 128){return $false};$length=[int]$Reply[$offset]
            if(($length -band 192) -eq 192){if($offset+1 -ge $Reply.Length){return $false};$pointer=($length -band 63)*256+$Reply[$offset+1];if($pointer -lt 12 -or $pointer -ge $offset){return $false};$offset+=2;break}
            if($length -gt 63){return $false};$offset++;if($length -eq 0){break};$offset+=$length
        }
        if($offset+10 -gt $Reply.Length){return $false}
        $type=[int]$Reply[$offset]*256+$Reply[$offset+1];$class=[int]$Reply[$offset+2]*256+$Reply[$offset+3];$size=[int]$Reply[$offset+8]*256+$Reply[$offset+9];$offset+=10
        if($offset+$size -gt $Reply.Length){return $false}
        if($type -eq 1 -and $class -eq 1 -and $size -eq 4){$hasAddress=$true};$offset+=$size
    }
    return $hasAddress
}
function Measure-NetworkDnsQuery([string]$Server,[string]$Domain,[ValidateRange(1,65535)][int]$Port=53){
    if(-not (Test-NetworkIPv4 $Server)){throw 'NET_PARAMS'}
    $random=New-Object byte[] 2;$rng=[Security.Cryptography.RandomNumberGenerator]::Create();try{$rng.GetBytes($random)}finally{$rng.Dispose()}
    $query=New-NetworkDnsQuery $Domain ([int]$random[0]*256+[int]$random[1])
    $client=New-Object Net.Sockets.UdpClient
    try{
        $client.Connect($Server,$Port);$client.Client.ReceiveTimeout=900
        $watch=[Diagnostics.Stopwatch]::StartNew();[void]$client.Send($query,$query.Length)
        $sender=New-Object Net.IPEndPoint([Net.IPAddress]::Any,0);$reply=$client.Receive([ref]$sender)
        if(-not (Test-NetworkDnsReply $query $reply)){return $null}
        return [math]::Round($watch.Elapsed.TotalMilliseconds,2)
    }catch{return $null}finally{$client.Dispose()}
}
function Invoke-NetworkDnsBenchmark([int]$InterfaceIndex,$State=$null){
    $snapshot=Get-NetworkSnapshot;$adapter=$snapshot.Interfaces | Where-Object Index -eq $InterfaceIndex | Select-Object -First 1
    if(-not $adapter){throw 'NET_ADAPTER_GONE'}
    $providers=@(@{Name='Cloudflare';Servers=@('1.1.1.1','1.0.0.1')},@{Name='Google';Servers=@('8.8.8.8','8.8.4.4')},@{Name='Quad9';Servers=@('9.9.9.9','149.112.112.112')})
    foreach($server in @($adapter.DNS | Select-Object -First 2)){$providers+=@{Name='Current';Servers=@($server)}}
    $results=@();if($State){$State.Total=$providers.Count*4;$State.Completed=0}
    # Rotate provider order to reduce a fixed first-provider bias; caches still affect results.
    $offset=Get-Random -Minimum 0 -Maximum $providers.Count
    for($n=0;$n -lt $providers.Count;$n++){
        if($State -and $State.CancelRequested){break}
        $provider=$providers[($n+$offset)%$providers.Count];$samples=New-Object 'System.Collections.Generic.List[object]'
        foreach($round in 1..2){foreach($domain in @('www.microsoft.com','www.cloudflare.com')){
            if($State -and $State.CancelRequested){break}
            $samples.Add((Measure-NetworkDnsQuery $provider.Servers[0] $domain))
            if($State){$State.Completed++;$State.CurrentId=$provider.Name}
        }}
        $metrics=Get-NetworkSampleMetrics $samples.ToArray()
        $results+=,[pscustomobject]@{Name=$provider.Name;Servers=$provider.Servers;Metrics=$metrics;Eligible=($provider.Name -ne 'Current' -and $metrics.Sent -eq 4 -and $metrics.Received -eq 4)}
    }
    return [pscustomobject]@{InterfaceIndex=$InterfaceIndex;AdapterName=$adapter.Name;CreatedUtc=[datetime]::UtcNow.ToString('o');Results=$results;Cancelled=[bool]($State -and $State.CancelRequested);QueriesPerProvider=4;Transport='UDP/53';CausalClaim=$false}
}
function Get-NetworkDnsChangeMap([int]$InterfaceIndex){
    if($InterfaceIndex -lt 1){throw 'NET_PARAMS'}
    $adapter=Get-NetAdapter -InterfaceIndex $InterfaceIndex -ErrorAction Stop
    if($adapter.Status -ne 'Up'){throw 'NET_ADAPTER_GONE'}
    $all=Get-DnsRevertMap;$map=@{}
    if(-not $all.ContainsKey($adapter.Name)){throw 'NET_ADAPTER_GONE'}
    $map[$adapter.Name]=$all[$adapter.Name];return $map
}
function Export-NetworkReport($Report,[string]$File){
    # Explicit local user export; adapter alias, target and gateway can identify the network.
    if(-not $Report){throw 'NET_REPORT_MISSING'}
    $Report | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $File -Encoding UTF8 -ErrorAction Stop
}
