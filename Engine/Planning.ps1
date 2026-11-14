# Compatibility and read-only plans. No operation is executed by this module.
function Get-AcPowerState {
    try{Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        switch([Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus.ToString()){'Online'{return 'AC'};'Offline'{return 'Battery'};default{return 'Unknown'}}
    }catch{return 'Unknown'}
}
function Get-CompatibilityContext {
    param($Hardware=$null)
    if(-not $Hardware){$Hardware=Get-HardwareInfo}
    return [pscustomobject]@{Hardware=$Hardware;Build=[int]$Hardware.Build;Power=(Get-AcPowerState)}
}
function Get-TweakEligibility {
    param($Tweak,$Context)
    $reasons=New-Object 'System.Collections.Generic.List[string]'
    if(-not $Tweak -or $Tweak.Informational){$reasons.Add('POLICY_INFORMATIONAL')}
    if(-not $Context.Hardware.Available -or $Context.Build -lt 19041){$reasons.Add('POLICY_WINDOWS')}
    if($Tweak.Hardware -and $Tweak.Hardware -ne 'All'){
        $matches=switch($Tweak.Hardware){
            'NVIDIA'{[bool]$Context.Hardware.HasNvidia};'AMDGpu'{[bool]$Context.Hardware.HasAMDGpu}
            'AMD'{[bool]$Context.Hardware.IsAMD};'Intel'{[bool]$Context.Hardware.IsIntel}
            'Laptop'{[bool]$Context.Hardware.IsLaptop};default{$false}
        }
        if(-not $matches){$reasons.Add('POLICY_HARDWARE')}
    }
    if($Tweak.Id -eq 'sys-global-timer-res' -and $Context.Build -lt 22000){$reasons.Add('POLICY_WIN11')}
    $requiresAc=$Tweak.Id -in @('power-highperf','power-plan-ultimate','power-boost-aggressive','cpu-unpark')
    if($requiresAc -and $Context.Hardware.IsLaptop -and $Context.Power -ne 'AC'){$reasons.Add('POLICY_AC')}
    return [pscustomobject]@{Allowed=($reasons.Count -eq 0);Reasons=@($reasons.ToArray());RequiresAc=$requiresAc;Evidence='POLICY_UNMEASURED'}
}
function Get-PlanLiteral($Ast){
    if($Ast -is [Management.Automation.Language.StringConstantExpressionAst] -or $Ast -is [Management.Automation.Language.ConstantExpressionAst]){
        return @{Known=$true;Value=$Ast.Value}
    }
    return @{Known=$false;Value=$null}
}
function Get-PlanCommandArguments($Command){
    $values=@{};$elements=@($Command.CommandElements)
    for($i=1;$i -lt $elements.Count-1;$i++){
        if($elements[$i] -is [Management.Automation.Language.CommandParameterAst]){$values[$elements[$i].ParameterName]=Get-PlanLiteral $elements[$i+1]}
    }
    return $values
}
function Get-TweakPlannedResources($Tweak,[switch]$ReadCurrent){
    if(-not $Tweak.Apply){return @()}
    $contract=(Get-JournalContracts)[$Tweak.Id]
    $literalWrites=@{}
    foreach($command in @($Tweak.Apply.Ast.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Set-RegValue'},$true))){
        $arguments=Get-PlanCommandArguments $command
        if($arguments.Path.Known -and $arguments.Name.Known -and $arguments.Value.Known){$literalWrites[("$($arguments.Path.Value)|$($arguments.Name.Value)").ToLowerInvariant()]=$arguments.Value.Value}
    }
    $resources=New-Object 'System.Collections.Generic.List[object]'
    foreach($reg in @($contract.Reg)){
        if(-not $reg){continue}
        $key=("$($reg.Path)|$($reg.Name)").ToLowerInvariant()
        $dynamic=[WildcardPattern]::ContainsWildcardCharacters([string]$reg.Path)
        $before=$null;$readable=$false;$exists=$false
        if($ReadCurrent -and -not $dynamic){try{$snapshot=Get-RegistrySnapshot $reg.Path $reg.Name;$before=$snapshot.Value;$exists=[bool]$snapshot.Existed;$readable=$true}catch{}}
        $resources.Add([pscustomobject]@{Kind='reg';Target="$($reg.Path) / $($reg.Name)";Before=$before;Existed=$exists;Readable=$readable;After=$literalWrites[$key];Exact=$literalWrites.ContainsKey($key);Dynamic=$dynamic;Type=$reg.Type})
    }
    foreach($name in @($contract.Service)){
        if(-not $name){continue}
        $after=$null
        foreach($command in @($Tweak.Apply.Ast.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Set-ServiceStartup'},$true))){
            $arguments=Get-PlanCommandArguments $command
            if($arguments.ServiceName.Value -eq $name -and $arguments.StartType.Known){$after=$arguments.StartType.Value}
        }
        $before=$null;$readable=$false
        if($ReadCurrent){try{$before=(Get-Service -Name $name -ErrorAction Stop).StartType.ToString();$readable=$true}catch{}}
        $resources.Add([pscustomobject]@{Kind='service';Target=[string]$name;Before=$before;Readable=$readable;After=$after;Exact=($null -ne $after);Dynamic=$false;Type='Service'})
    }
    foreach($action in @($contract.Action)){
        if($action){$resources.Add([pscustomobject]@{Kind='action';Target=[string]$action;Before=$null;Readable=$false;After=$null;Exact=$false;Dynamic=$true;Type='Action'})}
    }
    return $resources.ToArray()
}
function New-OptimizationPlan {
    param([string[]]$Ids,$Context=$null,[switch]$ReadCurrent)
    if(-not $Context){$Context=Get-CompatibilityContext}
    $index=@{};foreach($t in $script:Catalog){$index[$t.Id]=$t}
    $wanted=@{};foreach($id in @($Ids | Select-Object -Unique)){
        if(-not $index.ContainsKey($id)){throw "Unknown adjustment: $id"};$wanted[$id]=$true
    }
    $conflicts=New-Object 'System.Collections.Generic.List[string]'
    if($wanted.ContainsKey('net-autotuning-off') -and $wanted.ContainsKey('net-autotuning-normal')){$conflicts.Add('POLICY_TCP_CONFLICT')}
    $items=New-Object 'System.Collections.Generic.List[object]';$owners=@{};$overlaps=New-Object 'System.Collections.Generic.List[string]'
    foreach($t in $script:Catalog){
        if(-not $wanted.ContainsKey($t.Id)){continue}
        $eligibility=Get-TweakEligibility $t $Context
        $resources=@(Get-TweakPlannedResources $t -ReadCurrent:$ReadCurrent)
        foreach($resource in $resources){
            $key=("$($resource.Kind)|$($resource.Target)").ToLowerInvariant()
            if($owners.ContainsKey($key) -and $owners[$key].Id -ne $t.Id){
                $previous=$owners[$key]
                $overlaps.Add("$($previous.Id) / $($t.Id): $($resource.Target)")
                if($previous.Resource.Exact -and $resource.Exact -and -not (Test-ValueEqual $previous.Resource.After $resource.After)){
                    if(-not $conflicts.Contains('POLICY_RESOURCE_CONFLICT')){$conflicts.Add('POLICY_RESOURCE_CONFLICT')}
                }
            }
            $owners[$key]=@{Id=$t.Id;Resource=$resource}
        }
        $items.Add([pscustomobject]@{Id=$t.Id;Tweak=$t;Eligibility=$eligibility;Resources=$resources;Restart=(($t.Why+' '+$t.Why_EN) -match '(?i)reinicio|reboot')})
    }
    if($wanted.ContainsKey('power-highperf') -and $wanted.ContainsKey('power-plan-ultimate')){$conflicts.Add('POLICY_POWER_CONFLICT')}
    return [pscustomobject]@{CreatedUtc=[datetime]::UtcNow.ToString('o');Context=$Context;Items=@($items.ToArray());Blocked=@($items | Where-Object {-not $_.Eligibility.Allowed}).Count;Conflicts=@($conflicts.ToArray());Overlaps=@($overlaps.ToArray());CanApply=($items.Count -gt 0 -and @($items | Where-Object {-not $_.Eligibility.Allowed}).Count -eq 0 -and $conflicts.Count -eq 0)}
}
function Assert-OptimizationPlan($Plan){
    if(-not $Plan.CanApply){
        $messages=@($Plan.Items | Where-Object {-not $_.Eligibility.Allowed} | ForEach-Object {"$($_.Id): $($_.Eligibility.Reasons -join ', ')"})+@($Plan.Conflicts)
        throw ('Compatibility: '+($messages -join '; '))
    }
}
function New-SupportDiagnostic {
    param($Context,[string[]]$SelectedIds=@(),[object[]]$Records=@())
    # Explicit allowlist; never copy journal values, machine IDs, user paths or logs.
    $known=@{};foreach($t in $script:Catalog){$known[$t.Id]=$true}
    return [ordered]@{SchemaVersion=1;ProductVersion='3.1.0';CreatedUtc=[datetime]::UtcNow.ToString('o');Build=$Context.Build;Power=$Context.Power;Hardware=[ordered]@{CPU=$Context.Hardware.CPU;GPUs=@($Context.Hardware.GPUs);RamGB=$Context.Hardware.RamGB;Laptop=[bool]$Context.Hardware.IsLaptop;Available=[bool]$Context.Hardware.Available};Selected=@($SelectedIds | Where-Object {$known.ContainsKey($_)} | Select-Object -Unique);Recovery=[ordered]@{RecordCount=$Records.Count;TweakCount=@($Records | Where-Object TweakId | ForEach-Object TweakId | Select-Object -Unique).Count;IntegrityFailed=[bool]$script:JournalIntegrityFailed;KeyUnavailable=[bool]$script:JournalKeyUnavailable};Validation=[ordered]@{RealVM='pending';HardwarePerformance='not-certified'}}
}

function Read-GameProfiles([string]$Path){
    if(-not (Test-Path -LiteralPath $Path)){return @()}
    if((Get-Item -LiteralPath $Path).Length -gt 256KB){throw 'Invalid game profile store'}
    $data=Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop
    if($data.SchemaVersion -ne 1 -or @($data.Profiles).Count -gt 100){throw 'Invalid game profile store'}
    $known=@{};foreach($t in $script:Catalog){if(-not $t.Informational){$known[$t.Id]=$true}}
    $result=@()
    foreach($profile in @($data.Profiles)){
        if(-not $profile.Executable -or $profile.Executable -ne [IO.Path]::GetFileName($profile.Executable) -or $profile.Executable -notmatch '(?i)^[^\/:*?"<>|]+\.exe$' -or $profile.Executable.Length -gt 180){throw 'Invalid game executable name'}
        $ids=@($profile.Ids)
        if($ids.Count -gt 200 -or @($ids | Where-Object {$_ -isnot [string] -or -not $known.ContainsKey($_)}).Count){throw 'Invalid game profile selection'}
        $result+=,[pscustomobject]@{Executable=[string]$profile.Executable;Ids=@($ids | Select-Object -Unique)}
    }
    return $result
}
function Save-GameProfile {
    param([string]$Path,[string]$Executable,[string[]]$Ids)
    if($Executable -ne [IO.Path]::GetFileName($Executable) -or $Executable -notmatch '(?i)^[^\/:*?"<>|]+\.exe$' -or $Executable.Length -gt 180){throw 'Invalid game executable name'}
    $known=@{};foreach($t in $script:Catalog){if(-not $t.Informational){$known[$t.Id]=$true}}
    if($Ids.Count -eq 0 -or $Ids.Count -gt 200 -or @($Ids | Where-Object {-not $known.ContainsKey($_)}).Count){throw 'Invalid game profile selection'}
    $profiles=@(Read-GameProfiles $Path | Where-Object Executable -ine $Executable)
    $profiles+=,[pscustomobject]@{Executable=$Executable;Ids=@($Ids | Select-Object -Unique)}
    if($profiles.Count -gt 100){throw 'Too many game profiles'}
    $json=@{SchemaVersion=1;Profiles=$profiles} | ConvertTo-Json -Depth 5
    $tmp=$Path+'.tmp'
    try{[IO.File]::WriteAllText($tmp,$json,(New-Object Text.UTF8Encoding($true)));Move-Item -LiteralPath $tmp -Destination $Path -Force -ErrorAction Stop}
    finally{if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue}}
}
