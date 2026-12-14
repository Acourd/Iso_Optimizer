# Lab support functions. Dot-sourcing this file does not modify Windows.
function Get-LabPlatform {
    $computer=Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
    $product=Get-CimInstance Win32_ComputerSystemProduct -ErrorAction Stop
    $os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $bootEvent=Get-WinEvent -FilterHashtable @{LogName='System';ProviderName='Microsoft-Windows-Kernel-General';Id=12} -MaxEvents 1 -ErrorAction Stop
    if(-not $bootEvent -or -not $bootEvent.TimeCreated){throw 'A kernel boot event is required to prove real restarts'}
    $bootIdentity=('{0}:{1}' -f $bootEvent.RecordId,$bootEvent.TimeCreated.ToUniversalTime().Ticks)
    $principal=New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    [pscustomobject]@{Manufacturer=$computer.Manufacturer;Model=$computer.Model;UUID="$($product.UUID)";Boot=$bootIdentity;BootUtc=$os.LastBootUpTime.ToUniversalTime().ToString('o');OS=$os.Caption;Build=$os.BuildNumber;Admin=$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)}
}
function Assert-LabGuest {
    param([Parameter(Mandatory)][string]$ExpectedUUID,[Parameter(Mandatory)][string]$RunId)
    $platform=Get-LabPlatform
    if($platform.Manufacturer -ne 'Microsoft Corporation' -or $platform.Model -ne 'Virtual Machine'){throw 'LAB_HOST_GUARD: solo se permite una VM Hyper-V; nunca el Windows principal'}
    $id=[guid]::Empty;$uuid=[guid]::Empty
    if(-not [guid]::TryParse($RunId,[ref]$id) -or -not [guid]::TryParse($ExpectedUUID,[ref]$uuid) -or $id -eq [guid]::Empty -or $uuid -eq [guid]::Empty -or $platform.UUID -ne $ExpectedUUID){throw 'LAB_IDENTITY: identidad de la VM no coincide'}
    if(-not $platform.Admin){throw 'LAB_ADMIN: el usuario de la VM debe ser administrador'}
    return $platform
}
function Get-LabRunPath([string]$RunId){
    $id=[guid]::Empty
    if(-not [guid]::TryParse($RunId,[ref]$id) -or $id -eq [guid]::Empty){throw 'Invalid lab run id'}
    return (Join-Path ($env:SystemDrive+'\IsometryLab') $id.ToString('N'))
}
function Write-LabJson([string]$Path,$Value){
    $parent=Split-Path $Path -Parent
    if(-not (Test-Path -LiteralPath $parent)){New-Item -ItemType Directory -Path $parent -Force -ErrorAction Stop | Out-Null}
    $temporary=$Path+'.tmp'
    [IO.File]::WriteAllText($temporary,($Value | ConvertTo-Json -Depth 30),(New-Object Text.UTF8Encoding($false)))
    if(Test-Path -LiteralPath $Path){[IO.File]::Replace($temporary,$Path,($Path+'.bak'))}else{[IO.File]::Move($temporary,$Path)}
}
function ConvertTo-LabCanonical($Value){
    if($null -eq $Value){return $null}
    if($Value -is [Collections.IDictionary]){
        $ordered=[ordered]@{}
        foreach($key in @($Value.Keys | Sort-Object)){$ordered[$key]=ConvertTo-LabCanonical $Value[$key]}
        return $ordered
    }
    if($Value -is [pscustomobject]){
        $ordered=[ordered]@{}
        foreach($property in @($Value.PSObject.Properties | Sort-Object Name)){$ordered[$property.Name]=ConvertTo-LabCanonical $property.Value}
        return $ordered
    }
    if($Value -is [Array]){return ,@($Value | ForEach-Object {ConvertTo-LabCanonical $_})}
    return $Value
}
function Compare-LabState($Before,$After){
    $left=ConvertTo-LabCanonical $Before | ConvertTo-Json -Depth 30 -Compress
    $right=ConvertTo-LabCanonical $After | ConvertTo-Json -Depth 30 -Compress
    return ($left -ceq $right)
}
function Get-LabPayloadHash([string]$ProductRoot){
    $parts=@()
    foreach($name in @('ISOMETRY_v5_AETHER.exe','IsometryProtocol.ps1','Engine\Locales.json','Profiles\uso_general.json','Profiles\gaming_competitivo.json','Profiles\streaming.json','Profiles\avanzado.json','Engine\Core.ps1','Engine\Catalog.ps1','Engine\Contracts.json','Engine\Presentation.ps1','Engine\Planning.ps1','Engine\Measurements.ps1','Engine\WorkflowUI.ps1','Engine\GameSession.ps1','Engine\GameConfig.ps1','Engine\Gaming.ps1','Engine\Capture.ps1','Engine\ExperienceUI.ps1','Engine\Network.ps1','Engine\NetworkUI.ps1','tools\PresentMon\PresentMon-2.6.0-x64.exe','tools\PresentMon\LICENSE.txt','Engine\Operations.ps1','Engine\Worker.ps1','Engine\WorkerBootstrap.ps1','lab\Common.ps1','lab\Run-GuestCase.ps1','lab\Matrix.json')){
        $file=Join-Path $ProductRoot $name
        if(-not (Test-Path -LiteralPath $file -PathType Leaf)){throw "Lab payload incomplete: $name"}
        $parts+=($name+':'+(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash)
    }
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($parts -join '|'))))).Replace('-','')}finally{$sha.Dispose()}
}
function Test-LabHardware($Tweak,$Hardware){
    switch($Tweak.Hardware){
        'NVIDIA'{return [bool]$Hardware.HasNvidia};'AMDGpu'{return [bool]$Hardware.HasAMDGpu};'AMD'{return [bool]$Hardware.IsAMD};'Intel'{return [bool]$Hardware.IsIntel};'Laptop'{return [bool]$Hardware.IsLaptop};default{return $true}
    }
}
function Get-LabServiceState([string]$Name){
    $service=Get-Service -Name $Name -ErrorAction Stop
    $configuration=Get-CimInstance Win32_Service -Filter "Name='$Name'" -ErrorAction Stop
    [pscustomobject]@{Name=$Name;StartMode="$($configuration.StartMode)";Running=($service.Status -eq 'Running')}
}
function Get-LabNativeState([string]$Action){
    switch($Action){
        {$_ -in @('power.setactive','power.ultimate')} {
            $schemes=(& powercfg /list | Out-String)
            if($LASTEXITCODE -ne 0){throw 'Could not enumerate power schemes'}
            return @{Active=(Get-ActivePowerSchemeGuid);Schemes=@([regex]::Matches($schemes,'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}') | ForEach-Object {$_.Value.ToLowerInvariant()} | Sort-Object -Unique)}
        }
        'power.usb-suspend' {return @{Scheme=(Get-ActivePowerSchemeGuid);Indices=(Get-PowerSettingIndex '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226')}}
        'power.core-parking' {return @{Scheme=(Get-ActivePowerSchemeGuid);Indices=(Get-PowerSettingIndex '54533251-82be-4824-96c1-47b60b740d00' '0cc5b647-c1df-4637-891a-dec35c318583')}}
        'power.boostmode' {return @{Scheme=(Get-ActivePowerSchemeGuid);Indices=(Get-PowerSettingIndex 'SUB_PROCESSOR' 'PERFBOOSTMODE')}}
        'power.hibernate' {return @{Hibernate=(Get-RegistrySnapshot 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled');FastStartup=(Get-RegistrySnapshot 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled')}}
        'schtasks.state' {
            $map=@{};foreach($name in $script:SafeScheduledTasks){$state=Get-ScheduledTaskState $name;$map[$name]=if($state -eq 'Unknown'){'Unknown'}elseif($state -eq 'Disabled'){'Disabled'}else{'Enabled'}};return $map
        }
        'net.rss' {$map=@{};foreach($adapter in @(Get-NetAdapter | Where-Object Status -eq 'Up')){$name=[WildcardPattern]::Escape($adapter.Name);$map[$adapter.Name]="$((Get-NetAdapterRss -Name $name -ErrorAction Stop).Profile)"};return $map}
        'net.nic-powersave' {$map=@{};foreach($adapter in @(Get-NetAdapter -Physical -ErrorAction Stop)){$pm=Get-NetAdapterPowerManagement -Name ([WildcardPattern]::Escape($adapter.Name)) -ErrorAction Stop;$map[$adapter.Name]=@{SelectiveSuspend="$($pm.SelectiveSuspend)";DeviceSleepOnDisconnect="$($pm.DeviceSleepOnDisconnect)"}};return $map}
        'net.mtu' {$map=@{};foreach($adapter in @(Get-NetAdapter | Where-Object Status -eq 'Up')){$ip=Get-NetIPInterface -InterfaceAlias ([WildcardPattern]::Escape($adapter.Name)) -AddressFamily IPv4 -ErrorAction Stop;$map[$adapter.Name]=[int]$ip.NlMtu};return $map}
        {$_ -in @('dns.set','dns.set-servers')} {
            $map=Get-DnsRevertMap
            foreach($name in @($map.Keys)){if($map[$name].Mode -eq 'dhcp'){$map[$name].Servers=@()}}
            return $map
        }
        'time.ntp' {return @{Service=(Get-LabServiceState w32time);Type=(Get-RegistrySnapshot 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters' 'Type');Servers=(Get-RegistrySnapshot 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters' 'NtpServer')}}
        'cert.rootsync' {return @(Get-RootCertThumbprints | Sort-Object)}
        'bcd.setvalue' {$map=@{};foreach($name in @($script:SafeBcdValues.Keys | Sort-Object)){$map[$name]=Get-BcdValue $name};return $map}
        'tcp.autotuning' {return (Get-TcpAutotuningLevel)}
        'mmagent.memcompression' {return [bool](Get-MMAgent -ErrorAction Stop).MemoryCompression}
        'fsutil.lastaccess' {return (Get-FsutilLastAccessIndex)}
        default {throw "No lab snapshot for $Action"}
    }
}
function Get-LabSnapshot($Contract,$Targets=$null){
    $registry=@();$services=@();$actions=@{}
    if($null -eq $Targets){
        foreach($entry in @($Contract.Reg)){
            $paths=if($entry.Path -match '[*?]'){@(Get-Item -Path $entry.Path -ErrorAction SilentlyContinue | ForEach-Object {ConvertTo-RegistryPath $_.PSPath})}else{@($entry.Path)}
            foreach($registryPath in $paths){$registry+=,[pscustomobject]@{Path=$registryPath;Name=$entry.Name;State=(Get-RegistrySnapshot $registryPath $entry.Name)}}
        }
    } else {
        foreach($entry in @($Targets.Registry)){$registry+=,[pscustomobject]@{Path=$entry.Path;Name=$entry.Name;State=(Get-RegistrySnapshot $entry.Path $entry.Name)}}
    }
    foreach($name in @($Contract.Service)){$services+=,(Get-LabServiceState $name)}
    foreach($action in @($Contract.Action)){$actions[$action]=Get-LabNativeState $action}
    return [pscustomobject]@{Registry=@($registry | Sort-Object Path,Name);Services=@($services | Sort-Object Name);Actions=$actions}
}
function Add-LabJournalTargets($Snapshot,$Entries){
    foreach($entry in @($Entries | Where-Object Kind -eq 'reg')){
        if(@($Snapshot.Registry | Where-Object {$_.Path -eq $entry.Path -and $_.Name -eq $entry.Name}).Count -eq 0){
            $Snapshot.Registry+=,[pscustomobject]@{Path=$entry.Path;Name=$entry.Name;State=@{KeyExisted=[bool]$entry.KeyExisted;Existed=[bool]$entry.Existed;Value=$entry.OldValue;Type=$(if($entry.Existed){$entry.OldType}else{'String'})}}
        }
    }
    $Snapshot.Registry=@($Snapshot.Registry | Sort-Object Path,Name)
    return $Snapshot
}
function ConvertTo-LabPersistentState($Snapshot){
    $copy=ConvertTo-ParamTable ($Snapshot | ConvertTo-Json -Depth 30 | ConvertFrom-Json)
    foreach($service in @($copy.Services)){[void]$service.Remove('Running')}
    foreach($action in @($copy.Actions.Keys)){
        if($action -eq 'time.ntp'){[void]$copy.Actions[$action].Service.Remove('Running')}
    }
    return $copy
}
function Test-LabNativeParameters([string]$Action,$Params){
    if($Action -in @('power.setactive','power.ultimate')){
        $scheme=if($Action -eq 'power.ultimate'){$Params.Created}else{$Params.Scheme}
        return ("$scheme" -match '^(SCHEME_(MIN|MAX|CURRENT)|[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12})$')
    }
    if($Action -in @('power.usb-suspend','power.core-parking','power.boostmode')){return [bool]($Params.Scheme -and (Test-PowerSchemeParam $Params))}
    if($Action -in @('net.rss','net.nic-powersave','net.mtu','dns.set')){return [bool](& $script:CmdActions[$Action].Validate $Params)}
    if($Action -eq 'dns.set-servers'){
        if(@($Params.Servers).Count -lt 1 -or @($Params.Servers).Count -gt 4 -or @($Params.Adapters).Count -lt 1 -or @($Params.Adapters).Count -gt 32){return $false}
        foreach($server in $Params.Servers){if(-not (Test-IPv4Address $server)){return $false}}
        foreach($adapter in $Params.Adapters){if(-not (Test-AdapterName $adapter)){return $false}}
    }
    if($Action -in @('schtasks.state','bcd.setvalue')){return [bool](& $script:CmdActions[$Action].Validate $Params)}
    return $true
}

function Test-LabAppliedState($State){
    $journal=@(Get-Journal | Where-Object TweakId -eq $State.TweakId)
    if($script:JournalIntegrityFailed -or $journal.Count -ne @($State.EntryIds).Count){throw 'Journal changed or failed integrity checks after reboot'}
    foreach($id in @($State.EntryIds)){if(@($journal | Where-Object Id -eq $id).Count -ne 1){throw 'Journal entry missing after reboot'}}
    $contract=(Get-JournalContracts)[$State.TweakId]
    $commands=@($journal | Where-Object Kind -eq 'cmd')
    if($commands.Count -ne @($State.NativeChecks).Count){return $false}
    foreach($entry in $journal){
        if($entry.Kind -eq 'reg'){$current=Get-RegistrySnapshot $entry.Path $entry.Name;if(-not $current.Existed -or -not (Test-ValueEqual $current.Value $entry.NewValue)){return $false};$declared=@($contract.Reg | Where-Object {$_.Name -eq $entry.Name -and $entry.Path -like $_.Path});if($declared.Count -ne 1 -or $current.Type -ne $declared[0].Type){return $false}}
        if($entry.Kind -eq 'service'){$current=Get-LabServiceState $entry.Name;$expected=if($entry.NewValue -eq 'Automatic'){'Auto'}else{$entry.NewValue};if($current.StartMode -ne $expected -or ($expected -eq 'Disabled' -and $current.Running)){return $false}}
    }
    foreach($check in @($State.NativeChecks)){
        if($check.Action -notin @($contract.Action) -or @($commands | Where-Object Action -eq $check.Action).Count -ne 1){return $false}
        $definition=$script:CmdActions[$check.Action]
        $params=ConvertTo-ParamTable $check.Params
        if(-not (Test-LabNativeParameters $check.Action $params)){return $false}
        $snapshot=ConvertTo-ParamTable $check.Snapshot
        if(-not $definition.VerifyApply -or -not (& $definition.VerifyApply $params $snapshot)){return $false}
    }
    return $true
}
function Assert-LabTransition([string]$Phase,$State,[string]$Boot){
    switch($Phase){
        'VerifyAppliedBoot' {if($State.Stage -ne 'Applied' -or $State.ApplyBoot -eq $Boot){throw 'A real guest reboot is required after apply'}}
        'Revert' {if($State.Stage -notin @('Applied','AppliedBootVerified','AppliedBootFailed','ApplyFailed')){throw 'Cannot revert this lab stage'}}
        'VerifyRevertedBoot' {if($State.Stage -ne 'Reverted' -or $State.RevertBoot -eq $Boot){throw 'A real guest reboot is required after revert'}}
        default {throw 'Invalid lab phase transition'}
    }
}
