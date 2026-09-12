<#
  ISOMETRIA Tuner - Core Engine
  -----------------------------
  Funciones base: elevacion, logging, punto de restauracion, backup de registro
  y el JOURNAL DE REVERSION UNIVERSAL.

  Filosofia: NINGUN cambio se aplica sin antes guardar el valor anterior en el
  journal (Journal.json). Asi "Revertir" funciona siempre, aunque cierres el
  programa o reinicies. Esto es lo que diferencia esta herramienta de Hone/Optimizer.
#>

# ----------------------------------------------------------------------------
#  Rutas
# ----------------------------------------------------------------------------
if ($script:IsConsolidated) {
    $script:Root      = [System.AppDomain]::CurrentDomain.BaseDirectory.TrimEnd('\')
    $script:EngineDir = $script:Root
} else {
    $script:Root      = Split-Path -Parent $PSScriptRoot
    $script:EngineDir = $PSScriptRoot
}
$script:LogDir    = Join-Path $script:Root 'Logs'
$script:BackupDir = Join-Path $script:Root 'Backups'
$script:ProfDir   = Join-Path $script:Root 'Profiles'
$script:Journal   = Join-Path $script:Root 'Journal.json'

foreach ($d in @($script:LogDir, $script:BackupDir, $script:ProfDir)) {
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
}

# ----------------------------------------------------------------------------
#  Internacionalizacion (i18n)
# ----------------------------------------------------------------------------
$langConf = Join-Path $script:Root 'Engine\Lang.txt'
if (Test-Path $langConf) { $script:Lang = (Get-Content $langConf).Trim() } else { $script:Lang = 'EN' }

$localesPath = Join-Path $script:Root 'Engine\Locales.json'
if (Test-Path $localesPath) {
    $script:Locales = Get-Content -Raw $localesPath -Encoding UTF8 | ConvertFrom-Json
} elseif ($script:EmbeddedLocalesJson) {
    $script:Locales = $script:EmbeddedLocalesJson | ConvertFrom-Json
} else {
    $script:Locales = @{}
}

function Set-Language([string]$Lang) {
    if ($Lang -in @('ES','EN')) { 
        $script:Lang = $Lang
        Set-Content $langConf -Value $Lang -Encoding ASCII 
    }
}

function Get-Locale([string]$Key) {
    if ($script:Locales.$($script:Lang) -and $script:Locales.$($script:Lang).$Key) {
        return $script:Locales.$($script:Lang).$Key
    }
    return $Key
}

# ----------------------------------------------------------------------------
#  Logging
# ----------------------------------------------------------------------------
$script:LogFile = Join-Path $script:LogDir ("session_{0}.log" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
$script:HistoryFile = Join-Path $script:LogDir 'history.jsonl'

function Write-Log {
    param([string]$Message, [ValidateSet('INFO','WARN','ERROR','OK')][string]$Level = 'INFO')
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Message
    Add-Content -Path $script:LogFile -Value $line -Encoding UTF8
    $color = @{ INFO='Gray'; WARN='Yellow'; ERROR='Red'; OK='Green' }[$Level]
    Write-Host $line -ForegroundColor $color
}

function Add-HistoryEntry {
    param(
        [string]$Action,
        [string]$Result = 'OK',
        [string]$Detail = '',
        [int]$DurationMs = -1
    )
    try {
        $entry = [ordered]@{
            Timestamp = (Get-Date).ToString('s')
            Action = $Action
            Result = $Result
            Detail = $Detail
            DurationMs = $DurationMs
            LogFile = $script:LogFile
        }
        $line = $entry | ConvertTo-Json -Compress -Depth 4
        Add-Content -Path $script:HistoryFile -Value $line -Encoding UTF8
    } catch {
        Write-Log "No se pudo escribir historial: $($_.Exception.Message)" 'WARN'
    }
}

function Get-HistoryEntries {
    param([int]$Last = 80)
    if (-not (Test-Path $script:HistoryFile)) { return @() }
    $raw = Get-Content -Path $script:HistoryFile -Tail $Last -ErrorAction SilentlyContinue
    $items = foreach ($line in $raw) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        try { $line | ConvertFrom-Json } catch { }
    }
    return @($items)
}

# ----------------------------------------------------------------------------
#  Elevacion (admin)
# ----------------------------------------------------------------------------
function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Assert-Admin {
    if (-not (Test-Admin)) {
        Write-Log 'Se requieren permisos de administrador. Relanzando...' 'WARN'
        $psi = New-Object System.Diagnostics.ProcessStartInfo 'powershell'
        $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.ScriptName)`""
        $psi.Verb = 'runas'
        try { [System.Diagnostics.Process]::Start($psi) | Out-Null } catch {}
        exit
    }
}

# ----------------------------------------------------------------------------
#  Punto de restauracion del sistema
# ----------------------------------------------------------------------------
function New-RestorePointSafe {
    param([string]$Description = 'ISOMETRIA Tuner')
    try {
        # System Restore suele estar limitado a 1 punto cada 24h; saltamos ese limite.
        $key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
        New-Item -Path $key -Force -ErrorAction SilentlyContinue | Out-Null
        New-ItemProperty -Path $key -Name 'SystemRestorePointCreationFrequency' -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
        Checkpoint-Computer -Description $Description -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        Write-Log "Punto de restauracion creado: $Description" 'OK'
        return $true
    } catch {
        Write-Log "No se pudo crear punto de restauracion: $($_.Exception.Message)" 'WARN'
        return $false
    }
}

# ----------------------------------------------------------------------------
#  Backup completo de las ramas de registro que tocamos
# ----------------------------------------------------------------------------
function Backup-RegistryHives {
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $dir = Join-Path $script:BackupDir "reg_$stamp"
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $hives = @{
        'HKLM-System'    = 'HKLM\SYSTEM\CurrentControlSet\Control'
        'HKLM-Multimedia'= 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia'
        'HKCU-Mouse'     = 'HKCU\Control Panel\Mouse'
        'HKCU-Desktop'   = 'HKCU\Control Panel\Desktop'
    }
    foreach ($name in $hives.Keys) {
        $file = Join-Path $dir "$name.reg"
        reg export $hives[$name] "$file" /y *> $null
    }
    Write-Log "Backup de registro en: $dir" 'OK'
    return $dir
}

# ----------------------------------------------------------------------------
#  JOURNAL DE REVERSION
# ----------------------------------------------------------------------------
# Formato JSON-Lines: un objeto JSON compacto por linea. Evita el bug de
# PS 5.1 (@(ConvertFrom-Json) colapsa arrays de objetos en uno solo con
# propiedades-array) y es append-only / a prueba de fallos.
function Get-Journal {
    if (-not (Test-Path $script:Journal)) { return @() }
    $entries = New-Object System.Collections.ArrayList
    foreach ($line in [System.IO.File]::ReadAllLines($script:Journal)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        try { [void]$entries.Add(($line | ConvertFrom-Json)) } catch {}
    }
    return $entries.ToArray()
}

function Save-Journal {
    param($Entries)
    $lines = foreach ($e in @($Entries)) { $e | ConvertTo-Json -Depth 6 -Compress }
    Set-Content -Path $script:Journal -Value $lines -Encoding UTF8
}

function Add-JournalEntry {
    param([hashtable]$Entry)
    $Entry['Timestamp'] = (Get-Date).ToString('o')
    $line = [pscustomobject]$Entry | ConvertTo-Json -Depth 6 -Compress
    Add-Content -Path $script:Journal -Value $line -Encoding UTF8
}

# Evita entradas duplicadas al re-aplicar un tweak: la primera entrada (el
# estado ORIGINAL del sistema) es la que debe sobrevivir para que la
# reversion restaure el valor verdadero y el journal no se infle.
function Test-JournalEntryExists {
    param([scriptblock]$Match)
    return (@(Get-Journal | Where-Object $Match).Count -gt 0)
}

# ----------------------------------------------------------------------------
#  Helpers de registro con journaling automatico
# ----------------------------------------------------------------------------
function Get-RegValue {
    param([string]$Path, [string]$Name)
    try { return (Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop).$Name }
    catch { return $null }
}

function Set-RegValue {
    <#
      Escribe un valor de registro guardando antes el estado previo en el journal.
      Soporta DWord, QWord, String, ExpandString, Binary, MultiString.
    #>
    param(
        [string]$TweakId,
        [string]$Path,
        [string]$Name,
        $Value,
        [ValidateSet('DWord','QWord','String','ExpandString','Binary','MultiString')]
        [string]$Type = 'DWord'
    )
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }

    $existed = $null -ne (Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue)
    $old = if ($existed) { (Get-ItemProperty -Path $Path -Name $Name).$Name } else { $null }
    # Guardar el tipo REAL del valor previo (no el del nuevo): si el original
    # era String y el tweak escribe DWord, la reversion debe recrear String.
    $oldType = $Type
    if ($existed) {
        try {
            $kind = (Get-Item -Path $Path).GetValueKind($Name).ToString()
            if ($kind -notin @('Unknown','None')) { $oldType = $kind }
        } catch {}
    }

    if (-not (Test-JournalEntryExists { $_.TweakId -eq $TweakId -and $_.Kind -eq 'reg' -and $_.Path -eq $Path -and $_.Name -eq $Name })) {
        Add-JournalEntry @{
            TweakId  = $TweakId
            Kind     = 'reg'
            Path     = $Path
            Name     = $Name
            OldValue = $old
            OldType  = $oldType
            Existed  = $existed
            NewValue = $Value      # permite el health check: detectar si algo lo sobrescribio
        }
    }
    New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
    Write-Log "reg set [$TweakId] $Path\$Name = $Value" 'INFO'
}

# ----------------------------------------------------------------------------
#  Helpers de servicios con journaling
# ----------------------------------------------------------------------------
function Set-ServiceStartup {
    param(
        [string]$TweakId,
        [string]$ServiceName,
        [ValidateSet('Automatic','Manual','Disabled')][string]$StartType
    )
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if (-not $svc) { Write-Log "Servicio no existe: $ServiceName (omitido)" 'WARN'; return }
    $cfg = Get-CimInstance Win32_Service -Filter "Name='$ServiceName'" -ErrorAction SilentlyContinue
    $oldStart = if ($cfg) { $cfg.StartMode } else { 'Unknown' }

    if (-not (Test-JournalEntryExists { $_.TweakId -eq $TweakId -and $_.Kind -eq 'service' -and $_.Name -eq $ServiceName })) {
        Add-JournalEntry @{
            TweakId   = $TweakId
            Kind      = 'service'
            Name      = $ServiceName
            OldValue  = $oldStart
            Existed   = $true
            NewValue  = $StartType
        }
    }
    try {
        Set-Service -Name $ServiceName -StartupType $StartType -ErrorAction Stop
        if ($StartType -eq 'Disabled') { Stop-Service -Name $ServiceName -Force -ErrorAction SilentlyContinue }
        Write-Log "service [$TweakId] $ServiceName -> $StartType" 'INFO'
    } catch { Write-Log "No se pudo cambiar ${ServiceName}: $($_.Exception.Message)" 'WARN' }
}

# ----------------------------------------------------------------------------
#  Revertir un tweak por su Id (usa el journal)
# ----------------------------------------------------------------------------
function Restore-Tweak {
    param([string]$TweakId)
    $j = @(Get-Journal)
    $mine = @($j | Where-Object { $_.TweakId -eq $TweakId })
    if ($mine.Count -eq 0) { Write-Log "Nada que revertir para $TweakId" 'WARN'; return }

    # Revertir en orden inverso
    [array]::Reverse($mine)
    foreach ($e in $mine) {
        switch ($e.Kind) {
            'reg' {
                try {
                    if ($e.Existed) {
                        New-ItemProperty -Path $e.Path -Name $e.Name -Value $e.OldValue -PropertyType $e.OldType -Force | Out-Null
                    } else {
                        Remove-ItemProperty -Path $e.Path -Name $e.Name -ErrorAction SilentlyContinue
                    }
                    Write-Log "revert reg $($e.Path)\$($e.Name)" 'OK'
                } catch { Write-Log "Error revert reg $($e.Name): $($_.Exception.Message)" 'ERROR' }
            }
            'service' {
                try {
                    $map = @{ Auto='Automatic'; Manual='Manual'; Disabled='Disabled' }
                    $st  = if ($map.ContainsKey($e.OldValue)) { $map[$e.OldValue] } else { $e.OldValue }
                    Set-Service -Name $e.Name -StartupType $st -ErrorAction SilentlyContinue
                    Write-Log "revert service $($e.Name) -> $st" 'OK'
                } catch { Write-Log "Error revert service $($e.Name)" 'ERROR' }
            }
            'cmd' {
                if ($e.RevertCmd) {
                    try { Invoke-Expression $e.RevertCmd; Write-Log "revert cmd: $($e.RevertCmd)" 'OK' }
                    catch { Write-Log "Error revert cmd: $($_.Exception.Message)" 'ERROR' }
                }
            }
        }
    }
    # Quitar las entradas revertidas del journal
    $remaining = @($j | Where-Object { $_.TweakId -ne $TweakId })
    Save-Journal $remaining
    Write-Log "Tweak revertido: $TweakId" 'OK'
}

function Test-TweakApplied {
    param([string]$TweakId)
    $j = @(Get-Journal)
    return (@($j | Where-Object { $_.TweakId -eq $TweakId }).Count -gt 0)
}

# ----------------------------------------------------------------------------
#  HEALTH CHECK: detectar tweaks sobrescritos por Windows Update u otra tool
# ----------------------------------------------------------------------------
# Compara el NewValue guardado en el journal con el estado ACTUAL del sistema.
# Solo evalua entradas que tienen NewValue (las creadas a partir de v2.1);
# las antiguas se ignoran (no se puede saber que valor escribio el tweak).
function Get-TweakDrift {
    $j = @(Get-Journal)
    if ($j.Count -eq 0) { return @() }
    $svcModes = $null
    $drift = @{}
    foreach ($e in $j) {
        if ($null -eq $e.NewValue) { continue }
        if ($drift.ContainsKey($e.TweakId)) { continue }
        switch ($e.Kind) {
            'reg' {
                $cur = Get-RegValue $e.Path $e.Name
                $curS = if ($cur -is [System.Array]) { $cur -join ' ' } else { "$cur" }
                $newS = if ($e.NewValue -is [System.Array]) { $e.NewValue -join ' ' } else { "$($e.NewValue)" }
                if ($curS -ne $newS) { $drift[$e.TweakId] = $true }
            }
            'service' {
                if ($null -eq $svcModes) {
                    $svcModes = @{}
                    foreach ($s in (Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)) { $svcModes[$s.Name] = $s.StartMode }
                }
                if ($svcModes.ContainsKey($e.Name)) {
                    # Win32_Service.StartMode reporta 'Auto', no 'Automatic'
                    $expected = if ($e.NewValue -eq 'Automatic') { 'Auto' } else { $e.NewValue }
                    if ($svcModes[$e.Name] -ne $expected) { $drift[$e.TweakId] = $true }
                }
            }
        }
    }
    return @($drift.Keys)
}

# ----------------------------------------------------------------------------
#  Helper para comandos arbitrarios (bcdedit, powercfg, nvidia) con revert manual
# ----------------------------------------------------------------------------
function Invoke-TweakCmd {
    param(
        [string]$TweakId,
        [string]$ApplyCmd,
        [string]$RevertCmd
    )
    # Ejecutar PRIMERO: si el comando falla no se journaliza, para que el
    # toggle no aparezca como "aplicado" en el proximo arranque.
    try {
        Invoke-Expression $ApplyCmd
        Write-Log "cmd [$TweakId]: $ApplyCmd" 'INFO'
    } catch {
        Write-Log "Error cmd [$TweakId]: $($_.Exception.Message)" 'ERROR'
        return
    }
    if (-not (Test-JournalEntryExists { $_.TweakId -eq $TweakId -and $_.Kind -eq 'cmd' -and $_.RevertCmd -eq $RevertCmd })) {
        Add-JournalEntry @{ TweakId = $TweakId; Kind = 'cmd'; RevertCmd = $RevertCmd }
    }
}

# ----------------------------------------------------------------------------
#  Deteccion de hardware
# ----------------------------------------------------------------------------
function Get-HardwareInfo {
    $gpu = (Get-CimInstance Win32_VideoController | Where-Object { $_.Name -notmatch 'Basic|Remote|Meta' }).Name
    $chassis = (Get-CimInstance Win32_SystemEnclosure -ErrorAction SilentlyContinue).ChassisTypes
    $isLaptopChassis = $chassis -in @(8, 9, 10, 11, 12, 14, 30, 31, 32)
    $isLaptopBattery = $null -ne (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
    $activeNic = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object Status -eq 'Up' | Select-Object -First 1
    
    [pscustomobject]@{
        CPU      = (Get-CimInstance Win32_Processor).Name.Trim()
        IsAMD    = ((Get-CimInstance Win32_Processor).Name -match 'AMD|Ryzen')
        IsIntel  = ((Get-CimInstance Win32_Processor).Name -match 'Intel')
        GPUs     = @($gpu)
        HasNvidia= ($gpu -match 'NVIDIA').Count -gt 0
        HasAMDGpu= ($gpu -match 'Radeon|AMD').Count -gt 0
        RamGB    = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory/1GB)
        IsLaptop = ($isLaptopChassis -or $isLaptopBattery)
        ActiveNIC= if ($activeNic) { $activeNic.InterfaceDescription } else { 'Desconocido' }
        IsWifi   = if ($activeNic) { $activeNic.InterfaceDescription -match 'Wireless|Wi-Fi|802.11' } else { $false }
        Build    = (Get-CimInstance Win32_OperatingSystem).BuildNumber
        OS       = (Get-CimInstance Win32_OperatingSystem).Caption
    }
}

# ============================================================
#  TAREAS EN SEGUNDO PLANO (runspaces, no bloquean la GUI)
# ============================================================
# Patron: la GUI crea un hashtable sincronizado ($store), lanza la tarea con
# Start-BackgroundTask y un DispatcherTimer lee $store sin tocar hilos.
$script:BgTasks = @()

function Start-BackgroundTask {
    param([scriptblock]$Script, $Store)
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'MTA'
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript($Script).AddArgument($Store)
    $handle = $ps.BeginInvoke()
    # Guardar referencias para que el GC no mate la tarea
    $script:BgTasks += ,@{ PS = $ps; Runspace = $rs; Handle = $handle }
}

# Monitor de ping: bucle infinito controlado por $store.Run.
# Escribe $store.Ping (ms, -1 = sin respuesta), $store.Jit (jitter medio de las
# ultimas 10 muestras) y $store.Loss (% de fallos de las ultimas 20).
$script:PingMonitorScript = {
    param($store)
    $pinger = New-Object System.Net.NetworkInformation.Ping
    $hist  = New-Object System.Collections.Generic.List[int]
    $okWin = New-Object System.Collections.Generic.List[int]
    while ($store.Run) {
        $ok = 0; $rtt = -1
        try {
            $r = $pinger.Send('1.1.1.1', 1500)
            if ($r.Status -eq 'Success') { $rtt = [int]$r.RoundtripTime; $ok = 1 }
        } catch {}
        if ($ok) { $hist.Add($rtt); if ($hist.Count -gt 10) { $hist.RemoveAt(0) } }
        $okWin.Add($ok); if ($okWin.Count -gt 20) { $okWin.RemoveAt(0) }
        $store.Ping = $rtt
        if ($hist.Count -ge 2) {
            $d = 0.0
            for ($i = 1; $i -lt $hist.Count; $i++) { $d += [math]::Abs($hist[$i] - $hist[$i-1]) }
            $store.Jit = [math]::Round($d / ($hist.Count - 1))
        } else { $store.Jit = 0 }
        $fails = 0; foreach ($v in $okWin) { if ($v -eq 0) { $fails++ } }
        $store.Loss = [math]::Round($fails * 100 / $okWin.Count)
        Start-Sleep -Seconds 4
    }
}

# Informe de impacto: 10 pings (avg/jitter/perdida) + latencia DNS del sistema.
# One-shot: deja $store.ImpactResult.
$script:ImpactScript = {
    param($store)
    $pinger = New-Object System.Net.NetworkInformation.Ping
    $rtts = @(); $fail = 0
    for ($i = 0; $i -lt 6; $i++) {
        try {
            $r = $pinger.Send('1.1.1.1', 400)
            if ($r.Status -eq 'Success') { $rtts += [int]$r.RoundtripTime } else { $fail++ }
        } catch { $fail++ }
        Start-Sleep -Milliseconds 80
    }
    $avg = if ($rtts.Count) { [math]::Round(($rtts | Measure-Object -Average).Average, 1) } else { -1 }
    $jit = 0
    if ($rtts.Count -ge 2) {
        $d = @(); for ($i = 1; $i -lt $rtts.Count; $i++) { $d += [math]::Abs($rtts[$i] - $rtts[$i-1]) }
        $jit = [math]::Round(($d | Measure-Object -Average).Average, 1)
    }
    $loss = [math]::Round($fail * 100 / 6)
    $dnsT = @()
    foreach ($d in 'www.google.com','www.cloudflare.com') {
        try {
            $t = Measure-Command { [System.Net.Dns]::GetHostAddresses($d) | Out-Null }
            $dnsT += $t.TotalMilliseconds
        } catch {}
    }
    $dns = if ($dnsT.Count) { [math]::Round(($dnsT | Measure-Object -Average).Average) } else { -1 }
    $store.ImpactResult = @{ Ping = $avg; Jitter = $jit; Loss = $loss; Dns = $dns }
}

# ============================================================
#  TIMER RESOLUTION (NtSetTimerResolution: 0.5 ms, mas alla de timeBeginPeriod)
# ============================================================
if (-not ([System.Management.Automation.PSTypeName]'TimerRes').Type) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class TimerRes {
    [DllImport("ntdll.dll")]
    public static extern int NtQueryTimerResolution(out int Min, out int Max, out int Cur);
    [DllImport("ntdll.dll")]
    public static extern int NtSetTimerResolution(int Desired, bool Set, out int Cur);
}
"@ -ErrorAction SilentlyContinue
}

function Get-TimerResolution {
    $min = 0; $max = 0; $cur = 0
    [TimerRes]::NtQueryTimerResolution([ref]$min, [ref]$max, [ref]$cur) | Out-Null
    return [math]::Round($cur / 10000, 2)
}

function Set-TimerResolutionMax {
    # Enable: pide la resolucion MAXIMA del sistema (tipicamente 5000 = 0.5 ms).
    # Disable: libera la peticion. Al cerrar el proceso se libera sola.
    param([bool]$Enable)
    $min = 0; $max = 0; $cur = 0
    [TimerRes]::NtQueryTimerResolution([ref]$min, [ref]$max, [ref]$cur) | Out-Null
    [TimerRes]::NtSetTimerResolution($max, $Enable, [ref]$cur) | Out-Null
    [TimerRes]::NtQueryTimerResolution([ref]$min, [ref]$max, [ref]$cur) | Out-Null
    return [math]::Round($cur / 10000, 2)
}

if (-not ([System.Management.Automation.PSTypeName]'MemoryManager').Type) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class MemoryManager {
    [DllImport("psapi.dll")]
    public static extern int EmptyWorkingSet(IntPtr hwProc);

    [DllImport("ntdll.dll")]
    public static extern UInt32 NtSetSystemInformation(int InfoClass, IntPtr Info, int Length);

    public static void PurgeStandby() {
        try {
            int command = 4; // MemoryPurgeStandbyList
            IntPtr pCommand = Marshal.AllocHGlobal(sizeof(int));
            Marshal.WriteInt32(pCommand, command);
            NtSetSystemInformation(80, pCommand, sizeof(int));
            Marshal.FreeHGlobal(pCommand);
        } catch {}
    }
}
"@ -ErrorAction SilentlyContinue
}

function Get-RamStats {
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
        $freeGB = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
        $totalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
        $usedGB = [math]::Round($totalGB - $freeGB, 2)
        $pctUsed = [math]::Round(($usedGB / $totalGB) * 100)
        return @{ FreeGB = $freeGB; TotalGB = $totalGB; UsedGB = $usedGB; PctUsed = $pctUsed }
    } catch {
        return @{ FreeGB = 0; TotalGB = 0; UsedGB = 0; PctUsed = 0 }
    }
}

function Clear-StandbyMemory {
    $before = Get-RamStats
    [System.GC]::Collect()
    [System.GC]::WaitForPendingFinalizers()
    try { [MemoryManager]::PurgeStandby() } catch {}
    $myPid = $PID
    $processes = Get-Process -ErrorAction SilentlyContinue
    foreach ($p in $processes) {
        if ($null -ne $p -and $p.Id -gt 4 -and $p.Id -ne $myPid) {
            try {
                [MemoryManager]::EmptyWorkingSet($p.Handle) | Out-Null
            } catch {}
        }
    }
    $after = Get-RamStats
    $freedMB = [math]::Max(0, [math]::Round(($after.FreeGB - $before.FreeGB) * 1024))
    Write-Log "RAM Purge ejecutado. Liberados: ${freedMB} MB (Libre: $($after.FreeGB) GB / Total: $($after.TotalGB) GB)" 'OK'
    return @{ FreedMB = $freedMB; FreeGB = $after.FreeGB; TotalGB = $after.TotalGB; UsedGB = $after.UsedGB; PctUsed = $after.PctUsed }
}

function Test-TimerPrecision {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    for ($i = 0; $i -lt 10; $i++) {
        [System.Threading.Thread]::Sleep(1)
    }
    $sw.Stop()
    return [math]::Round($sw.Elapsed.TotalMilliseconds / 10, 2)
}

# ============================================================
#  MANTENIMIENTO DE LA PROPIA APP (logs y backups antiguos)
# ============================================================
function Invoke-AppMaintenance {
    param([int]$Days = 30)
    $cut = (Get-Date).AddDays(-$Days)
    $bytes = 0; $n = 0
    foreach ($f in (Get-ChildItem $script:LogDir -File -ErrorAction SilentlyContinue)) {
        if ($f.LastWriteTime -lt $cut -and $f.FullName -ne $script:LogFile) {
            $bytes += $f.Length; $n++
            Remove-Item $f.FullName -Force -ErrorAction SilentlyContinue
        }
    }
    foreach ($d in (Get-ChildItem $script:BackupDir -Directory -ErrorAction SilentlyContinue)) {
        if ($d.LastWriteTime -lt $cut) {
            $sz = (Get-ChildItem $d.FullName -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
            if ($sz) { $bytes += $sz }
            $n++
            Remove-Item $d.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    Write-Log "Mantenimiento: $n elementos antiguos eliminados" 'OK'
    return @{ Items = $n; Bytes = $bytes }
}

# Benchmark DNS: mide latencia media de resolucion contra Cloudflare/Google/Quad9
# y el DNS actual del sistema. Escribe $store.DnsResult (array de hashtables).
$script:DnsBenchmarkScript = {
    param($store)
    $domains = @('www.google.com','www.youtube.com','www.microsoft.com')
    $servers = @(
        @{ Name='Cloudflare'; IP='1.1.1.1' }
        @{ Name='Google';     IP='8.8.8.8' }
        @{ Name='Quad9';      IP='9.9.9.9' }
        @{ Name='__current';  IP='' }
    )
    $out = @()
    foreach ($s in $servers) {
        $times = @()
        foreach ($d in $domains) {
            try {
                $t = Measure-Command {
                    if ($s.IP) { Resolve-DnsName -Name $d -Server $s.IP -Type A -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction Stop | Out-Null }
                    else       { Resolve-DnsName -Name $d -Type A -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction Stop | Out-Null }
                }
                $times += $t.TotalMilliseconds
            } catch {}
        }
        $ms = if ($times.Count) { [math]::Round(($times | Measure-Object -Average).Average) } else { -1 }
        $out += ,@{ Name = $s.Name; IP = $s.IP; Ms = $ms }
    }
    $store.DnsResult = $out
}

# ============================================================
#  LIMPIADOR (CLEANER MODULE)
# ============================================================

function Get-CleanerPaths {
    return @{
        'win-temp'     = @("$env:TEMP\*", "$env:WINDIR\Temp\*")
        'win-prefetch' = @("$env:WINDIR\Prefetch\*")
        'chrome-cache' = @("$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache\Cache_Data\*")
        'firefox-cache'= @("$env:LOCALAPPDATA\Mozilla\Firefox\Profiles\*\cache2\*")
        'edge-cache'   = @("$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache\Cache_Data\*")
        'brave-cache'  = @("$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\User Data\Default\Cache\Cache_Data\*")
    }
}

function Get-CleanerAnalysis([string[]]$Items) {
    $paths = Get-CleanerPaths
    $totalBytes = 0
    foreach ($item in $Items) {
        if ($item -eq 'win-recycle') {
            continue
        }
        if ($paths.ContainsKey($item)) {
            foreach ($p in $paths[$item]) {
                $resolved = $ExecutionContext.InvokeCommand.ExpandString($p)
                $dir = Split-Path $resolved
                if (Test-Path $dir) {
                    $files = Get-ChildItem -Path $resolved -Recurse -File -ErrorAction SilentlyContinue
                    if ($null -ne $files) {
                        $size = ($files | Measure-Object -Property Length -Sum).Sum
                        if ($size) { $totalBytes += $size }
                    }
                }
            }
        }
    }
    return $totalBytes
}

function Invoke-Cleaner([string[]]$Items) {
    $paths = Get-CleanerPaths
    foreach ($item in $Items) {
        if ($item -eq 'win-recycle') {
            Clear-RecycleBin -Force -ErrorAction SilentlyContinue
            continue
        }
        if ($paths.ContainsKey($item)) {
            foreach ($p in $paths[$item]) {
                $resolved = $ExecutionContext.InvokeCommand.ExpandString($p)
                $dir = Split-Path $resolved
                if (Test-Path $dir) {
                    $files = Get-ChildItem -Path $resolved -Recurse -Force -ErrorAction SilentlyContinue
                    if ($null -ne $files) {
                        foreach ($f in $files) {
                            Remove-Item -Path $f.FullName -Recurse -Force -ErrorAction SilentlyContinue
                        }
                    }
                }
            }
        }
    }
    return $true
}
