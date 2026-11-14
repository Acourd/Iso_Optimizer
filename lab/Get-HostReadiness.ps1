[CmdletBinding()]
param([string]$OutPath='')
$ErrorActionPreference='Stop'
$errors=@();$os=$null;$computer=$null
try {$os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop | Select-Object Caption,Version,BuildNumber}catch{$errors+=$_.Exception.Message}
try {$computer=Get-CimInstance Win32_ComputerSystem -ErrorAction Stop | Select-Object Manufacturer,Model,HypervisorPresent}catch{$errors+=$_.Exception.Message}
$available=@{};foreach($name in @('Get-VM','Checkpoint-VM','Get-VMSnapshot','Restore-VMSnapshot')){$available[$name]=[bool](Get-Command $name -ErrorAction SilentlyContinue)}
$vms=@()
if($available['Get-VM']){try{$vms=@(Get-VM -ErrorAction Stop | Select-Object Name,Id,State)}catch{$errors+=$_.Exception.Message}}
$report=[pscustomobject]@{CheckedUtc=[datetime]::UtcNow.ToString('o');OS=$os;Machine=$computer;Commands=$available;WindowsSandboxPresent=(Test-Path -LiteralPath (Join-Path $env:WINDIR 'System32\WindowsSandbox.exe'));VMs=$vms;Status=$(if($available.Values -contains $false -or $vms.Count -eq 0){'Blocked-NoControllableGuest'}else{'VMSelectionRequired'});RealVMCasesExecuted=0;Errors=$errors}
if($OutPath){$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $OutPath -Encoding UTF8}
$report
