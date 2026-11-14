# Execute every catalog Apply against synthetic hardware and capture mutations.
# Native commands are built and parsed, never executed.
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$root\Engine\Core.ps1"
. "$root\Engine\Catalog.ps1"
$script:CatalogChecks=0; $fail=0
$scheme='11111111-2222-3333-4444-555555555555'
$adapterGuid='{AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE}'
function Write-Log { param($Message,$Level) }
function Get-ActivePowerSchemeGuid { $scheme }
function Get-PowerSettingIndex { param($SubGroup,$Setting) @{Ac=1;Dc=1} }
function Get-BcdValue { param($Name) if($Name -eq 'hypervisorlaunchtype'){'auto'}else{'yes'} }
function Get-FsutilLastAccessIndex { 2 }
function Get-TcpAutotuningLevel { 'normal' }
function Get-Service { param($Name,$ErrorAction) [pscustomobject]@{Status='Stopped';StartType='Manual'} }
function Get-ScheduledTaskState { param($Path) 'Ready' }
function Get-NetAdapter { param([switch]$Physical,$ErrorAction) [pscustomobject]@{Name='Ethernet';Status='Up';InterfaceGuid=$adapterGuid;InterfaceIndex=7;InterfaceDescription='Synthetic NIC'} }
function Get-NetAdapterPowerManagement { param($Name,$ErrorAction) [pscustomobject]@{SelectiveSuspend='Enabled';DeviceSleepOnDisconnect='Disabled';AllowComputerToTurnOffDevice='Enabled'} }
function Get-NetAdapterRss { param($Name,$ErrorAction) [pscustomobject]@{Profile='Closest'} }
function Get-NetIPInterface { param($AddressFamily,$InterfaceIndex,$ErrorAction) [pscustomobject]@{InterfaceAlias='Ethernet';NlMtu=1500;ConnectionState='Connected'} }
function Get-MMAgent { param($ErrorAction) [pscustomobject]@{MemoryCompression=$true} }
function Get-CimInstance { param($ClassName,$ErrorAction)
    if($ClassName -eq 'Win32_USBHub'){ [pscustomobject]@{PNPDeviceID='USB\VID_TEST\1'} } else { throw "Unexpected CIM read: $ClassName" }
}
function Get-PnpDevice { param($Class,$Status,$FriendlyName,$ErrorAction)
    if($Class -eq 'Display'){ [pscustomobject]@{FriendlyName='NVIDIA Test GPU';InstanceId='PCI\VEN_10DE&DEV_1234\1'} }
    elseif($Class -eq 'USB'){ [pscustomobject]@{FriendlyName='Test xHCI';InstanceId='PCI\VEN_1234&DEV_1111\1'} }
    elseif($FriendlyName){ [pscustomobject]@{FriendlyName='Synthetic NIC';InstanceId='PCI\VEN_1234&DEV_2222\1'} }
    else { [pscustomobject]@{FriendlyName='High Definition Audio Controller';InstanceId='PCI\VEN_1234&DEV_3333\1'} }
}
function Get-ChildItem { param($Path,$ErrorAction)
    if($Path -like '*Control\Class*'){
        $native='HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0000'
        return [pscustomobject]@{PSPath="Microsoft.PowerShell.Core\Registry::$native";Name=$native;PSChildName='0000'}
    }
    if($Path -notlike 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces*'){ throw "Unexpected enumeration: $Path" }
    $native="HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$adapterGuid"
    [pscustomobject]@{PSPath="Microsoft.PowerShell.Core\Registry::$native";Name=$native;PSChildName=$adapterGuid}
}
function Get-ItemProperty { param($Path,$Name,$ErrorAction) [pscustomobject]@{DhcpIPAddress='192.0.2.1'} }
function Test-Path { param($Path) return $true }
function Get-RegValue { param($Path,$Name)
    switch($Name){
        'Type' { 'NTP' }; 'NtpServer' { 'time.windows.com,0x9' }; 'NameServer' { '192.0.2.53' }
        default { 1 }
    }
}
function Get-DnsRevertMap { @{Ethernet=@{Mode='static';Servers=@('192.0.2.53')}} }
function Clear-StandbyMemory { $script:CatalogChecks++ }
function Set-RegValue { param($TweakId,$Path,$Name,$Value,$Type)
    $normalized=ConvertTo-RegistryPath $Path
    Assert-RegContract -TweakId $TweakId -Path $normalized -Name $Name -Type $Type -Existed $false
    $script:CatalogChecks++
}
function Set-ServiceStartup { param($TweakId,$ServiceName,$StartType)
    Assert-ServiceContract $TweakId $ServiceName
    $script:CatalogChecks++
}
function Invoke-TweakCmd { param($TweakId,$Action,$ApplyParams,$RevertParams)
    Assert-ActionContract $TweakId $Action
    $def=$script:CmdActions[$Action]
    if(-not $def){ throw "Unregistered action: $Action" }
    if($RevertParams -and $def.Validate -and -not (& $def.Validate $RevertParams)){ throw "Invalid undo parameters: $Action" }
    $snapshot=@{SstPath='C:\synthetic-root-certificates.sst'}
    $commands=@(& $def.Build $ApplyParams $snapshot)
    if($RevertParams){ $commands+=& $def.BuildRevert $RevertParams }
    foreach($command in $commands){
        $errors=$null
        [System.Management.Automation.Language.Parser]::ParseInput($command,[ref]$null,[ref]$errors) | Out-Null
        if($errors){ throw "Invalid generated command: $Action : $($errors[0].Message)" }
    }
    $script:CatalogChecks++
}
# Load contracts before Test-Path is shadowed for synthetic device discovery.
$script:JournalContracts=$null
$json=Microsoft.PowerShell.Management\Get-Content "$root\Engine\Contracts.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$script:JournalContracts=@{}
foreach($prop in $json.Tweaks.PSObject.Properties){ $script:JournalContracts[$prop.Name]=$prop.Value }
foreach($tweak in $script:Catalog){
    try {
        $script:CatalogChecks=0
        & $tweak.Apply $tweak.Id | Out-Null
        if($script:CatalogChecks -eq 0 -and -not $tweak.Informational){ throw 'No mutation captured for synthetic supported hardware' }
        Write-Host "[OK] $($tweak.Id): $script:CatalogChecks operations"
    } catch { $fail++; Write-Host "[FAIL] $($tweak.Id): $($_.Exception.Message)" }
}
Write-Host "Catalog: $($script:Catalog.Count) evaluated, $fail failed (simulation; no optimizations applied)"
if($fail -gt 0){ exit 1 }
