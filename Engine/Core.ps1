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
if ($script:RuntimeRoot) {
    $script:Root = [IO.Path]::GetFullPath($script:RuntimeRoot).TrimEnd('\')
    $script:EngineDir = if($script:IsConsolidated){$script:Root}else{Join-Path $script:Root 'Engine'}
} elseif ($script:IsConsolidated) {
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
$script:JournalLockTimeoutMs = 10000

foreach ($d in @($script:LogDir, $script:BackupDir, $script:ProfDir)) {
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
}

# ----------------------------------------------------------------------------
#  Internacionalizacion (i18n)
# ----------------------------------------------------------------------------
# En modo consolidado (EXE) Engine\ no existe: la config vive junto al exe.
$langConf = Join-Path $script:EngineDir 'Lang.txt'
if (-not (Test-Path $langConf)) {
    $langAlt = Join-Path $script:Root 'Engine\Lang.txt'
    if (Test-Path $langAlt) { $langConf = $langAlt }
}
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
        try {
            $dir = Split-Path $langConf -Parent
            if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            Set-Content -Path $langConf -Value $Lang -Encoding ASCII -ErrorAction Stop
        } catch {
            Write-Log "No se pudo guardar el idioma: $($_.Exception.Message)" 'WARN'
        }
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
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
        $before = @(Get-ComputerRestorePoint -ErrorAction Stop | ForEach-Object SequenceNumber)
        Checkpoint-Computer -Description $Description -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop -WarningAction Stop
        $created = @(Get-ComputerRestorePoint -ErrorAction Stop | Where-Object { $_.SequenceNumber -notin $before -and $_.Description -eq $Description })
        if ($created.Count -eq 0) { throw 'Windows no creo un punto de restauracion nuevo (limite de frecuencia o proteccion desactivada).' }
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
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $file) -or (Get-Item -LiteralPath $file).Length -eq 0) { throw "Backup incompleto: no se pudo exportar $($hives[$name])" }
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
#
# SEGURIDAD: el journal es un dato NO CONFIABLE (puede venir de un ZIP
# importado). Por eso cada entrada se valida contra un esquema estricto y la
# lista de tweaks conocidos. Restore-Tweak NUNCA ejecuta texto del journal:
# las entradas 'cmd' guardan { Action; Params } de un registro allowlist.

# Ids que no viven en el catalogo visible (utilidades de la UI) pero que si
# pueden journalizarse de forma segura.
$script:ExtraTweakIds = @('util-dns-benchmark', 'util-network-rescue', 'util-game-session', 'util-game-config')

function Get-KnownTweakIds {
    if ($null -ne $script:KnownTweakIds) { return $script:KnownTweakIds }
    $map = @{}
    foreach ($id in $script:ExtraTweakIds) { $map[[string]$id] = $true }
    if ($script:Catalog) {
        foreach ($t in @($script:Catalog)) { if ($t.Id) { $map[[string]$t.Id] = $true } }
    }
    $script:KnownTweakIds = $map
    return $map
}

function Test-SafeRegistryPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    if ($Path.Length -gt 512) { return $false }
    $prefixes = @(
        'HKLM:\SYSTEM\CurrentControlSet\',
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\',
        'HKLM:\SOFTWARE\Microsoft\Windows\Dwm',
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows\',
        'HKCU:\Control Panel\',
        'HKCU:\System\GameConfigStore',
        'HKCU:\SOFTWARE\Microsoft\GameBar',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Search',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications',
        'HKCU:\Software\Policies\Microsoft\Windows\Explorer'
    )
    foreach ($p in $prefixes) { if ($Path -like "$p*") { return $true } }
    return $false
}

function Test-SafeServiceName {
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $false }
    $safe = @('XboxGipSvc','XblAuthManager','XblGameSave','XboxNetApiSvc','w32time','DiagTrack','SysMain','WSearch','edgeupdate','edgeupdatem')
    return ($safe -contains $Name)
}

# ----------------------------------------------------------------------------
#  CONTRATOS POR TWEAK (Engine\Contracts.json)
# ----------------------------------------------------------------------------
# Generados desde el AST del catalogo (tools\New-JournalContracts.ps1) y
# verificados en validate.ps1. El journal solo acepta (ruta, nombre, servicio
# o accion) que el tweak declara; una entrada importada no puede escribir en
# rutas ajenas (p.ej. claves Run) ni usar acciones de otro tweak.
function Get-JournalContracts {
    if ($null -ne $script:JournalContracts) { return $script:JournalContracts }
    $json = $null
    $p = Join-Path $script:EngineDir 'Contracts.json'
    if (Test-Path $p) { $json = Get-Content -Raw $p -Encoding UTF8 }
    elseif ($script:EmbeddedContractsJson) { $json = $script:EmbeddedContractsJson }
    $map = @{}
    if ($json) {
        try {
            $obj = $json | ConvertFrom-Json
            foreach ($prop in $obj.Tweaks.PSObject.Properties) {
                $t = $prop.Value
                $map[$prop.Name] = [pscustomobject]@{
                    Reg     = @($t.Reg | ForEach-Object { [pscustomobject]@{ Path = "$($_.Path)"; Name = "$($_.Name)"; Type = "$($_.Type)" } })
                    Service = @($t.Service | ForEach-Object { "$_" })
                    Action  = @($t.Action | ForEach-Object { "$_" })
                }
            }
        } catch {
            Write-Log "Contracts.json invalido: $($_.Exception.Message)" 'ERROR'
        }
    }
    # Hook de tests: contratos adicionales (se suman a los reales).
    if ($null -ne $script:TestContracts) {
        foreach ($k in $script:TestContracts.Keys) { $map[$k] = $script:TestContracts[$k] }
    }
    $script:JournalContracts = $map
    return $map
}

function Test-RegContract {
    param([string]$TweakId, [string]$Path, [string]$Name, [string]$Type, [bool]$Existed)
    $c = (Get-JournalContracts)["$TweakId"]
    if (-not $c) { return $false }
    $match = $null
    foreach ($r in @($c.Reg)) {
        if ("$Name" -ne "$($r.Name)") { continue }
        if ("$Path" -like "$($r.Path)") { $match = $r; break }
    }
    if (-not $match) { return $false }
    # Si el valor no existia, Set-RegValue guarda el tipo escrito: debe coincidir.
    if (-not $Existed -and $match.Type -and "$($match.Type)" -ne "$Type") { return $false }
    return $true
}

# Contrato con comodines: objetivo dinamico (dispositivos, interfaces, IFEO).
function Test-WildcardContractPath {
    param([string]$TweakId, [string]$Kind, [string]$Path)
    $c = (Get-JournalContracts)["$TweakId"]
    if (-not $c) { return $false }
    if ("$Kind" -ne 'reg') { return $false }
    foreach ($r in @($c.Reg)) {
        if (("$($r.Path)" -like '*`**') -and ("$Path" -like "$($r.Path)")) { return $true }
    }
    return $false
}

# ----------------------------------------------------------------------------
#  ASSERT DE CONTRATO EN MUTACION
# ----------------------------------------------------------------------------
# No basta con validar al importar/leer: cada API de mutacion comprueba el
# contrato exacto del tweak ANTES de tocar el sistema. Si los contratos no
# estan disponibles, se falla en cerrado (no se muta nada).
function Assert-TweakContractLoaded {
    if ((Get-JournalContracts).Count -eq 0) { throw 'Contratos de journal no disponibles: mutacion bloqueada.' }
}
function Assert-RegContract {
    param([string]$TweakId, [string]$Path, [string]$Name, [string]$Type, [bool]$Existed)
    Assert-TweakContractLoaded
    if (-not (Test-RegContract $TweakId $Path $Name $Type $Existed)) {
        throw "El tweak $TweakId no declara la mutacion de registro: $Path\$Name ($Type)"
    }
}
function Assert-ServiceContract {
    param([string]$TweakId, [string]$ServiceName)
    Assert-TweakContractLoaded
    $c = (Get-JournalContracts)["$TweakId"]
    if (-not $c -or @($c.Service) -notcontains "$ServiceName") {
        throw "El tweak $TweakId no declara el servicio: $ServiceName"
    }
}
function Assert-ActionContract {
    param([string]$TweakId, [string]$Action)
    Assert-TweakContractLoaded
    $c = (Get-JournalContracts)["$TweakId"]
    if (-not $c -or @($c.Action) -notcontains "$Action") {
        throw "El tweak $TweakId no declara la accion: $Action"
    }
}

# ----------------------------------------------------------------------------
#  PROVENIENCIA DEL JOURNAL (firma HMAC local)
# ----------------------------------------------------------------------------
# Las entradas se firman con una clave de la maquina (DPAPI CurrentUser, con
# respaldo en Engine\journal.key). Una entrada sin firma valida solo se acepta
# si su contrato es concreto (sin comodines); las rutas dinamicas (Enum\*,
# Interfaces\*, IFEO\*) exigen firma local: un journal importado/manipulado no
# puede abarcar otros dispositivos.
try { Add-Type -AssemblyName System.Security -ErrorAction Stop } catch {}

function ConvertTo-CanonicalValue {
    param($Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [string] -or $Value -is [bool]) { return $Value }
    if ($Value -is [System.Collections.IDictionary]) {
        $h = [ordered]@{}
        foreach ($k in @($Value.Keys | ForEach-Object { "$_" } | Sort-Object)) { $h[$k] = ConvertTo-CanonicalValue $Value[$k] }
        return $h
    }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $h = [ordered]@{}
        foreach ($p in @($Value.PSObject.Properties | Sort-Object Name)) { $h[$p.Name] = ConvertTo-CanonicalValue $p.Value }
        return $h
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        return @(foreach ($v in $Value) { ConvertTo-CanonicalValue $v })
    }
    return $Value.ToString([System.Globalization.CultureInfo]::InvariantCulture)
}

function Get-JournalEntryPayload {
    param($Entry)
    $map = [ordered]@{}
    foreach ($p in @($Entry.PSObject.Properties | Sort-Object Name)) {
        if ($p.Name -eq 'Sig') { continue }
        $map[$p.Name] = ConvertTo-CanonicalValue $p.Value
    }
    return ($map | ConvertTo-Json -Depth 12 -Compress)
}

function Get-JournalSigningKey {
    if ($null -ne $script:JournalKey) { return $script:JournalKey }
    if ($script:JournalKeyUnavailable) { return $null }
    try {
        $file = Join-Path (Join-Path $env:LOCALAPPDATA 'Isometry') 'journal.key'
        if (Test-Path $file) {
            $prot = [System.IO.File]::ReadAllBytes($file)
            $script:JournalKey = [System.Security.Cryptography.ProtectedData]::Unprotect($prot, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        } else {
            # Nunca generar una clave nueva si ya existe un journal con
            # entradas: invalidaria la recuperacion previa y dejaria entradas
            # invisibles mientras se permiten mutaciones nuevas.
            $journalHasContent = $false
            if (Test-Path $script:Journal) {
                try {
                    $journalHasContent = (@([System.IO.File]::ReadAllLines($script:Journal) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }).Count -gt 0)
                } catch {}
            }
            if ($journalHasContent) {
                throw 'Clave de firma ausente con journal existente: se bloquean nuevas mutaciones para no invalidar la recuperacion previa.'
            }
            $key = New-Object byte[] 32
            $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
            $rng.GetBytes($key); $rng.Dispose()
            $dir = Split-Path $file -Parent
            if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            $prot = [System.Security.Cryptography.ProtectedData]::Protect($key, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
            [System.IO.File]::WriteAllBytes($file, $prot)
            $script:JournalKey = $key
        }
    } catch {
        # Sin clave protegida no hay firma: se falla en cerrado (no se muta y
        # no se aceptan entradas). No existe fallback en texto plano.
        $script:JournalKeyUnavailable = $true
        Write-Log "Firma de journal no disponible (DPAPI): $($_.Exception.Message)" 'ERROR'
    }
    return $script:JournalKey
}

# Identidad de instalacion derivada de la clave: una entrada firmada por otra
# instalacion (u otra clave) se rechaza aunque la firma sea valida.
function Get-JournalInstallId {
    if ($script:JournalInstallId) { return $script:JournalInstallId }
    $key = Get-JournalSigningKey
    if (-not $key) { return '' }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($key)
        $script:JournalInstallId = ([System.BitConverter]::ToString($hash) -replace '-','').Substring(0, 16)
    } finally { $sha.Dispose() }
    return $script:JournalInstallId
}

function Get-JournalEntrySignature {
    param([string]$Payload)
    $key = Get-JournalSigningKey
    if (-not $key) { return $null }
    $hmac = New-Object System.Security.Cryptography.HMACSHA256 -ArgumentList @(,$key)
    try {
        return [Convert]::ToBase64String($hmac.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Payload)))
    } finally { $hmac.Dispose() }
}

function Test-JournalEntrySignature {
    param($Entry)
    $sig = "$($Entry.Sig)"
    if ([string]::IsNullOrWhiteSpace($sig)) { return $false }
    $expected = Get-JournalEntrySignature (Get-JournalEntryPayload $Entry)
    if (-not $expected) { return $false }
    return [string]::Equals($sig, $expected, [System.StringComparison]::Ordinal)
}

# Esquema de una entrada individual del journal. Devuelve $true solo si la
# entrada es estructuralmente valida, apunta a un tweak conocido y encaja con
# el contrato exacto de ese tweak (ruta/nombre/tipo, servicio o accion).
# Las rutas dinamicas (comodines) exigen firma HMAC local: un journal externo
# no puede extender la mutacion a otros dispositivos.
function Test-JournalEntrySchema {
    param($Entry)
    if ($null -eq $Entry) { return $false }
    $id = "$($Entry.TweakId)"
    if ([string]::IsNullOrWhiteSpace($id)) { return $false }
    $known = Get-KnownTweakIds
    if ($known.Count -gt 0 -and -not $known.ContainsKey($id)) { return $false }
    # Anti-replay: identidad + nonce + lapida de consumo (las lapidas mismas
    # no se filtran por consumo).
    if ([string]::IsNullOrWhiteSpace("$($Entry.Id)")) { return $false }
    if ([string]::IsNullOrWhiteSpace("$($Entry.Nonce)")) { return $false }
    $inst = Get-JournalInstallId
    if ($inst -and "$($Entry.Inst)" -ne "$inst") { return $false }
    if ("$($Entry.Kind)" -ne 'consumed' -and (Test-ConsumedEntryId "$($Entry.Id)")) { return $false }
    # AUTENTICACION OBLIGATORIA: toda entrada debe estar firmada por esta
    # maquina (HMAC). Sin firma valida no se acepta ninguna entrada, ni de
    # registro concreto ni de servicio ni de comando.
    if (-not (Test-JournalEntrySignature $Entry)) { return $false }
    switch ("$($Entry.Kind)") {
        'consumed' { return $true }
        'reg' {
            if ("$($Entry.Path)" -like '*`**') { return $false }
            if (-not (Test-SafeRegistryPath "$($Entry.Path)")) { return $false }
            if ("$($Entry.Name)" -notmatch '^[A-Za-z0-9 _\.\-\(\)#]{1,255}$') { return $false }
            $t = "$($Entry.OldType)"
            if ($t -and $t -notin @('DWord','QWord','String','ExpandString','Binary','MultiString')) { return $false }
            $existed = $true
            if ($null -ne $Entry.Existed) { $existed = [bool]$Entry.Existed }
            if (-not (Test-RegContract $id "$($Entry.Path)" "$($Entry.Name)" "$($Entry.OldType)" $existed)) { return $false }
            return $true
        }
        'service' {
            if (-not (Test-SafeServiceName "$($Entry.Name)")) { return $false }
            if ("$($Entry.OldValue)" -notin @('Boot','System','Auto','Automatic','Manual','Disabled','Unknown')) { return $false }
            $c = (Get-JournalContracts)["$id"]
            if (-not $c -or @($c.Service).Count -eq 0 -or @($c.Service) -notcontains "$($Entry.Name)") { return $false }
            return $true
        }
        'cmd' {
            $def = $script:CmdActions["$($Entry.Action)"]
            if (-not $def) { return $false }
            $c = (Get-JournalContracts)["$id"]
            if (-not $c -or @($c.Action).Count -eq 0 -or @($c.Action) -notcontains "$($Entry.Action)") { return $false }
            if ([bool]$Entry.Pending) { return ($null -ne $def.Recover) }
            if ("$($Entry.Reversible)" -eq 'False') { return $true }
            $parms = ConvertTo-ParamTable $Entry.Params
            if ($def.Validate) { return [bool](& $def.Validate $parms) }
            return $true
        }
        'cmd-norevert' { return $false }
        default { return $false }
    }
}

# ----------------------------------------------------------------------------
#  DURABILIDAD DEL JOURNAL: lock exclusivo + escritura atomica + backup
# ----------------------------------------------------------------------------
# Varias instancias (script + EXE) pueden coexistir y un crash puede ocurrir a
# mitad de una escritura: el journal usa un lock entre procesos y reemplazo
# atomico, y conserva un .bak del ultimo estado bueno para recuperarse.
function Enter-JournalLock {
    param([int]$TimeoutMs = 0)
    if ($TimeoutMs -le 0) { $TimeoutMs = [int]$script:JournalLockTimeoutMs }
    if ($script:JournalLockDepth -gt 0) { $script:JournalLockDepth++; return $null }
    $lockPath = "$($script:Journal).lock"
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        try {
            $fs = [System.IO.File]::Open($lockPath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
            $script:JournalLockDepth = 1
            return $fs
        } catch {
            if ($sw.ElapsedMilliseconds -gt $TimeoutMs) { throw "Journal bloqueado por otra instancia (>${TimeoutMs} ms)." }
            Start-Sleep -Milliseconds 120
        }
    }
}

function Exit-JournalLock {
    param($Handle)
    if ($script:JournalLockDepth -gt 1) { $script:JournalLockDepth--; return }
    $script:JournalLockDepth = 0
    if ($Handle) { try { $Handle.Dispose() } catch {} }
}

# ----------------------------------------------------------------------------
#  CONSUMO (anti-replay) DENTRO del journal: tombstones firmados
# ----------------------------------------------------------------------------
# Cuando una entrada se revierte/compensa se escribe una lapida (Kind=
# 'consumed') en el MISMO journal, firmada como cualquier entrada. Reimportar
# la entrada original queda bloqueado por su lapida; no hay estado en un
# archivo aparte que se pueda borrar o inyectar.
function Test-ConsumedEntryId {
    param([string]$Id)
    if ([string]::IsNullOrWhiteSpace($Id)) { return $false }
    $stamp = $null
    if (Test-Path $script:Journal) { $stamp = (Get-Item $script:Journal).LastWriteTimeUtc.Ticks }
    if ($null -eq $script:ConsumedIds -or $script:ConsumedIdsStamp -ne $stamp) {
        $set = @{}
        if (Test-Path $script:Journal) {
            foreach ($line in [System.IO.File]::ReadAllLines($script:Journal)) {
                if ([string]::IsNullOrWhiteSpace($line)) { continue }
                try { $e = $line | ConvertFrom-Json } catch { continue }
                if ("$($e.Kind)" -eq 'consumed' -and $e.Id) { $set["$($e.Id)"] = $true }
            }
        }
        $script:ConsumedIds = $set
        $script:ConsumedIdsStamp = $stamp
    }
    return $script:ConsumedIds.ContainsKey($Id)
}

function Add-JournalTombstone {
    param([string]$Id, [string]$TweakId)
    if ([string]::IsNullOrWhiteSpace($Id)) { return }
    Add-JournalEntry @{ Id = "$Id"; TweakId = "$TweakId"; Kind = 'consumed' } | Out-Null
}

# Lee el estado crudo del journal (activas + lapidas) validando esquema.
function Read-JournalRawEntries {
    $active = New-Object System.Collections.ArrayList
    $tombstones = New-Object System.Collections.ArrayList
    $invalid = 0; $parseErrors = 0
    if (Test-Path $script:Journal) {
        foreach ($line in [System.IO.File]::ReadAllLines($script:Journal)) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $e = $null
            try { $e = $line | ConvertFrom-Json } catch { $invalid++; $parseErrors++; continue }
            if (-not (Test-JournalEntrySchema $e)) { $invalid++; continue }
            if ("$($e.Kind)" -eq 'consumed') { [void]$tombstones.Add($e) } else { [void]$active.Add($e) }
        }
    }
    return @{ Active = $active.ToArray(); Tombstones = $tombstones.ToArray(); Invalid = $invalid; ParseErrors = $parseErrors }
}

# ----------------------------------------------------------------------------
#  HEAD FIRMADO: version + hash del contenido comprometido
# ----------------------------------------------------------------------------
# El journal por si solo no puede detectar que le borren lineas (p.ej. una
# lapida de consumo). El head guarda Rev + Hash del ULTIMO estado comprometido
# y va firmado con la misma clave: cualquier divergencia (borrado, reemplazo o
# corrupcion) se detecta y se sanea desde el .bak; si tampoco cuadra, se falla
# en cerrado y se bloquean mutaciones.
function Get-JournalHeadPath { return "$($script:Journal).head" }

function Get-FileSha256 {
    param([string]$Path)
    if (-not (Test-Path $Path)) { return '' }
    try {
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try {
            $bytes = [System.IO.File]::ReadAllBytes($Path)
            return ([System.BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-','').ToLower()
        } finally { $sha.Dispose() }
    } catch { return '' }
}

function Read-JournalHead {
    $path = Get-JournalHeadPath
    if (-not (Test-Path $path)) { return $null }
    try {
        $json = [System.IO.File]::ReadAllText($path)
        $obj = $json | ConvertFrom-Json
        if (-not $obj.Sig -or -not $obj.Hash) { return $null }
        $expected = Get-JournalEntrySignature (Get-JournalEntryPayload $obj)
        if (-not $expected -or -not [string]::Equals("$($obj.Sig)", $expected, [System.StringComparison]::Ordinal)) { return $null }
        $inst = Get-JournalInstallId
        if ($inst -and "$($obj.Inst)" -ne "$inst") { return $null }
        return $obj
    } catch { return $null }
}

function Write-JournalHead {
    param([int]$Rev, [string]$Hash, [string]$PrevHash)
    $obj = [ordered]@{
        Version  = 1
        Rev      = $Rev
        Hash     = $Hash
        PrevHash = $PrevHash
        Inst     = Get-JournalInstallId
        Timestamp = (Get-Date).ToString('o')
        Nonce    = [guid]::NewGuid().ToString()
    }
    $payload = [pscustomobject]$obj
    $sig = Get-JournalEntrySignature (Get-JournalEntryPayload $payload)
    if (-not $sig) { throw 'No se puede firmar el head del journal (clave no disponible).' }
    $obj['Sig'] = $sig
    $path = Get-JournalHeadPath
    $tmp = "$path.tmp"
    [System.IO.File]::WriteAllText($tmp, ($obj | ConvertTo-Json -Depth 6 -Compress), (New-Object System.Text.UTF8Encoding($false)))
    if (Test-Path $path) {
        try { [System.IO.File]::Replace($tmp, $path, "$path.bak") }
        catch {
            [System.IO.File]::Copy($tmp, $path, $true)
            Remove-Item $tmp -Force -ErrorAction SilentlyContinue
        }
    } else {
        [System.IO.File]::Move($tmp, $path)
    }
}

# Verifica la integridad journal <-> head y sanea desde .bak si el head da fe
# del contenido del backup. Devuelve $true si el estado es confiable.
function Test-JournalIntegrity {
    $head = Read-JournalHead
    $bak = "$($script:Journal).bak"
    if ($null -ne $head) {
        $mainHash = Get-FileSha256 $script:Journal
        if ($mainHash -and $mainHash -eq "$($head.Hash)") { return $true }
        $bakHash = Get-FileSha256 $bak
        if ($bakHash -and $bakHash -eq "$($head.Hash)") {
            # Crash a mitad de escritura o edicion: el bak es el estado firmado.
            [System.IO.File]::Copy($bak, $script:Journal, $true)
            return $true
        }
        Write-Log 'Journal alterado: el contenido no coincide con el head firmado. Mutaciones bloqueadas.' 'ERROR'
        return $false
    }
    # Sin head: solo se admite como migracion si NO hay entradas validas
    # (journals legacy sin firma/nonce). Si hay entradas validas sin head, es
    # manipulacion: se falla en cerrado.
    $state = Read-JournalRawEntries
    if (@($state.Active).Count -gt 0 -or @($state.Tombstones).Count -gt 0) {
        Write-Log 'Journal sin head firmado pero con entradas validas: manipulacion detectada. Mutaciones bloqueadas.' 'ERROR'
        return $false
    }
    try { Write-JournalHead -Rev 1 -Hash (Get-FileSha256 $script:Journal) -PrevHash '' }
    catch {
        Write-Log "No se pudo crear el head del journal: $($_.Exception.Message)" 'ERROR'
        return $false
    }
    return $true
}

# Actualiza el estado comprometido: head primero (hash del contenido) y luego
# copia del contenido a .bak. Se ejecuta SIEMPRE bajo lock.
function Update-JournalCommitState {
    $head = Read-JournalHead
    $prevHash = if ($head) { "$($head.Hash)" } else { '' }
    $prevRev = if ($head) { [int]$head.Rev } else { 0 }
    # Reintento corto ante lecturas concurrentes del antivirus/indexador.
    for ($i = 0; $i -lt 5; $i++) {
        $hash = Get-FileSha256 $script:Journal
        if ($hash) { break }
        Start-Sleep -Milliseconds 100
    }
    Write-JournalHead -Rev ($prevRev + 1) -Hash $hash -PrevHash $prevHash
    if (Test-Path $script:Journal) { [System.IO.File]::Copy($script:Journal, "$($script:Journal).bak", $true) }
}

# Sana el journal desde el .bak si quedo en un estado intermedio o corrupto.
# Se ejecuta SIEMPRE bajo lock.
function Repair-JournalFromBackup {
    $bak = "$($script:Journal).bak"
    if (-not (Test-Path $bak)) { return $false }
    $lines = @()
    foreach ($line in [System.IO.File]::ReadAllLines($bak)) {
        if (-not [string]::IsNullOrWhiteSpace($line)) { $lines += $line }
    }
    if ($lines.Count -eq 0) { return $false }
    $tmp = "$($script:Journal).tmp"
    [System.IO.File]::WriteAllText($tmp, (($lines -join [Environment]::NewLine) + [Environment]::NewLine), (New-Object System.Text.UTF8Encoding($false)))
    if (Test-Path $script:Journal) { [System.IO.File]::Delete($script:Journal) }
    [System.IO.File]::Move($tmp, $script:Journal)
    return $true
}

function Get-Journal {
    $mainExists = Test-Path $script:Journal
    $bakExists = Test-Path "$($script:Journal).bak"
    $headExists = Test-Path (Get-JournalHeadPath)
    if (-not $mainExists -and -not $bakExists -and -not $headExists) { $script:JournalIntegrityFailed = $false; return @() }
    $lock = Enter-JournalLock
    try {
        # Crash entre "main -> bak" y "tmp -> main": sanar desde el backup.
        if (-not (Test-Path $script:Journal) -and (Test-Path "$($script:Journal).bak")) {
            [void](Repair-JournalFromBackup)
        }
        # Verificacion de integridad contra el head firmado (o migracion).
        if (-not (Test-JournalIntegrity)) {
            $script:JournalIntegrityFailed = $true
            return @()
        }
        $script:JournalIntegrityFailed = $false
        $state = Read-JournalRawEntries
        if ($state.ParseErrors -gt 0) {
            if (Repair-JournalFromBackup) {
                Write-Log "Journal corrupto ($($state.ParseErrors) linea(s) ilegible(s)): restaurado desde .bak." 'WARN'
                Update-JournalCommitState
                $state = Read-JournalRawEntries
            }
        }
        if ($state.Invalid -gt 0 -and -not $script:JournalValidationWarned) {
            $script:JournalValidationWarned = $true
            Write-Log "Journal: $($state.Invalid) entrada(s) descartada(s) por validacion de seguridad." 'WARN'
        }
        return $state.Active
    } finally { Exit-JournalLock $lock }
}

function Assert-JournalWritable {
    # Ante un journal alterado (hash/head) no se permite escribir: primero hay
    # que recuperar un estado confiable (.bak) o limpiar el journal.
    [void](Get-Journal)
    if ($script:JournalIntegrityFailed) {
        throw 'Journal alterado (integridad): mutaciones bloqueadas hasta recuperar un estado confiable.'
    }
}

function Save-Journal {
    param($Entries)
    $dir = Split-Path $script:Journal -Parent
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $lock = Enter-JournalLock
    try {
        Assert-JournalWritable
        # Preservar las lapidas vigentes: el consumo vive en el mismo journal.
        $tombstones = New-Object System.Collections.ArrayList
        if (Test-Path $script:Journal) {
            foreach ($line in [System.IO.File]::ReadAllLines($script:Journal)) {
                if ([string]::IsNullOrWhiteSpace($line)) { continue }
                try { $e = $line | ConvertFrom-Json } catch { continue }
                if ("$($e.Kind)" -eq 'consumed' -and (Test-JournalEntrySchema $e)) { [void]$tombstones.Add($e) }
            }
        }
        $valid = @(foreach ($e in @($Entries)) {
            if ("$($e.Kind)" -ne 'consumed' -and (Test-JournalEntrySchema $e)) { $e }
        })
        $all = @($tombstones) + @($valid)
        if ($all.Count -gt 0) {
            $text = (@(foreach ($e in $all) { $e | ConvertTo-Json -Depth 8 -Compress }) -join [Environment]::NewLine) + [Environment]::NewLine
        } else { $text = '' }
        $tmp = "$($script:Journal).tmp"
        $old = "$($script:Journal).old"
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($tmp, $text, $utf8)
        if (Test-Path $script:Journal) {
            if (Test-Path $old) { [System.IO.File]::Delete($old) }
            [System.IO.File]::Move($script:Journal, $old)
        }
        [System.IO.File]::Move($tmp, $script:Journal)
        if (Test-Path $old) { [System.IO.File]::Delete($old) }
        Update-JournalCommitState
    } finally { Exit-JournalLock $lock }
}

function Add-JournalEntry {
    param([hashtable]$Entry)
    if (-not $Entry.ContainsKey('Id')) { $Entry['Id'] = [guid]::NewGuid().ToString() }
    if (-not $Entry.ContainsKey('Nonce')) { $Entry['Nonce'] = [guid]::NewGuid().ToString() }
    if (-not $Entry.ContainsKey('Inst')) { $Entry['Inst'] = Get-JournalInstallId }
    $Entry['Timestamp'] = (Get-Date).ToString('o')
    $sig = Get-JournalEntrySignature (Get-JournalEntryPayload ([pscustomobject]$Entry))
    if (-not $sig) { throw 'No se puede firmar el journal (clave no disponible): mutacion bloqueada.' }
    $Entry['Sig'] = $sig
    $line = [pscustomobject]$Entry | ConvertTo-Json -Depth 8 -Compress
    $dir = Split-Path $script:Journal -Parent
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $lock = Enter-JournalLock
    try {
        Assert-JournalWritable
        [System.IO.File]::AppendAllText($script:Journal, $line + [Environment]::NewLine, (New-Object System.Text.UTF8Encoding($false)))
        Update-JournalCommitState
    } finally { Exit-JournalLock $lock }
    return $Entry['Id']
}

function Remove-JournalEntryById {
    param([string]$Id, [string]$TweakId = '')
    if ([string]::IsNullOrWhiteSpace($Id)) { return }
    $lock = Enter-JournalLock
    try {
        $j = @(Get-Journal)
        $target = @($j | Where-Object { "$($_.Id)" -eq $Id })
        if ($target.Count -eq 0) { return }
        if ([string]::IsNullOrWhiteSpace($TweakId)) { $TweakId = "$($target[0].TweakId)" }
        Save-Journal @($j | Where-Object { "$($_.Id)" -ne $Id })
        Add-JournalTombstone -Id $Id -TweakId $TweakId
    } finally { Exit-JournalLock $lock }
}

# Actualiza una entrada existente (p.ej. pending -> final) y la re-firma.
function Update-JournalEntry {
    param([string]$Id, [hashtable]$Changes)
    if ([string]::IsNullOrWhiteSpace($Id)) { return $false }
    $lock = Enter-JournalLock
    try {
        $j = @(Get-Journal)
        $updated = $false
        $new = foreach ($e in $j) {
            if ("$($e.Id)" -eq $Id) {
                $h = [ordered]@{}
                foreach ($p in $e.PSObject.Properties) { if ($p.Name -ne 'Sig') { $h[$p.Name] = $p.Value } }
                foreach ($k in $Changes.Keys) { $h[$k] = $Changes[$k] }
                $u = [pscustomobject]$h
                $sig = Get-JournalEntrySignature (Get-JournalEntryPayload $u)
                if (-not $sig) { throw 'No se puede firmar la actualizacion del journal.' }
                $u | Add-Member -NotePropertyName Sig -NotePropertyValue $sig -Force
                $updated = $true
                $u
            } else { $e }
        }
        if ($updated) { Save-Journal @($new) }
        return $updated
    } finally { Exit-JournalLock $lock }
}

# Evita entradas duplicadas al re-aplicar un tweak. Los llamadores de mutacion
# ya NO lo usan para deduplicar: cada operacion journaliza su propio estado
# previo (necesario para que el rollback reponga lo cambiado en la llamada).
function Test-JournalEntryExists {
    param([scriptblock]$Match)
    return (@(Get-Journal | Where-Object $Match).Count -gt 0)
}

# Misma identidad que Test-JournalEntryExists pero para una entrada ya
# parseada (se usa al importar, sin tocar el journal real).
function Test-JournalEntryDuplicate {
    param($Entry, $Existing)
    foreach ($e in @($Existing)) {
        if ("$($e.Kind)" -ne "$($Entry.Kind)") { continue }
        if ("$($e.TweakId)" -ne "$($Entry.TweakId)") { continue }
        switch ("$($Entry.Kind)") {
            'reg'     { if ("$($e.Path)" -eq "$($Entry.Path)" -and "$($e.Name)" -eq "$($Entry.Name)") { return $true } }
            'service' { if ("$($e.Name)" -eq "$($Entry.Name)") { return $true } }
            'cmd'     { if ("$($e.Action)" -eq "$($Entry.Action)") { return $true } }
        }
    }
    return $false
}

# Importa un Journal.json externo (p.ej. de un ZIP de configuracion). Solo
# fusiona entradas que pasan el esquema (firma, instalacion, nonce no
# consumido); el resto se rechaza y NUNCA se ejecuta.
function Import-Journal {
    param([string]$Path)
    $res = [pscustomobject]@{ Imported = 0; Rejected = 0; Duplicates = 0 }
    if (-not (Test-Path $Path)) { return $res }
    $fi = Get-Item -LiteralPath $Path
    if ($fi.Length -gt 2097152) {
        Write-Log 'Journal importado rechazado: supera 2 MB.' 'WARN'
        $res.Rejected = -1
        return $res
    }
    $lines = [System.IO.File]::ReadAllLines($Path)
    if ($lines.Count -gt 20000) { $lines = $lines[0..19999] }
    # Read-modify-write bajo el lock: sin el, dos procesos pueden perder
    # entradas al fusionar el mismo journal.
    $lock = Enter-JournalLock
    try {
        $existing = @(Get-Journal)
        $new = New-Object System.Collections.ArrayList
        foreach ($line in $lines) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $e = $null
            try { $e = $line | ConvertFrom-Json } catch { $res.Rejected++; continue }
            if ("$($e.Kind)" -eq 'consumed') { $res.Rejected++; continue }
            if (-not (Test-JournalEntrySchema $e)) { $res.Rejected++; continue }
            if ((Test-JournalEntryDuplicate $e $existing) -or (Test-JournalEntryDuplicate $e $new.ToArray())) { $res.Duplicates++; continue }
            [void]$new.Add($e)
            $res.Imported++
        }
        if ($new.Count -gt 0) { Save-Journal (@($existing) + @($new)) }
    } finally { Exit-JournalLock $lock }
    Write-Log "Journal importado: $($res.Imported) aceptada(s), $($res.Rejected) rechazada(s), $($res.Duplicates) duplicada(s)." 'INFO'
    return $res
}

# ----------------------------------------------------------------------------
#  Helpers de registro con journaling automatico
# ----------------------------------------------------------------------------
function ConvertTo-RegistryPath {
    param([string]$Path)
    $value = $Path -replace '^Microsoft\.PowerShell\.Core\\Registry::', '' -replace '^Registry::', ''
    $value = $value -replace '^HKEY_LOCAL_MACHINE\\', 'HKLM:\' -replace '^HKEY_CURRENT_USER\\', 'HKCU:\'
    if ($value -notmatch '^HK(LM|CU):\\' -or $value -match '(^|\\)\.{1,2}(\\|$)|[\*\?]') { throw "Ruta de registro no permitida: $Path" }
    return $value.TrimEnd('\')
}

function Get-RegValue {
    param([string]$Path, [string]$Name)
    try { return (Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop).$Name }
    catch { return $null }
}

function Test-ValueEqual {
    param($A, $B)
    if ($null -eq $A -or $null -eq $B) { return ($null -eq $A -and $null -eq $B) }
    if ($A -is [System.Array] -or $B -is [System.Array]) {
        if ($A -isnot [System.Array] -or $B -isnot [System.Array] -or $A.Count -ne $B.Count) { return $false }
        for ($i = 0; $i -lt $A.Count; $i++) { if (-not (Test-ValueEqual $A[$i] $B[$i])) { return $false } }
        return $true
    }
    return ("$A" -ceq "$B")
}

function Get-RegistrySnapshot {
    param([string]$Path, [string]$Name)
    if (-not (Test-Path -LiteralPath $Path -ErrorAction Stop)) { return @{ KeyExisted=$false; Existed=$false; Value=$null; Type='String' } }
    $key = Get-Item -LiteralPath $Path -ErrorAction Stop
    $exists = @($key.GetValueNames()) -contains $Name
    $value = $null; $kind = 'String'
    if ($exists) {
        $kind = $key.GetValueKind($Name).ToString()
        if ($kind -notin @('DWord','QWord','String','ExpandString','Binary','MultiString')) { throw "Tipo de registro no recuperable: $kind" }
        $value = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    }
    return @{ KeyExisted=$true; Existed=$exists; Value=$value; Type=$kind }
}

function Restore-RegState {
    <# Compensacion de una mutacion de registro: restaura valor/tipo previos,
       elimina el valor si no existia y borra la clave si la creamos nosotros
       y quedo vacia. Devuelve $true solo si el estado quedo verificado. #>
    param([string]$Path, [string]$Name, [bool]$Existed, $OldValue, [string]$OldType, [bool]$KeyExisted)
    try {
        if ($Existed) {
            $t = "$OldType"
            if ($t -notin @('DWord','QWord','String','ExpandString','Binary','MultiString')) { $t = 'DWord' }
            if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
            New-ItemProperty -Path $Path -Name $Name -Value $OldValue -PropertyType $t -Force -ErrorAction Stop | Out-Null
            $restored = Get-RegistrySnapshot $Path $Name
            if ($restored.Type -ne $t -or -not (Test-ValueEqual $restored.Value $OldValue)) { return $false }
        } else {
            $current = Get-RegistrySnapshot $Path $Name
            if ($current.Existed) { Remove-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop | Out-Null }
            if ((Get-RegistrySnapshot $Path $Name).Existed) { return $false }
        }
        if (-not $KeyExisted -and (Test-Path $Path)) {
            $k = Get-Item -Path $Path -ErrorAction Stop
            if ($k.ValueCount -eq 0 -and $k.SubKeyCount -eq 0) { Remove-Item -Path $Path -Force -ErrorAction Stop }
        }
        return $true
    } catch { return $false }
}

function Set-RegValue {
    <#
      Escribe un valor de registro guardando antes el estado previo en el journal.
      Soporta DWord, QWord, String, ExpandString, Binary, MultiString.

      Orden transaccional:
        1. Comprueba el contrato exacto del tweak (assert).
        2. Journaliza el estado original ANTES de crear/escribir nada.
        3. Crea la clave si falta, escribe y verifica la lectura.
        4. Ante fallo: compensa (restaura valor/clave) y solo retira la entrada
           del journal si la compensacion queda verificada; si no, la conserva.
    #>
    param(
        [string]$TweakId,
        [string]$Path,
        [string]$Name,
        $Value,
        [ValidateSet('DWord','QWord','String','ExpandString','Binary','MultiString')]
        [string]$Type = 'DWord'
    )
    $Path = ConvertTo-RegistryPath $Path
    $snapshot = Get-RegistrySnapshot $Path $Name
    $keyExisted = $snapshot.KeyExisted
    $existed = $snapshot.Existed
    $old = $snapshot.Value
    $oldType = if ($existed) { $snapshot.Type } else { $Type }

    Assert-RegContract -TweakId $TweakId -Path $Path -Name $Name -Type $Type -Existed $existed
    if ($existed -and $oldType -eq $Type -and (Test-ValueEqual $old $Value)) { return }

    # Cada operacion journaliza su PROPIO estado previo, aunque el recurso ya
    # tuviera entradas: asi el rollback puede reponer lo cambiado en esta
    # llamada (reapply transaccional).
    $addedId = Add-JournalEntry @{
        TweakId    = $TweakId
        Kind       = 'reg'
        Path       = $Path
        Name       = $Name
        OldValue   = $old
        OldType    = $oldType
        Existed    = $existed
        KeyExisted = $keyExisted   # si la clave la creamos nosotros, se borra al revertir
        NewValue   = $Value        # permite el health check: detectar si algo lo sobrescribio
    }
    try {
        if (-not $keyExisted) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force -ErrorAction Stop | Out-Null
        $written = Get-RegistrySnapshot $Path $Name
        $now = $written.Value
        if ($written.Type -ne $Type -or -not (Test-ValueEqual $now $Value)) { throw "verificacion fallida: quedo '$now'" }
    } catch {
        $rollbackOk = Restore-RegState -Path $Path -Name $Name -Existed $existed -OldValue $old -OldType $oldType -KeyExisted $keyExisted
        if ($rollbackOk -and $addedId) { Remove-JournalEntryById -Id $addedId -TweakId $TweakId }
        if ($rollbackOk) { Write-Log "reg [$TweakId] rollback completado." 'OK' }
        else { Write-Log "reg [$TweakId] rollback FALLO; la entrada queda en el journal." 'ERROR' }
        throw "No se pudo escribir $Path\$Name : $($_.Exception.Message)"
    }
    Write-Log "reg set [$TweakId] $Path\$Name = $Value" 'INFO'
}

# ----------------------------------------------------------------------------
#  Helpers de servicios con journaling
# ----------------------------------------------------------------------------
function Restore-ServiceState {
    <# Compensacion de un cambio de servicio: restaura tipo de inicio y estado
       de ejecucion originales, y verifica el resultado. #>
    param([string]$ServiceName, [string]$OldStart, [bool]$WasRunning)
    try {
        $map = @{ Auto='Automatic'; Manual='Manual'; Disabled='Disabled' }
        $old = "$OldStart"
        $st = if ($map.ContainsKey($old)) { $map[$old] } else { $old }
        if ($st -in @('Automatic','Manual','Disabled')) {
            Set-Service -Name $ServiceName -StartupType $st -ErrorAction Stop
        } elseif ($st -in @('Boot','System')) {
            $r = Invoke-TweakCommand "sc.exe config `"$ServiceName`" start= $($st.ToLower()); if (`$LASTEXITCODE -ne 0) { throw 'sc.exe config fallo' }"
            if (-not $r.Ok) { return $false }
        } else {
            return $false
        }
        $cur = Get-Service -Name $ServiceName -ErrorAction Stop
        if ($WasRunning -and $cur.Status -ne 'Running') { Start-Service -Name $ServiceName -ErrorAction Stop }
        if (-not $WasRunning -and $cur.Status -eq 'Running') { Stop-Service -Name $ServiceName -Force -ErrorAction Stop }
        $mode = (Get-CimInstance Win32_Service -Filter "Name='$ServiceName'" -ErrorAction Stop).StartMode
        $exp = if ($st -eq 'Automatic') { 'Auto' } else { $st }
        $running = ((Get-Service -Name $ServiceName -ErrorAction Stop).Status -eq 'Running')
        return ("$mode" -eq "$exp" -and $running -eq $WasRunning)
    } catch { return $false }
}

function Set-ServiceStartup {
    <#
      Cambia el tipo de inicio de un servicio con journaling transaccional:
      contrato exacto -> journal antes de mutar -> aplicar y verificar ->
      compensacion verificada ante fallo (la entrada solo se retira si el
      estado original quedo restaurado).
    #>
    param(
        [string]$TweakId,
        [string]$ServiceName,
        [ValidateSet('Automatic','Manual','Disabled')][string]$StartType
    )
    if (-not (Test-SafeServiceName $ServiceName)) { throw "Servicio no permitido: $ServiceName" }
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if (-not $svc) { Write-Log "Servicio no existe: $ServiceName (omitido)" 'WARN'; return }
    $cfg = Get-CimInstance Win32_Service -Filter "Name='$ServiceName'" -ErrorAction SilentlyContinue
    $oldStart = if ($cfg) { $cfg.StartMode } else { 'Unknown' }
    $wasRunning = ("$($svc.Status)" -eq 'Running')

    Assert-ServiceContract -TweakId $TweakId -ServiceName $ServiceName
    if ($oldStart -eq 'Unknown') { throw "No se pudo capturar el estado original de $ServiceName" }
    $expectedMode=if($StartType -eq 'Automatic'){'Auto'}else{$StartType}
    if ($oldStart -eq $expectedMode -and ($StartType -ne 'Disabled' -or -not $wasRunning)) { return }

    # Entrada por operacion (aunque el servicio ya tuviera journal).
    $addedId = Add-JournalEntry @{
        TweakId    = $TweakId
        Kind       = 'service'
        Name       = $ServiceName
        OldValue   = $oldStart
        Existed    = $true
        WasRunning = $wasRunning   # restaurar tambien el estado de ejecucion
        NewValue   = $StartType
    }
    try {
        Set-Service -Name $ServiceName -StartupType $StartType -ErrorAction Stop
        if ($StartType -eq 'Disabled' -and $wasRunning) { Stop-Service -Name $ServiceName -Force -ErrorAction Stop }
        $mode = (Get-CimInstance Win32_Service -Filter "Name='$ServiceName'" -ErrorAction Stop).StartMode
        $expected = if ($StartType -eq 'Automatic') { 'Auto' } else { $StartType }
        if ("$mode" -ne "$expected") { throw "verificacion fallida: quedo en '$mode'" }
        if ($StartType -eq 'Disabled' -and (Get-Service -Name $ServiceName -ErrorAction Stop).Status -ne 'Stopped') { throw 'El servicio sigue ejecutandose' }
    } catch {
        $rollbackOk = Restore-ServiceState -ServiceName $ServiceName -OldStart $oldStart -WasRunning $wasRunning
        if ($rollbackOk -and $addedId) { Remove-JournalEntryById -Id $addedId -TweakId $TweakId }
        if ($rollbackOk) { Write-Log "service [$TweakId] rollback completado." 'OK' }
        else { Write-Log "service [$TweakId] rollback FALLO; la entrada queda en el journal." 'ERROR' }
        throw "No se pudo cambiar ${ServiceName}: $($_.Exception.Message)"
    }
    Write-Log "service [$TweakId] $ServiceName -> $StartType" 'INFO'
}

# ----------------------------------------------------------------------------
#  Revertir un tweak por su Id (usa el journal)
# ----------------------------------------------------------------------------
function Invoke-RegEntryRevert {
    param($e)
    $ok = Restore-RegState -Path "$($e.Path)" -Name "$($e.Name)" -Existed ([bool]$e.Existed) -OldValue $e.OldValue -OldType "$($e.OldType)" -KeyExisted ("$($e.KeyExisted)" -ne 'False')
    return @{ Ok=$ok; Message=$(if ($ok) { '' } else { 'No se pudo verificar la restauracion del registro' }) }
}

function Invoke-ServiceEntryRevert {
    param($e)
    try {
        $map = @{ Auto='Automatic'; Manual='Manual'; Disabled='Disabled' }
        $old = "$($e.OldValue)"
        $st = if ($map.ContainsKey($old)) { $map[$old] } else { $old }
        if ($st -in @('Automatic','Manual','Disabled')) {
            Set-Service -Name "$($e.Name)" -StartupType $st -ErrorAction Stop
        } elseif ($st -in @('Boot','System')) {
            $r = Invoke-TweakCommand "sc.exe config `"$($e.Name)`" start= $($st.ToLower()); if (`$LASTEXITCODE -ne 0) { throw 'sc.exe config fallo' }"
            if (-not $r.Ok) { return @{ Ok=$false; Message=$r.Message } }
        } else {
            return @{ Ok=$false; Message="estado original desconocido: $old" }
        }
        # Restaurar tambien el estado de ejecucion original.
        $cur = Get-Service -Name "$($e.Name)" -ErrorAction Stop
        if ("$($e.WasRunning)" -eq 'True') {
            if ($cur.Status -ne 'Running') { Start-Service -Name "$($e.Name)" -ErrorAction Stop }
        } else {
            if ($cur.Status -eq 'Running') { Stop-Service -Name "$($e.Name)" -Force -ErrorAction Stop }
        }
        $mode = (Get-CimInstance Win32_Service -Filter "Name='$($e.Name)'" -ErrorAction Stop).StartMode
        $exp = if ($st -eq 'Automatic') { 'Auto' } else { $st }
        if ("$mode" -ne "$exp") { return @{ Ok=$false; Message="quedo en $mode" } }
        $running = ((Get-Service -Name "$($e.Name)" -ErrorAction Stop).Status -eq 'Running')
        if ($running -ne [bool]$e.WasRunning) { return @{ Ok=$false; Message='estado de ejecucion no restaurado' } }
        return @{ Ok=$true; Message='' }
    } catch {
        return @{ Ok=$false; Message=$_.Exception.Message }
    }
}

function Invoke-CmdEntryRevert {
    param($e)
    $def = $script:CmdActions["$($e.Action)"]
    if (-not $def) { return @{ Ok=$false; Message="accion no permitida: $($e.Action)" } }
    if ([bool]$e.Pending) {
        # Entrada PENDING: el proceso murio a mitad del apply. Se calcula el
        # delta real desde el snapshot previo con el recuperador de la accion.
        if (-not $def.Recover) { return @{ Ok=$false; Message='entrada pendiente sin recuperador' } }
        $snap = $e.Before
        # Snapshot incompleto (p.ej. fallo al descargar/enumerar el SST): la
        # recuperacion se BLOQUEA; nunca se asume "sin cambios".
        if ($null -eq $snap -or $null -eq $snap.Expected -or @($snap.Expected).Count -eq 0 -or $null -eq $snap.Before) {
            return @{ Ok=$false; Message='snapshot incompleto: recuperacion bloqueada' }
        }
        $rp = ConvertTo-ParamTable (& $def.Recover $snap)
        if ($def.Validate -and -not (& $def.Validate $rp)) { return @{ Ok=$false; Message='recuperacion invalida' } }
        if ($rp.ContainsKey('Thumbs') -and @($rp['Thumbs']).Count -eq 0) { return @{ Ok=$true; Message='' } }
        $cmd = & $def.BuildRevert $rp
        if ($cmd -is [array]) { $cmd = $cmd -join '; ' }
        if ([string]::IsNullOrWhiteSpace($cmd)) { return @{ Ok=$false; Message='comando de recuperacion vacio' } }
        return Invoke-ActionCommand -Definition $def -Command $cmd -Params $rp -Revert
    }
    if ("$($e.Reversible)" -eq 'False') { return @{ Ok=$false; Message='sin reversion automatica' } }
    $parms = ConvertTo-ParamTable $e.Params
    if ($def.Validate -and -not (& $def.Validate $parms)) { return @{ Ok=$false; Message='parametros invalidos' } }
    if ($parms.ContainsKey('Thumbs') -and @($parms.Thumbs).Count -eq 0) { return @{ Ok=$true; Message='' } }
    $cmd = & $def.BuildRevert $parms
    if ($cmd -is [array]) { $cmd = $cmd -join '; ' }
    if ([string]::IsNullOrWhiteSpace($cmd)) { return @{ Ok=$false; Message='comando de reversion vacio' } }
    $r = Invoke-ActionCommand -Definition $def -Command $cmd -Params $parms -Revert
    if (-not $r.Ok) { return @{ Ok=$false; Message=$r.Message } }
    return @{ Ok=$true; Message='' }
}

# Revierte una lista concreta de entradas (en orden inverso), retiene las
# fallidas, marca las revertidas como consumidas (anti-replay) y actualiza el
# journal. Base comun de Restore-Tweak y de la compensacion transaccional.
function Restore-JournalEntries {
    param([string]$TweakId, [object[]]$Entries, $CancellationState=$null)
    $list = @($Entries)
    if ($list.Count -eq 0) {
        return [pscustomobject]@{ TweakId = $TweakId; Ok = $true; Reverted = 0; Failed = 0; NotFound = $true }
    }
    # Lock de extremo a extremo: snapshot/revert/limpieza del journal es una
    # unica seccion critica frente a otras instancias.
    $lock = Enter-JournalLock
    try {
        [array]::Reverse($list)
        $done = @(); $failed = @(); $blocked = @{}
        $cancelled=$false
        foreach ($e in $list) {
            if($CancellationState -and $CancellationState.CancelRequested){$cancelled=$true;break}
            if($CancellationState){$CancellationState.CurrentId=$e.TweakId;$CancellationState.Completed=$done.Count+$failed.Count}
            $resources = @(Get-JournalResourceKeys $e)
            if (@($resources | Where-Object { $blocked.ContainsKey($_) }).Count -gt 0) {
                $failed += $e
                Write-Log "Reversion diferida [$($e.TweakId)]: depende de una entrada fallida mas reciente." 'WARN'
                continue
            }
            try {
            $r = switch ("$($e.Kind)") {
                'reg'     { Invoke-RegEntryRevert $e }
                'service' { Invoke-ServiceEntryRevert $e }
                'cmd'     { Invoke-CmdEntryRevert $e }
                default   { @{ Ok=$false; Message="tipo no soportado: $($e.Kind)" } }
            }
            } catch {$r=@{Ok=$false;Message=$_.Exception.Message}}
            if ($r.Ok) {
                $done += $e
                Add-JournalTombstone -Id "$($e.Id)" -TweakId "$($e.TweakId)"
                Write-Log "revert $($e.Kind) [$TweakId] $($e.Path)\$($e.Name)" 'OK'
            } else {
                $failed += $e
                foreach ($resource in $resources) { $blocked[$resource] = $true }
                Write-Log "Error revert $($e.Kind) [$TweakId]: $($r.Message)" 'ERROR'
            }
        }
        # Las entradas que fallaron SE RETIENEN para poder reintentar.
        $doneIds = @($done | ForEach-Object { "$($_.Id)" })
        $j = @(Get-Journal)
        $remaining = @($j | Where-Object { $doneIds -notcontains "$($_.Id)" })
        Save-Journal $remaining
        if ($cancelled) { Write-Log "Reversion detenida entre entradas: $TweakId" 'WARN' }
        elseif ($failed.Count -eq 0) { Write-Log "Tweak revertido: $TweakId" 'OK' }
        else { Write-Log "Reversion incompleta: $TweakId ($($failed.Count) pendiente(s))" 'WARN' }
        return [pscustomobject]@{ TweakId = $TweakId; Ok = ($failed.Count -eq 0 -and -not $cancelled); Reverted = $done.Count; Failed = $failed.Count; NotFound = $false; Cancelled=$cancelled; Pending=($list.Count-$done.Count-$failed.Count) }
    } finally { Exit-JournalLock $lock }
}

function Restore-Tweak {
    param([string]$TweakId)
    $lock = Enter-JournalLock
    try {
    $journal = @(Get-Journal)
    $mine = @($journal | Where-Object { $_.TweakId -eq $TweakId })
    if ($mine.Count -eq 0) {
        Write-Log "Nada que revertir para $TweakId" 'WARN'
        return [pscustomobject]@{ TweakId = $TweakId; Ok = $false; Reverted = 0; Failed = 0; NotFound = $true }
    }
    $seen = @{}
    foreach ($entry in $journal) {
        foreach ($resource in @(Get-JournalResourceKeys $entry)) {
            if ($entry.TweakId -eq $TweakId) { $seen[$resource] = $true }
            elseif ($seen.ContainsKey($resource)) {
                throw "Reversion bloqueada: $($entry.TweakId) modifico el mismo recurso despues. Revierte primero ese ajuste o usa Revertir todo."
            }
        }
    }
    return Restore-JournalEntries -TweakId $TweakId -Entries $mine
    } finally { Exit-JournalLock $lock }
}

function Restore-SelectedTweaks {
    param([string[]]$TweakIds,$CancellationState=$null)
    $lock=Enter-JournalLock
    try {
        $journal=@(Get-Journal); $selected=@($journal | Where-Object { $_.TweakId -in $TweakIds })
        $seen=@{}
        foreach($entry in $journal){
            foreach($resource in @(Get-JournalResourceKeys $entry)){
                if($entry.TweakId -in $TweakIds){ $seen[$resource]=$true }
                elseif($seen.ContainsKey($resource)){ throw "Reversion bloqueada por $($entry.TweakId). Incluye ese ajuste en la seleccion o usa Revertir todo." }
            }
        }
        return Restore-JournalEntries -TweakId 'SELECTED' -Entries $selected -CancellationState $CancellationState
    } finally { Exit-JournalLock $lock }
}

function Restore-AllTweaks {
    param($CancellationState=$null)
    $lock = Enter-JournalLock
    try { return Restore-JournalEntries -TweakId 'ALL' -Entries @(Get-Journal) -CancellationState $CancellationState }
    finally { Exit-JournalLock $lock }
}

function Get-JournalResourceKeys {
    param($Entry)
    switch ($Entry.Kind) {
        'reg' { return ('reg|' + (ConvertTo-RegistryPath $Entry.Path).ToLowerInvariant() + '|' + $Entry.Name.ToLowerInvariant()) }
        'service' { return ('service|' + $Entry.Name.ToLowerInvariant()) }
        'cmd' {
            if ($Entry.Action -like 'power.*' -or $Entry.Action -eq 'session.power') { return 'cmd|power' }
            if($Entry.Action -eq 'game.config'){return ('cmd|game.config|'+$Entry.Params.GameId+'|'+$Entry.Params.Variant)}
            if($Entry.Action -eq 'session.priority'){return ('cmd|session.priority|'+$Entry.Params.ProcessId+'|'+$Entry.Params.StartTicks)}
            if ($Entry.Action -eq 'time.ntp') { return 'service|w32time' }
            if ($Entry.Action -like 'dns.*') { return 'cmd|dns' }
            if ($Entry.Action -eq 'bcd.setvalue') { return ('cmd|bcd|' + $Entry.Params.Name) }
            return ('cmd|' + $Entry.Action)
        }
    }
}

# ----------------------------------------------------------------------------
#  Transaccion POR TWEAK: si un paso del apply falla, se deshacen UNICAMENTE
#  las entradas creadas por esta llamada (no el estado previo del mismo
#  tweak) y se informa si la compensacion quedo verificada.
# ----------------------------------------------------------------------------
function Invoke-TweakTransaction {
    param(
        [Parameter(Mandatory)][string]$TweakId,
        [Parameter(Mandatory)][scriptblock]$Apply,
        [object[]]$ApplyArgs = @()
    )
    # Lock de extremo a extremo: snapshot -> apply -> compensacion es una unica
    # seccion critica; otra instancia no puede intercalar mutaciones ni perder
    # entradas del journal.
    $lock = Enter-JournalLock
    try {
        $beforeIds = @{}
        foreach ($e in @(Get-Journal | Where-Object { $_.TweakId -eq $TweakId })) {
            if ($e.Id) { $beforeIds["$($e.Id)"] = $true }
        }
        try {
            # Non-terminating errors must trigger compensation too; suppress incidental output.
            $ErrorActionPreference = 'Stop'
            $script:TransientTweakChanged = $false
            & $Apply @ApplyArgs | Out-Null
            $changed = @(Get-Journal | Where-Object { $_.TweakId -eq $TweakId -and -not $beforeIds.ContainsKey("$($_.Id)") }).Count
            return [pscustomobject]@{ Ok = $true; Changed = $changed; Skipped = ($changed -eq 0 -and -not $script:TransientTweakChanged); Error = ''; Compensated = $false; RollbackFailed = 0 }
        } catch {
            $err = $_.Exception.Message
            Write-Log "tweak [$TweakId] fallo: $err; compensando..." 'WARN'
            $newEntries = @(Get-Journal | Where-Object { $_.TweakId -eq $TweakId -and -not $beforeIds.ContainsKey("$($_.Id)") })
            $rb = Restore-JournalEntries -TweakId $TweakId -Entries $newEntries
            if ($rb.Failed -gt 0) { Write-Log "tweak [$TweakId] rollback incompleto: $($rb.Failed) entrada(s) pendiente(s)." 'ERROR' }
            elseif ($rb.Reverted -gt 0) { Write-Log "tweak [$TweakId] rollback completado ($($rb.Reverted) cambio(s) deshecho(s))." 'OK' }
            return [pscustomobject]@{ Ok = $false; Error = $err; Compensated = ($rb.Failed -eq 0); RollbackFailed = [int]$rb.Failed }
        }
    } finally { Exit-JournalLock $lock }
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
    param([object[]]$Entries=$null)
    $j = if($PSBoundParameters.ContainsKey('Entries')){@($Entries)}else{@(Get-Journal)}
    if ($j.Count -eq 0) { return @() }
    $svcModes = $null
    $drift = @{}
    $latest = @{}
    foreach ($e in $j) {
        if ($e.Kind -in @('reg','service')) { $latest[(Get-JournalResourceKeys $e)] = $e }
    }
    foreach ($e in $latest.Values) {
        if ($null -eq $e.NewValue) { continue }
        if ($drift.ContainsKey($e.TweakId)) { continue }
        switch ($e.Kind) {
            'reg' {
                try {
                    $cur = (Get-RegistrySnapshot $e.Path $e.Name).Value
                    if (-not (Test-ValueEqual $cur $e.NewValue)) { $drift[$e.TweakId] = $true }
                } catch { $drift[$e.TweakId] = $true }
            }
            'service' {
                if ($null -eq $svcModes) {
                    $svcModes = @{}
                    $serviceNames=@($j | Where-Object Kind -eq 'service' | ForEach-Object Name | Select-Object -Unique | Where-Object {Test-SafeServiceName $_})
                    if($serviceNames.Count -gt 0){
                        $filter=($serviceNames | ForEach-Object {"Name='$_'"}) -join ' OR '
                        foreach($s in (Get-CimInstance Win32_Service -Filter $filter -Property Name,StartMode -ErrorAction SilentlyContinue)){$svcModes[$s.Name]=$s.StartMode}
                    }
                }
                if (-not $svcModes.ContainsKey($e.Name)) { $drift[$e.TweakId] = $true }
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
#  REGISTRO DE ACCIONES NATIVAS (allowlist del journal)
# ----------------------------------------------------------------------------
# El journal NUNCA guarda comandos. Guarda { Action; Params } y la reversion
# solo puede ejecutar comandos construidos aqui, a partir de parametros
# validados. Un Journal.json manipulado no puede inyectar codigo.
$script:CmdActions = @{}

function Register-CmdAction {
    param(
        [Parameter(Mandatory)][string]$Key,
        [Parameter(Mandatory)][scriptblock]$Build,   # apply: param($p) -> comando
        [scriptblock]$BuildRevert,                    # revert (por defecto Build)
        [scriptblock]$Validate,                       # param($p) -> bool
        [scriptblock]$PreSnapshot,
        [scriptblock]$PostSnapshot,
        [scriptblock]$Recover,                        # param($before) -> revert params (crashes)
        [scriptblock]$VerifyApply,
        [scriptblock]$VerifyRevert
    )
    $script:CmdActions[$Key] = [pscustomobject]@{
        Build        = $Build
        BuildRevert  = if ($BuildRevert) { $BuildRevert } else { $Build }
        Validate     = $Validate
        PreSnapshot  = $PreSnapshot
        PostSnapshot = $PostSnapshot
        Recover      = $Recover
        VerifyApply  = $VerifyApply
        VerifyRevert = $VerifyRevert
    }
}

function ConvertTo-ParamValue {
    param($Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [System.Collections.IDictionary]) {
        $h = @{}
        foreach ($k in $Value.Keys) { $h["$k"] = ConvertTo-ParamValue $Value[$k] }
        return $h
    }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $h = @{}
        foreach ($p in $Value.PSObject.Properties) { $h[$p.Name] = ConvertTo-ParamValue $p.Value }
        return $h
    }
    if ($Value -is [string]) { return $Value }
    if ($Value.GetType().IsPrimitive) { return $Value }
    if ($Value -is [System.Collections.IEnumerable]) {
        $arr = @(); foreach ($v in $Value) { $arr += ConvertTo-ParamValue $v }
        return ,$arr
    }
    return $Value
}

function ConvertTo-ParamTable {
    param($Value)
    $v = ConvertTo-ParamValue $Value
    if ($v -is [System.Collections.IDictionary]) { return $v }
    return @{}
}

function Test-ParamInt { param($Value, [int]$Min, [int]$Max) $n = 0; if (-not [int]::TryParse("$Value", [ref]$n)) { return $false }; return ($n -ge $Min -and $n -le $Max) }
function Test-ParamBool { param($Value) if ($Value -is [bool]) { return $Value }; return ("$Value" -in @('True','true','1')) }
function Test-ParamBoolish { param($Value) if ($Value -is [bool]) { return $true }; return ("$Value" -in @('True','False','true','false','1','0')) }
function Test-ParamMap { param($Map) return ($Map -is [System.Collections.IDictionary] -and $Map.Count -gt 0 -and $Map.Count -le 32) }
function Test-AdapterName { param([string]$Name) return ($Name -match '^[A-Za-z0-9 _\-\.\(\)\[\]#]{1,128}$') }
function Test-IPv4Address { param([string]$Text) $ip = $null; return ([System.Net.IPAddress]::TryParse($Text, [ref]$ip) -and $ip.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) }

# --- Capturas de estado original (siempre ANTES de aplicar) ------------------
function Get-ActivePowerSchemeGuid {
    $out = (& powercfg /getactivescheme 2>$null | Out-String)
    if($LASTEXITCODE -ne 0){throw 'No se pudo leer el plan activo'}
    if ($out -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') { return $matches[1].ToLower() }
    return $null
}

# Lee AC/DC del plan activo. Powercfg usa etiquetas localizadas, pero los
# valores "actuales" van en hex (0x...) y son los ultimos dos de la salida:
# primero AC, luego DC. Si la clave no esta en el plan, respaldo por registro.
function Get-PowerSettingIndex {
    param([string]$SubGroup, [string]$Setting, [string]$Scheme='SCHEME_CURRENT')
    $raw = (& powercfg /q $Scheme $SubGroup $Setting 2>$null | Out-String)
    $hex = [regex]::Matches($raw, '0x([0-9a-fA-F]+)')
    if ($hex.Count -ge 2) {
        return @{
            Ac = [Convert]::ToInt32($hex[$hex.Count-2].Groups[1].Value, 16)
            Dc = [Convert]::ToInt32($hex[$hex.Count-1].Groups[1].Value, 16)
        }
    }
    $alias = @{
        'SUB_PROCESSOR' = '54533251-82be-4824-96c1-47b60b740d00'
        'PERFBOOSTMODE' = 'be337238-0d82-4146-a960-4f3749d470c7'
    }
    if ($alias.ContainsKey($SubGroup)) { $SubGroup = $alias[$SubGroup] }
    if ($alias.ContainsKey($Setting)) { $Setting = $alias[$Setting] }
    $guid = if($Scheme -eq 'SCHEME_CURRENT'){Get-ActivePowerSchemeGuid}else{$Scheme}
    if ($guid) {
        $base = "HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes\$guid\$SubGroup\$Setting"
        $ac = Get-RegValue $base 'ACSettingIndex'
        $dc = Get-RegValue $base 'DCSettingIndex'
        if ($null -ne $ac -or $null -ne $dc) { return @{ Ac = $ac; Dc = $dc } }
    }
    return @{ Ac = $null; Dc = $null }
}

# Enumeracion .NET (independiente del idioma de certutil). Falla en cerrado:
# si no se puede leer el almacen, la recuperacion NO debe asumir "sin cambios".
function Get-FsutilLastAccessIndex {
    $output=(& fsutil behavior query disablelastaccess 2>$null | Out-String)
    if($LASTEXITCODE -ne 0 -or $output -notmatch '=\s*([0-3])(?:\s|$)'){throw 'No se pudo leer el estado NTFS de ultimo acceso'}
    return [int]$matches[1]
}

function Get-RootCertThumbprints {
    $store = New-Object System.Security.Cryptography.X509Certificates.X509Store('Root', 'LocalMachine')
    $store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadOnly)
    try {
        return @($store.Certificates | ForEach-Object { "$($_.Thumbprint)".ToUpper() })
    } finally { $store.Close() }
}

# Thumbprints del SST oficial descargado: acota la reversion a los certificados
# que ESTA ejecucion podia instalar (no a cambios de Windows u otros procesos).
function Get-SstThumbprints {
    param([string]$Path)
    $col = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2Collection
    $col.Import($Path)
    return @($col | ForEach-Object { "$($_.Thumbprint)".ToUpper() })
}

function Get-ScheduledTaskState {
    param([string]$FullPath)
    $leaf = Split-Path $FullPath -Leaf
    $dir = Split-Path $FullPath -Parent
    if ([string]::IsNullOrEmpty($dir)) { $dir = '\' }
    if (-not $dir.EndsWith('\')) { $dir += '\' }
    try {
        $t = Get-ScheduledTask -TaskName $leaf -TaskPath $dir -ErrorAction Stop
        return "$($t.State)"
    } catch { return 'Unknown' }
}

function Get-BcdValue {
    param([string]$Name)
    $out = & bcdedit /enum '{current}' 2>$null
    if($LASTEXITCODE -ne 0){throw 'No se pudo leer la configuracion BCD original'}
    foreach ($line in @($out)) {
        if ("$line" -match "^\s*$([regex]::Escape($Name))\s+(\S+)\s*$") { return "$($matches[1])".ToLower() }
    }
    return $null
}

function Get-TcpAutotuningLevel {
    try {
        $setting=Get-NetTCPSetting -SettingName Internet -ErrorAction Stop | Select-Object -First 1
        $value=([string]$setting.AutoTuningLevelLocal).ToLowerInvariant()
        if($value -in @('disabled','highlyrestricted','restricted','normal','experimental')){return $value}
    } catch {}
    return $null
}

# --- Acciones permitidas ------------------------------------------------------
$script:SafeScheduledTasks = @(
    '\NvTmRep_CrashReport1_{B2FE1952-0186-46C3-BAEC-A80AA35AC5B8}'
    '\NvTmRepOnLogon_{B2FE1952-0186-46C3-BAEC-A80AA35AC5B8}'
    '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser'
    '\Microsoft\Windows\Application Experience\ProgramDataUpdater'
    '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator'
    '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip'
    '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector'
)
function Test-SafeScheduledTask { param([string]$Path) return ($script:SafeScheduledTasks -contains $Path) }

$script:SafeBcdValues = @{
    'disabledynamictick'   = @('yes','no','')
    'useplatformclock'     = @('yes','no','true','false','force','')
    'hypervisorlaunchtype' = @('auto','off','')
}

Register-CmdAction -Key 'power.setactive' `
    -Validate { param($p) return ("$($p.Scheme)" -match '^(SCHEME_(MIN|MAX|CURRENT)|[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})$') } `
    -Build { param($p) "powercfg /setactive $($p.Scheme); if (`$LASTEXITCODE -ne 0) { throw 'powercfg /setactive fallo' }" }

Register-CmdAction -Key 'power.ultimate' `
    -Validate { param($p)
        if ("$($p.Previous)" -notmatch '^(SCHEME_(MIN|MAX|CURRENT)|[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})$') { return $false }
        return (-not $p.ContainsKey('Created') -or "$($p.Created)" -match '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
    } `
    -Build { param($p)
        if ("$($p.Created)" -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') { throw 'GUID de plan invalido' }
        "powercfg /duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 $($p.Created) | Out-Null; if (`$LASTEXITCODE -ne 0) { throw 'powercfg duplicate fallo' }; powercfg /setactive $($p.Created); if (`$LASTEXITCODE -ne 0) { throw 'powercfg ultimate fallo' }"
    } `
    -BuildRevert { param($p)
        $cmd = "powercfg /setactive $($p.Previous); if (`$LASTEXITCODE -ne 0) { throw 'powercfg /setactive fallo' }"
        if ($p.Created) {
            $cmd += "; if ((powercfg /list | Out-String) -match '$($p.Created)') { powercfg /delete $($p.Created); if (`$LASTEXITCODE -ne 0) { throw 'powercfg delete fallo' } }"
        }
        return $cmd
    }

function Test-PowerSchemeParam {
    param($p)
    return (-not $p.ContainsKey('Scheme') -or "$($p.Scheme)" -match '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
}

Register-CmdAction -Key 'power.usb-suspend' `
    -Validate { param($p) return ((Test-ParamInt $p.Ac 0 10) -and (Test-ParamInt $p.Dc 0 10) -and (Test-PowerSchemeParam $p)) } `
    -Build { param($p)
        $scheme = if ($p.Scheme) { $p.Scheme } else { 'SCHEME_CURRENT' }
        $sub = '2a737441-1930-4402-8d77-b2bebba308a3'; $set = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
        "powercfg /setacvalueindex $scheme $sub $set 0; if (`$LASTEXITCODE -ne 0) { throw 'powercfg USB fallo' }; powercfg /setdcvalueindex $scheme $sub $set 0; if (`$LASTEXITCODE -ne 0) { throw 'powercfg USB fallo' }; powercfg /setactive $scheme; if (`$LASTEXITCODE -ne 0) { throw 'powercfg /setactive fallo' }"
    } `
    -BuildRevert { param($p)
        $scheme = if ($p.Scheme) { $p.Scheme } else { 'SCHEME_CURRENT' }
        $sub = '2a737441-1930-4402-8d77-b2bebba308a3'; $set = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
        "powercfg /setacvalueindex $scheme $sub $set $($p.Ac); if (`$LASTEXITCODE -ne 0) { throw 'powercfg USB fallo' }; powercfg /setdcvalueindex $scheme $sub $set $($p.Dc); if (`$LASTEXITCODE -ne 0) { throw 'powercfg USB fallo' }"
    }

Register-CmdAction -Key 'power.core-parking' `
    -Validate { param($p) return ((Test-PowerSchemeParam $p) -and (Test-ParamInt $p.Ac 0 100) -and (Test-ParamInt $p.Dc 0 100)) } `
    -Build { param($p)
        if (-not $p.Scheme -or -not (Test-PowerSchemeParam $p)) { throw 'Sin plan de energia capturado' }
        "powercfg /setacvalueindex $($p.Scheme) 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c1df-4637-891a-dec35c318583 100; if (`$LASTEXITCODE -ne 0) { throw 'powercfg core parking fallo' }; powercfg /setactive $($p.Scheme); if (`$LASTEXITCODE -ne 0) { throw 'powercfg /setactive fallo' }"
    } `
    -BuildRevert { param($p)
        "powercfg /setacvalueindex $($p.Scheme) 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c1df-4637-891a-dec35c318583 $($p.Ac); if (`$LASTEXITCODE -ne 0) { throw 'powercfg core parking revert fallo' }; powercfg /setdcvalueindex $($p.Scheme) 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c1df-4637-891a-dec35c318583 $($p.Dc); if (`$LASTEXITCODE -ne 0) { throw 'powercfg core parking revert fallo' }"
    }

Register-CmdAction -Key 'power.hibernate' `
    -Validate { param($p) return ((Test-ParamInt $p.Enabled 0 1) -and (Test-ParamInt $p.FastStartup -1 1)) } `
    -Build { param($p) "powercfg /h off; if (`$LASTEXITCODE -ne 0) { throw 'powercfg /h fallo' }" } `
    -BuildRevert { param($p)
        $cmd = if (Test-ParamInt $p.Enabled 1 1) { "powercfg /h on; if (`$LASTEXITCODE -ne 0) { throw 'powercfg /h fallo' }" } else { "powercfg /h off; if (`$LASTEXITCODE -ne 0) { throw 'powercfg /h fallo' }" }
        if (Test-ParamInt $p.FastStartup 0 1) {
            $cmd += "; Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'HiberbootEnabled' -Value $($p.FastStartup) -Type DWord -ErrorAction Stop"
        }
        if ([int]$p.FastStartup -eq -1) { $cmd += "; Remove-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'HiberbootEnabled' -ErrorAction SilentlyContinue" }
        return $cmd
    }

Register-CmdAction -Key 'power.boostmode' `
    -Validate { param($p) return ((Test-ParamInt $p.Ac 0 10) -and (Test-ParamInt $p.Dc 0 10) -and (Test-PowerSchemeParam $p)) } `
    -Build { param($p)
        $scheme = if ($p.Scheme) { $p.Scheme } else { 'SCHEME_CURRENT' }
        "powercfg /setacvalueindex $scheme SUB_PROCESSOR PERFBOOSTMODE 2; if (`$LASTEXITCODE -ne 0) { throw 'powercfg boost fallo' }; powercfg /setactive $scheme; if (`$LASTEXITCODE -ne 0) { throw 'powercfg /setactive fallo' }" } `
    -BuildRevert { param($p)
        $scheme = if ($p.Scheme) { $p.Scheme } else { 'SCHEME_CURRENT' }
        "powercfg /setacvalueindex $scheme SUB_PROCESSOR PERFBOOSTMODE $($p.Ac); if (`$LASTEXITCODE -ne 0) { throw 'powercfg boost fallo' }; powercfg /setdcvalueindex $scheme SUB_PROCESSOR PERFBOOSTMODE $($p.Dc); if (`$LASTEXITCODE -ne 0) { throw 'powercfg boost fallo' }" }

Register-CmdAction -Key 'schtasks.state' `
    -Validate { param($p)
        if ($null -eq $p.Tasks -or $p.Tasks -is [System.Collections.IDictionary]) { return $false }
        $tasks = @($p.Tasks)
        if ($tasks.Count -lt 1 -or $tasks.Count -gt 50) { return $false }
        foreach ($t in $tasks) {
            $h = ConvertTo-ParamTable $t
            if ($h.Count -eq 0 -or -not $h.ContainsKey('Path') -or -not $h.ContainsKey('Enable')) { return $false }
            if (-not (Test-SafeScheduledTask "$($h.Path)")) { return $false }
            if (-not (Test-ParamBoolish $h.Enable)) { return $false }
        }
        return $true
    } `
    -Build { param($p)
        $cmds = foreach ($t in @($p.Tasks)) {
            $h = ConvertTo-ParamTable $t
            $verb = if (Test-ParamBool $h.Enable) { '/Enable' } else { '/Disable' }
            "schtasks /Change /TN `"$($h.Path)`" $verb | Out-Null; if (`$LASTEXITCODE -ne 0) { throw 'schtasks fallo: $($h.Path)' }"
        }
        return ($cmds -join '; ')
    }

Register-CmdAction -Key 'net.rss' `
    -Validate { param($p)
        if (-not (Test-ParamMap $p.Map)) { return $false }
        foreach ($k in $p.Map.Keys) {
            if (-not (Test-AdapterName "$k")) { return $false }
            if ("$($p.Map[$k])" -notin @('NUMA','NUMAStatic','Closest','ClosestStatic','NoPreference','Conservative','Aggressive')) { return $false }
        }
        return $true
    } `
    -Build { param($p)
        $cmds = foreach ($k in $p.Map.Keys) { "Set-NetAdapterRss -Name '$([WildcardPattern]::Escape($k))' -Profile NUMAStatic -ErrorAction Stop" }
        return ($cmds -join '; ')
    } `
    -BuildRevert { param($p)
        $cmds = foreach ($k in $p.Map.Keys) { "Set-NetAdapterRss -Name '$([WildcardPattern]::Escape($k))' -Profile $($p.Map[$k]) -ErrorAction Stop" }
        return ($cmds -join '; ')
    }

Register-CmdAction -Key 'net.nic-powersave' `
    -Validate { param($p)
        if (-not (Test-ParamMap $p.Map)) { return $false }
        foreach ($k in $p.Map.Keys) {
            if (-not (Test-AdapterName "$k")) { return $false }
            # Legacy signed journals contain only one enabled/disabled flag.
            if ($p.Map[$k] -is [string]) {
                if ($p.Map[$k] -notin @('Enabled','Disabled')) { return $false }
                continue
            }
            $settings = ConvertTo-ParamTable $p.Map[$k]
            if ($settings.Count -lt 1 -or $settings.Count -gt 2) { return $false }
            foreach ($prop in $settings.Keys) {
                if ($prop -notin @('SelectiveSuspend','DeviceSleepOnDisconnect') -or $settings[$prop] -notin @('Enabled','Disabled')) { return $false }
            }
        }
        return $true
    } `
    -Build { param($p)
        if (-not (& $script:CmdActions['net.nic-powersave'].Validate $p)) { throw 'Snapshot NIC invalido' }
        $cmds = foreach ($k in $p.Map.Keys) {
            $settings = ConvertTo-ParamTable $p.Map[$k]
            if ($settings.Count -eq 0) { throw 'Se requiere un snapshot completo de energia NIC' }
            $argsText = ($settings.Keys | Sort-Object | ForEach-Object { "-$_ Disabled" }) -join ' '
            "Set-NetAdapterPowerManagement -Name '$([WildcardPattern]::Escape($k))' $argsText -NoRestart -ErrorAction Stop"
        }
        return ($cmds -join '; ')
    } `
    -BuildRevert { param($p)
        $cmds = foreach ($k in $p.Map.Keys) {
            if ($p.Map[$k] -is [string]) {
                $verb = if ($p.Map[$k] -eq 'Enabled') { 'Enable' } else { 'Disable' }
                "$verb-NetAdapterPowerManagement -Name '$([WildcardPattern]::Escape($k))' -NoRestart -ErrorAction Stop"
            } else {
                $settings = ConvertTo-ParamTable $p.Map[$k]
                $argsText = ($settings.Keys | Sort-Object | ForEach-Object { "-$_ $($settings[$_])" }) -join ' '
                "Set-NetAdapterPowerManagement -Name '$([WildcardPattern]::Escape($k))' $argsText -NoRestart -ErrorAction Stop"
            }
        }
        return ($cmds -join '; ')
    }

Register-CmdAction -Key 'net.mtu' `
    -Validate { param($p)
        if (-not (Test-ParamMap $p.Map)) { return $false }
        foreach ($k in $p.Map.Keys) {
            if (-not (Test-AdapterName "$k")) { return $false }
            if (-not (Test-ParamInt $p.Map[$k] 576 9000)) { return $false }
        }
        return $true
    } `
    -Build { param($p)
        $cmds = foreach ($k in $p.Map.Keys) {
            "netsh interface ipv4 set subinterface `"$k`" mtu=1420 store=persistent | Out-Null; if (`$LASTEXITCODE -ne 0) { throw 'netsh mtu fallo' }"
        }
        return ($cmds -join '; ')
    } `
    -BuildRevert { param($p)
        $cmds = foreach ($k in $p.Map.Keys) {
            "netsh interface ipv4 set subinterface `"$k`" mtu=$($p.Map[$k]) store=persistent | Out-Null; if (`$LASTEXITCODE -ne 0) { throw 'netsh mtu fallo' }"
        }
        return ($cmds -join '; ')
    }

# Helpers compartidos por las acciones DNS.
function Test-DnsMapParams {
    param($Map)
    if (-not (Test-ParamMap $Map)) { return $false }
    foreach ($k in $Map.Keys) {
        if (-not (Test-AdapterName "$k")) { return $false }
        $e = ConvertTo-ParamTable $Map[$k]
        if ($e.Count -eq 0 -or -not $e.ContainsKey('Mode')) { return $false }
        $mode = "$($e.Mode)"
        if ($mode -notin @('dhcp','static')) { return $false }
        $servers = @($e.Servers | Where-Object { $_ })
        if ($mode -eq 'static') {
            if ($servers.Count -lt 1 -or $servers.Count -gt 4) { return $false }
            foreach ($s in $servers) { if (-not (Test-IPv4Address "$s")) { return $false } }
        } elseif ($servers.Count -gt 4) { return $false }
    }
    return $true
}

function Build-DnsServersCommand {
    param([string]$Adapter, [string[]]$Servers)
    $parts = @(); $idx = 1
    foreach ($s in $Servers) {
        if ($idx -eq 1) { $parts += "netsh interface ipv4 set dnsservers name=`"$Adapter`" source=static address=`"$s`" register=primary validate=no | Out-Null; if (`$LASTEXITCODE -ne 0) { throw 'netsh dns fallo' }" }
        else { $parts += "netsh interface ipv4 add dnsservers name=`"$Adapter`" address=`"$s`" index=$idx validate=no | Out-Null; if (`$LASTEXITCODE -ne 0) { throw 'netsh dns fallo' }" }
        $idx++
    }
    return ($parts -join '; ')
}

function Build-DnsMapRevert {
    param($Map)
    $cmds = foreach ($k in $Map.Keys) {
        $e = ConvertTo-ParamTable $Map[$k]
        if ("$($e.Mode)" -eq 'dhcp') {
            "netsh interface ipv4 set dnsservers name=`"$k`" source=dhcp | Out-Null; if (`$LASTEXITCODE -ne 0) { throw 'netsh dns fallo' }"
        } else {
            $servers = @($e.Servers | Where-Object { $_ })
            Build-DnsServersCommand $k $servers
        }
    }
    return ($cmds -join '; ')
}

Register-CmdAction -Key 'dns.set' `
    -Validate { param($p) return (Test-DnsMapParams $p.Map) } `
    -Build { param($p)
        $cmds = foreach ($k in $p.Map.Keys) {
            Build-DnsServersCommand $k @('1.1.1.1','8.8.8.8')
        }
        return ($cmds -join '; ')
    } `
    -BuildRevert { param($p) return (Build-DnsMapRevert $p.Map) }

Register-CmdAction -Key 'dns.set-servers' `
    -Validate { param($p) return (Test-DnsMapParams $p.Map) } `
    -Build { param($p)
        $servers = @($p.Servers | Where-Object { $_ })
        if ($servers.Count -lt 1 -or $servers.Count -gt 4) { throw 'servidores DNS invalidos' }
        foreach ($s in $servers) { if (-not (Test-IPv4Address "$s")) { throw 'servidor DNS invalido' } }
        $adapters = @($p.Adapters | Where-Object { $_ })
        if ($adapters.Count -eq 0) { throw 'sin adaptadores objetivo' }
        $cmds = foreach ($k in $adapters) {
            if (-not (Test-AdapterName "$k")) { throw 'adaptador DNS invalido' }
            Build-DnsServersCommand "$k" $servers
        }
        return ($cmds -join '; ')
    } `
    -BuildRevert { param($p) return (Build-DnsMapRevert $p.Map) }

Register-CmdAction -Key 'time.ntp' `
    -Validate { param($p)
        if ("$($p.StartType)" -notin @('Automatic','Manual','Disabled')) { return $false }
        if ("$($p.Type)" -notin @('NT5DS','NTP','AllSync','NoSync','')) { return $false }
        if ("$($p.NtpServer)" -notmatch '^[A-Za-z0-9\.\-:, ]{0,256}$') { return $false }
        if (-not (Test-ParamBoolish $p.HadNtpServer)) { return $false }
        if (-not (Test-ParamBoolish $p.WasRunning)) { return $false }
        return $true
    } `
    -Build { param($p) "Set-Service -Name w32time -StartupType Automatic -ErrorAction Stop; Start-Service w32time -ErrorAction SilentlyContinue; w32tm /config /manualpeerlist:`"time.google.com,0x1 time.cloudflare.com,0x1 pool.ntp.org,0x1`" /syncfromflags:manual /update; if (`$LASTEXITCODE -ne 0) { throw 'w32tm config fallo' }; Restart-Service w32time -Force -ErrorAction Stop; w32tm /resync /force | Out-Null" } `
    -BuildRevert { param($p)
        $type = "$($p.Type)"; $ns = "$($p.NtpServer)"; $had = "$($p.HadNtpServer)"; $wasRunning = "$($p.WasRunning)"
        $pkey = 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters'
        $cmd = "Set-Service -Name w32time -StartupType $($p.StartType) -ErrorAction Stop; "
        if ($had -eq 'True' -and $ns) {
            $cmd += "Set-ItemProperty -Path '$pkey' -Name 'NtpServer' -Value `"$ns`" -Type String -ErrorAction Stop; "
        } else {
            # No habia servidores manuales: eliminarlos para no dejar residuos.
            $cmd += "Remove-ItemProperty -Path '$pkey' -Name 'NtpServer' -ErrorAction SilentlyContinue; "
        }
        if ($type) { $cmd += "Set-ItemProperty -Path '$pkey' -Name 'Type' -Value '$type' -Type String -ErrorAction Stop; " }
        else { $cmd += "Remove-ItemProperty -Path '$pkey' -Name 'Type' -ErrorAction SilentlyContinue; " }
        if ($wasRunning -eq 'True') {
            # Solo si estaba activo: relanzar y aplicar en caliente.
            $cmd += "Start-Service -Name w32time -ErrorAction SilentlyContinue; w32tm /config /update; if (`$LASTEXITCODE -ne 0) { throw 'w32tm config fallo' }; Restart-Service w32time -Force -ErrorAction Stop; "
        } else {
            # Estaba detenido (o Deshabilitado): NO arrancarlo; el registro es
            # la fuente de verdad y el estado de ejecucion se restaura a detenido.
            $cmd += "Stop-Service -Name w32time -Force -ErrorAction SilentlyContinue; "
        }
        return $cmd
    }

Register-CmdAction -Key 'cert.rootsync' `
    -Validate { param($p)
        $thumbs = @($p.Thumbs)
        if ($thumbs.Count -gt 2000) { return $false }
        foreach ($t in $thumbs) { if ("$t" -notmatch '^[0-9A-Fa-f]{40}$') { return $false } }
        return $true
    } `
    -PreSnapshot { param($ap)
        # Descarga el SST ANTES de mutar y registra los certificados esperados:
        # la reversion solo podra tocar los que estaban en ESE almacen.
        $sst = Join-Path $env:TEMP ("iso_roots_{0}.sst" -f ([guid]::NewGuid().ToString('N')))
        & certutil -generateSSTFromWU $sst 2>$null | Out-Null
        if (-not (Test-Path $sst)) { throw 'No se pudo descargar el almacen raiz (sin Internet?)' }
        $expected = @()
        try { $expected = @(Get-SstThumbprints $sst) }
        catch { Remove-Item $sst -Force -ErrorAction SilentlyContinue; throw "No se pudo leer el SST descargado: $($_.Exception.Message)" }
        if ($expected.Count -eq 0) { Remove-Item $sst -Force -ErrorAction SilentlyContinue; throw 'El SST descargado no contiene certificados.' }
        return @{ Before = @(Get-RootCertThumbprints); Expected = $expected; SstPath = $sst }
    } `
    -PostSnapshot { param($snap, $ap)
        $before = @($snap.Before); $expected = @($snap.Expected)
        $after = @(Get-RootCertThumbprints)
        $added = @($after | Where-Object { $before -notcontains $_ -and $expected -contains $_ })
        return @{ Thumbs = $added }
    } `
    -Recover { param($snap)
        # Crash a mitad: solo se consideran candidatos los certificados del SST
        # descargado que no estaban antes de la ejecucion.
        $before = @($snap.Before); $expected = @($snap.Expected)
        $cur = @(Get-RootCertThumbprints)
        return @{ Thumbs = @($cur | Where-Object { $before -notcontains $_ -and $expected -contains $_ }) }
    } `
    -Build { param($p, $snap)
        $sst = "$($snap.SstPath)"
        if ([string]::IsNullOrWhiteSpace($sst)) { throw 'Sin SST para instalar.' }
        return "certutil -addstore -f Root `"$sst`" | Out-Null; `$code=`$LASTEXITCODE; Remove-Item -LiteralPath `"$sst`" -Force -ErrorAction SilentlyContinue; if (`$code -ne 0) { throw 'certutil addstore fallo' }"
    } `
    -BuildRevert { param($p)
        $cmds = foreach ($t in @($p.Thumbs)) { "certutil -delstore Root $t | Out-Null; if (`$LASTEXITCODE -ne 0) { throw 'certutil delstore fallo' }" }
        return ($cmds -join '; ')
    }

Register-CmdAction -Key 'bcd.setvalue' `
    -Validate { param($p)
        $name = "$($p.Name)".ToLower()
        if (-not $script:SafeBcdValues.ContainsKey($name)) { return $false }
        if (-not ($script:SafeBcdValues[$name] -contains "$($p.Value)".ToLower())) { return $false }
        return $true
    } `
    -Build { param($p)
        $name = "$($p.Name)".ToLower(); $val = "$($p.Value)".ToLower()
        if ($val -eq '') { "bcdedit /deletevalue $name; if (`$LASTEXITCODE -ne 0) { throw 'bcdedit deletevalue fallo' }" }
        else { "bcdedit /set $name $val; if (`$LASTEXITCODE -ne 0) { throw 'bcdedit set fallo' }" }
    }

Register-CmdAction -Key 'tcp.autotuning' `
    -Validate { param($p) return ("$($p.Level)" -in @('disabled','highlyrestricted','restricted','normal','experimental')) } `
    -Build { param($p) if($p.Level -notin @('disabled','highlyrestricted','restricted','normal','experimental')){throw 'TCP_PARAMS'}; "netsh int tcp set global autotuninglevel=$($p.Level); if (`$LASTEXITCODE -ne 0) { throw 'netsh autotuning fallo' }" } `
    -BuildRevert { param($p) "netsh int tcp set global autotuninglevel=$($p.Level); if (`$LASTEXITCODE -ne 0) { throw 'netsh autotuning fallo' }" }

Register-CmdAction -Key 'mmagent.memcompression' `
    -Validate { param($p) return (Test-ParamBoolish $p.Enabled) } `
    -Build { param($p) "Disable-MMAgent -MemoryCompression -ErrorAction Stop" } `
    -BuildRevert { param($p)
        if (Test-ParamBool $p.Enabled) { "Enable-MMAgent -MemoryCompression -ErrorAction Stop" }
        else { "Disable-MMAgent -MemoryCompression -ErrorAction Stop" }
    }

Register-CmdAction -Key 'fsutil.lastaccess' `
    -Validate { param($p) return ((Test-ParamInt $p.Value 0 3) -and (Test-ParamBoolish $p.HadValue)) } `
    -Build { param($p) "fsutil behavior set disablelastaccess 1 | Out-Null; if (`$LASTEXITCODE -ne 0) { throw 'fsutil fallo' }" } `
    -BuildRevert { param($p)
        if (Test-ParamBool $p.Captured) { "fsutil behavior set disablelastaccess $($p.Value) | Out-Null; if (`$LASTEXITCODE -ne 0) { throw 'fsutil fallo' }" }
        else { "throw 'El journal anterior no capturo el estado NTFS real. Se conserva para recuperacion manual.'" }
    }

# Reset de red del Network Rescue: no es reversible (queda journalizado como
# no reversible para que la UI nunca lo presente como tal).
Register-CmdAction -Key 'net.winsock-reset' `
    -Validate { param($p) return $true } `
    -Build { param($p) "netsh winsock reset | Out-Null; if (`$LASTEXITCODE -ne 0) { throw 'netsh winsock reset fallo' }" }

# ----------------------------------------------------------------------------
#  Ejecucion de comandos con verificacion real de errores
# ----------------------------------------------------------------------------
# Solo se invoca con comandos construidos internamente (catalogo o registro de
# acciones), nunca con texto proveniente del journal importado.
# Read-back checks are trusted code; callbacks are never read from a journal.
function Test-PowerActiveState([string]$Scheme){
    $expected=switch($Scheme){'SCHEME_MIN'{'8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'};'SCHEME_MAX'{'a1841308-3541-4fab-bc81-f71556f20b4a'};'SCHEME_CURRENT'{Get-ActivePowerSchemeGuid};default{$Scheme}}
    $actual=Get-ActivePowerSchemeGuid
    return [bool]($actual -and $expected -and $actual -eq $expected)
}
function Test-PowerIndexState($Params,[string]$SubGroup,[string]$Setting,$Ac,$Dc){
    $scheme=if($Params.Scheme){$Params.Scheme}else{'SCHEME_CURRENT'}
    $current=Get-PowerSettingIndex $SubGroup $Setting $scheme
    if($null -ne $Ac -and ($null -eq $current.Ac -or [int]$current.Ac -ne [int]$Ac)){return $false}
    if($null -ne $Dc -and ($null -eq $current.Dc -or [int]$current.Dc -ne [int]$Dc)){return $false}
    return $true
}
function Test-DnsServerState([string]$Adapter,[string[]]$Servers){
    $actual=@((Get-DnsClientServerAddress -InterfaceAlias ([WildcardPattern]::Escape($Adapter)) -AddressFamily IPv4 -ErrorAction Stop).ServerAddresses)
    return (Test-ValueEqual $actual @($Servers))
}
function Test-DnsRestoreState($Map){
    foreach($name in $Map.Keys){
        $value=ConvertTo-ParamTable $Map[$name]
        if($value.Mode -eq 'dhcp'){
            $adapter=Get-NetAdapter -Name ([WildcardPattern]::Escape($name)) -ErrorAction Stop
            $key="HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($adapter.InterfaceGuid)"
            $snapshot=Get-RegistrySnapshot $key 'NameServer'
            if($snapshot.Existed -and -not [string]::IsNullOrWhiteSpace("$($snapshot.Value)")){return $false}
        } elseif(-not (Test-DnsServerState $name @($value.Servers))){return $false}
    }
    return $true
}
function Test-NicPowerState($Map,[bool]$Revert){
    foreach($name in $Map.Keys){
        $current=Get-NetAdapterPowerManagement -Name ([WildcardPattern]::Escape($name)) -ErrorAction Stop
        $settings=ConvertTo-ParamTable $Map[$name]
        if($settings.Count -eq 0){
            if(-not $Revert -or "$($current.AllowComputerToTurnOffDevice)" -ne "$($Map[$name])"){return $false}
        } else {
            foreach($property in $settings.Keys){
                $expected=if($Revert){$settings[$property]}else{'Disabled'}
                if("$($current.$property)" -ne "$expected"){return $false}
            }
        }
    }
    return $true
}
function Test-ScheduledTaskStates($Tasks){
    foreach($item in @($Tasks)){
        $state=Get-ScheduledTaskState $item.Path
        if($state -eq 'Unknown'){return $false}
        if((Test-ParamBool $item.Enable) -eq ($state -eq 'Disabled')){return $false}
    }
    return $true
}
function Test-BcdState($Params){
    $actual="$(Get-BcdValue $Params.Name)".ToLowerInvariant()
    $expected="$($Params.Value)".ToLowerInvariant()
    if($actual -eq 'true'){$actual='yes'}elseif($actual -eq 'false'){$actual='no'}
    if($expected -eq 'true'){$expected='yes'}elseif($expected -eq 'false'){$expected='no'}
    return ($actual -eq $expected)
}
$script:CmdActions['power.setactive'].VerifyApply={param($p,$snap) Test-PowerActiveState $p.Scheme}
$script:CmdActions['power.setactive'].VerifyRevert={param($p,$snap) Test-PowerActiveState $p.Scheme}
$script:CmdActions['power.ultimate'].VerifyApply={param($p,$snap) Test-PowerActiveState $p.Created}
$script:CmdActions['power.ultimate'].VerifyRevert={param($p,$snap)
    if(-not (Test-PowerActiveState $p.Previous)){return $false}
    if($p.Created){$list=(& powercfg /list | Out-String);if($LASTEXITCODE -ne 0 -or $list -match [regex]::Escape($p.Created)){return $false}}
    return $true
}
$script:CmdActions['power.usb-suspend'].VerifyApply={param($p,$snap) Test-PowerIndexState $p '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226' 0 0}
$script:CmdActions['power.usb-suspend'].VerifyRevert={param($p,$snap) Test-PowerIndexState $p '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226' $p.Ac $p.Dc}
$script:CmdActions['power.boostmode'].VerifyApply={param($p,$snap) Test-PowerIndexState $p 'SUB_PROCESSOR' 'PERFBOOSTMODE' 2 $null}
$script:CmdActions['power.boostmode'].VerifyRevert={param($p,$snap) Test-PowerIndexState $p 'SUB_PROCESSOR' 'PERFBOOSTMODE' $p.Ac $p.Dc}
$script:CmdActions['power.core-parking'].VerifyApply={param($p,$snap) Test-PowerIndexState $p '54533251-82be-4824-96c1-47b60b740d00' '0cc5b647-c1df-4637-891a-dec35c318583' 100 $null}
$script:CmdActions['power.core-parking'].VerifyRevert={param($p,$snap) Test-PowerIndexState $p '54533251-82be-4824-96c1-47b60b740d00' '0cc5b647-c1df-4637-891a-dec35c318583' $p.Ac $p.Dc}
$script:CmdActions['power.hibernate'].VerifyApply={param($p,$snap) $v=Get-RegistrySnapshot 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled'; return [bool]($v.Existed -and [int]$v.Value -eq 0)}
$script:CmdActions['power.hibernate'].VerifyRevert={param($p,$snap)
    $v=Get-RegistrySnapshot 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled'
    if(-not $v.Existed -or [int]$v.Value -ne [int]$p.Enabled){return $false}
    $fast=Get-RegistrySnapshot 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled'
    if([int]$p.FastStartup -eq -1){return (-not $fast.Existed)}
    return [bool]($fast.Existed -and [int]$fast.Value -eq [int]$p.FastStartup)
}
$script:CmdActions['schtasks.state'].VerifyApply={param($p,$snap) Test-ScheduledTaskStates $p.Tasks}
$script:CmdActions['schtasks.state'].VerifyRevert={param($p,$snap) Test-ScheduledTaskStates $p.Tasks}
$script:CmdActions['net.rss'].VerifyApply={param($p,$snap)
    foreach($name in $p.Map.Keys){if("$((Get-NetAdapterRss -Name ([WildcardPattern]::Escape($name)) -ErrorAction Stop).Profile)" -ne 'NUMAStatic'){return $false}};return $true
}
$script:CmdActions['net.rss'].VerifyRevert={param($p,$snap)
    foreach($name in $p.Map.Keys){if("$((Get-NetAdapterRss -Name ([WildcardPattern]::Escape($name)) -ErrorAction Stop).Profile)" -ne "$($p.Map[$name])"){return $false}};return $true
}
$script:CmdActions['net.nic-powersave'].VerifyApply={param($p,$snap) Test-NicPowerState $p.Map $false}
$script:CmdActions['net.nic-powersave'].VerifyRevert={param($p,$snap) Test-NicPowerState $p.Map $true}
$script:CmdActions['net.mtu'].VerifyApply={param($p,$snap)
    foreach($name in $p.Map.Keys){$current=Get-NetIPInterface -InterfaceAlias ([WildcardPattern]::Escape($name)) -AddressFamily IPv4 -ErrorAction Stop;if($current.NlMtu -ne 1420){return $false}};return $true
}
$script:CmdActions['net.mtu'].VerifyRevert={param($p,$snap)
    foreach($name in $p.Map.Keys){$current=Get-NetIPInterface -InterfaceAlias ([WildcardPattern]::Escape($name)) -AddressFamily IPv4 -ErrorAction Stop;if($current.NlMtu -ne $p.Map[$name]){return $false}};return $true
}
$script:CmdActions['dns.set'].VerifyApply={param($p,$snap) foreach($name in $p.Map.Keys){if(-not (Test-DnsServerState $name @('1.1.1.1','8.8.8.8'))){return $false}};return $true}
$script:CmdActions['dns.set'].VerifyRevert={param($p,$snap) Test-DnsRestoreState $p.Map}
$script:CmdActions['dns.set-servers'].VerifyApply={param($p,$snap) foreach($name in $p.Adapters){if(-not (Test-DnsServerState $name @($p.Servers))){return $false}};return $true}
$script:CmdActions['dns.set-servers'].VerifyRevert={param($p,$snap) Test-DnsRestoreState $p.Map}
$script:CmdActions['time.ntp'].VerifyApply={param($p,$snap)
    $svc=Get-Service -Name w32time -ErrorAction Stop
    return [bool]($svc.Status -eq 'Running' -and $svc.StartType -eq 'Automatic' -and (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters' 'Type') -eq 'NTP' -and (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters' 'NtpServer') -eq 'time.google.com,0x1 time.cloudflare.com,0x1 pool.ntp.org,0x1')
}
$script:CmdActions['time.ntp'].VerifyRevert={param($p,$snap)
    $svc=Get-Service -Name w32time -ErrorAction Stop
    $key='HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters'
    $ns=Get-RegistrySnapshot $key 'NtpServer'
    if((Test-ParamBool $p.HadNtpServer) -ne [bool]$ns.Existed){return $false}
    if($ns.Existed -and -not (Test-ValueEqual $ns.Value $p.NtpServer)){return $false}
    return [bool]("$($svc.StartType)" -eq "$($p.StartType)" -and (($svc.Status -eq 'Running') -eq (Test-ParamBool $p.WasRunning)) -and "$(Get-RegValue $key 'Type')" -eq "$($p.Type)")
}
$script:CmdActions['cert.rootsync'].VerifyApply={param($p,$snap) $actual=@(Get-RootCertThumbprints);return (@($snap.Expected | Where-Object {$_ -notin $actual}).Count -eq 0)}
$script:CmdActions['cert.rootsync'].VerifyRevert={param($p,$snap) $actual=@(Get-RootCertThumbprints);return (@($p.Thumbs | Where-Object {$_ -in $actual}).Count -eq 0)}
$script:CmdActions['bcd.setvalue'].VerifyApply={param($p,$snap) Test-BcdState $p}
$script:CmdActions['bcd.setvalue'].VerifyRevert={param($p,$snap) Test-BcdState $p}
$script:CmdActions['tcp.autotuning'].VerifyApply={param($p,$snap) return ((Get-TcpAutotuningLevel) -eq $p.Level)}
$script:CmdActions['tcp.autotuning'].VerifyRevert={param($p,$snap) return ((Get-TcpAutotuningLevel) -eq $p.Level)}
$script:CmdActions['mmagent.memcompression'].VerifyApply={param($p,$snap) return (-not (Get-MMAgent -ErrorAction Stop).MemoryCompression)}
$script:CmdActions['mmagent.memcompression'].VerifyRevert={param($p,$snap) return ((Get-MMAgent -ErrorAction Stop).MemoryCompression -eq (Test-ParamBool $p.Enabled))}
$script:CmdActions['fsutil.lastaccess'].VerifyApply={param($p,$snap) return ((Get-FsutilLastAccessIndex) -eq 1)}
$script:CmdActions['fsutil.lastaccess'].VerifyRevert={param($p,$snap) return ((Test-ParamBool $p.Captured) -and (Get-FsutilLastAccessIndex) -eq [int]$p.Value)}


function Invoke-TweakCommand {
    param([string]$Command)
    if ([string]::IsNullOrWhiteSpace($Command)) { return @{ Ok = $false; Message = 'comando vacio' } }
    $sb = [scriptblock]::Create($Command)
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = 'Stop'
    $global:LASTEXITCODE = 0
    try {
        & $sb | Out-Null
        $code = $global:LASTEXITCODE
        if ($null -ne $code -and $code -ne 0) { return @{ Ok = $false; Message = "codigo de salida $code" } }
        return @{ Ok = $true; Message = '' }
    } catch {
        return @{ Ok = $false; Message = $_.Exception.Message }
    } finally {
        $ErrorActionPreference = $oldPref
    }
}

# ----------------------------------------------------------------------------
#  Aplicar acciones allowlist con journaling y verificacion
# ----------------------------------------------------------------------------
function Invoke-ActionCommand {
    param($Definition,[string]$Command,$Params,$Snapshot=$null,[switch]$Revert)
    $r=Invoke-TweakCommand $Command
    if(-not $r.Ok){return $r}
    $verify=if($Revert){$Definition.VerifyRevert}else{$Definition.VerifyApply}
    if($verify){
        try {
            $ErrorActionPreference='Stop'
            $verified=& $verify $Params $Snapshot
            if($verified -isnot [bool] -or -not $verified){return @{Ok=$false;Message='El comando termino pero el estado no coincide con lo solicitado'}}
        } catch {return @{Ok=$false;Message="No se pudo verificar el estado: $($_.Exception.Message)"}}
    }
    return @{Ok=$true;Message=''}
}

function Invoke-TweakCmd {
    param(
        [Parameter(Mandatory)][string]$TweakId,
        [Parameter(Mandatory)][string]$Action,
        [hashtable]$ApplyParams = @{},
        $RevertParams = $null,
        [switch]$NoRevert
    )
    $def = $script:CmdActions[$Action]
    if (-not $def) { throw "Accion no permitida: $Action" }
    Assert-ActionContract -TweakId $TweakId -Action $Action
    $ap = ConvertTo-ParamTable $ApplyParams
    $rp = if ($null -ne $RevertParams) { ConvertTo-ParamTable $RevertParams } else { $null }

    # Validar la reversion ANTES de tocar el sistema: si no, el cambio podria
    # quedar aplicado sin forma de deshacerse.
    if ($null -ne $rp -and $def.Validate -and -not (& $def.Validate $rp)) {
        throw "Parametros de reversion invalidos para $Action"
    }
    if (-not $NoRevert -and $null -eq $rp -and -not $def.PostSnapshot) {
        throw "Faltan parametros de reversion para $Action"
    }

    if($Action -eq 'dns.set-servers'){
        if(-not $rp -or @($ap.Adapters).Count -ne @($rp.Map.Keys).Count -or @($ap.Adapters | Where-Object { -not $rp.Map.ContainsKey($_) }).Count -gt 0){throw 'Los adaptadores DNS no coinciden con el snapshot original'}
    }
    $snap = $null
    if ($def.PreSnapshot) { $snap = & $def.PreSnapshot $ap }
    $cmd = & $def.Build $ap $snap
    if ($cmd -is [array]) { $cmd = $cmd -join '; ' }
    if ([string]::IsNullOrWhiteSpace($cmd)) { throw "Accion sin comando: $Action" }

    # JOURNALING TRANSACCIONAL: registrar la intencion ANTES de mutar. Si el
    # proceso muere a mitad, la reversion sigue disponible. Si el apply falla,
    # se compensa y la entrada se retira solo si la compensacion tuvo exito.
    #  - PostSnapshot (p.ej. cert.rootsync): SIEMPRE una entrada PENDING nueva
    #    por ejecucion (reapply no comparte delta con la anterior).
    #  - No reversible (winsock reset): entrada registrada ANTES de ejecutar.
    #  - Resto: entrada con el estado previo ANTES de ejecutar.
    $addedId = $null
    $pendingId = $null
    if ($def.PostSnapshot) {
        $pendingId = Add-JournalEntry @{ TweakId = $TweakId; Kind = 'cmd'; Action = $Action; Pending = $true; Before = $snap }
    } elseif ($NoRevert) {
        $addedId = Add-JournalEntry @{ TweakId = $TweakId; Kind = 'cmd'; Action = $Action; Params = @{}; Reversible = $false }
    } elseif ($null -ne $rp) {
        if ($rp.ContainsKey('Thumbs') -and @($rp['Thumbs']).Count -eq 0) {
            $rp = $null
        } else {
            $addedId = Add-JournalEntry @{ TweakId = $TweakId; Kind = 'cmd'; Action = $Action; Params = $rp; Reversible = $true }
        }
    }

    $r = Invoke-ActionCommand -Definition $def -Command $cmd -Params $ap -Snapshot $snap
    if (-not $r.Ok) {
        Write-Log "cmd [$TweakId] fallo: $($r.Message)" 'ERROR'
        $rollbackOk = $false
        if ($def.PostSnapshot) {
            # Deshacer el delta real con el recuperador de la accion.
            try {
                $rpNow = ConvertTo-ParamTable (& $def.Recover $snap)
                if ($rpNow -and $def.Validate -and (& $def.Validate $rpNow) -and @($rpNow['Thumbs']).Count -gt 0) {
                    $revCmd = & $def.BuildRevert $rpNow
                    if ($revCmd -is [array]) { $revCmd = $revCmd -join '; ' }
                    $rollbackOk = (Invoke-ActionCommand -Definition $def -Command $revCmd -Params $rpNow -Revert).Ok
                } elseif ($rpNow -and (-not $def.Validate -or (& $def.Validate $rpNow)) -and $rpNow.ContainsKey('Thumbs') -and @($rpNow.Thumbs).Count -eq 0) {
                    $rollbackOk = $true
                } else { $rollbackOk = $false }
            } catch { $rollbackOk = $false }
        } elseif ($null -ne $rp) {
            $revCmd = & $def.BuildRevert $rp
            if ($revCmd -is [array]) { $revCmd = $revCmd -join '; ' }
            $rollbackOk = (Invoke-ActionCommand -Definition $def -Command $revCmd -Params $rp -Revert).Ok
        } else { $rollbackOk = $true }
        if ($rollbackOk) {
            if ($addedId -and -not $NoRevert) { Remove-JournalEntryById -Id $addedId -TweakId $TweakId }
            if ($pendingId) { Remove-JournalEntryById -Id $pendingId -TweakId $TweakId }
        }
        if ($NoRevert -and $addedId) { Write-Log "cmd [$TweakId] fallo (sin reversion automatica); el intento queda en el journal." 'WARN' }
        elseif ($rollbackOk) { Write-Log "cmd [$TweakId] rollback completado (estado original restaurado)." 'OK' }
        else { Write-Log "cmd [$TweakId] rollback FALLO; la entrada queda en el journal para reintentar." 'ERROR' }
        throw "No se pudo aplicar $TweakId : $($r.Message)"
    }

    if ($def.PostSnapshot) {
        $rp = ConvertTo-ParamTable (& $def.PostSnapshot $snap $ap)
        if ($def.Validate -and -not (& $def.Validate $rp)) {
            throw "Estado de reversion invalido para $Action; se conserva la entrada pendiente para recuperar."
        }
        if ($pendingId) {
            if ($null -eq $rp -or ($rp.ContainsKey('Thumbs') -and @($rp['Thumbs']).Count -eq 0)) {
                Remove-JournalEntryById -Id $pendingId -TweakId $TweakId
                Write-Log "cmd [$TweakId] aplicado via $Action sin cambios netos que revertir." 'INFO'
            } else {
                Update-JournalEntry -Id $pendingId -Changes @{ Pending = $false; Params = $rp } | Out-Null
                Write-Log "cmd [$TweakId] aplicado via $Action" 'INFO'
            }
        }
        return
    }

    if ($NoRevert) {
        Write-Log "cmd [$TweakId] aplicado via $Action (sin reversion automatica)" 'WARN'
        return
    }
    if ($null -eq $rp) {
        Write-Log "cmd [$TweakId] aplicado via $Action, sin estado de reversion (no journalizado)." 'WARN'
        return
    }
    Write-Log "cmd [$TweakId] aplicado via $Action" 'INFO'
}

# ----------------------------------------------------------------------------
#  Deteccion de hardware
# ----------------------------------------------------------------------------
function Get-HardwareInfo {
    $cpu = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
    $system = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    $gpu = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch 'Basic|Remote|Meta' } | ForEach-Object Name)
    $chassis = @((Get-CimInstance Win32_SystemEnclosure -ErrorAction SilentlyContinue).ChassisTypes)
    $isLaptopChassis = @($chassis | Where-Object { $_ -in @(8,9,10,11,12,14,30,31,32) }).Count -gt 0
    $isLaptopBattery = $null -ne (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
    $activeNic = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object Status -eq 'Up' | Select-Object -First 1
    $cpuName = if ($cpu.Name) { "$($cpu.Name)".Trim() } else { 'Unknown' }
    [pscustomobject]@{
        CPU=$cpuName; IsAMD=($cpuName -match 'AMD|Ryzen'); IsIntel=($cpuName -match 'Intel')
        GPUs=$gpu
        HasNvidia=(@($gpu | Where-Object { $_ -match 'NVIDIA' }).Count -gt 0)
        HasAMDGpu=(@($gpu | Where-Object { $_ -match 'Radeon|AMD' }).Count -gt 0)
        RamGB=[math]::Round($system.TotalPhysicalMemory/1GB)
        IsLaptop=($isLaptopChassis -or $isLaptopBattery)
        ActiveNIC=$(if ($activeNic) { $activeNic.InterfaceDescription } else { 'Unknown' })
        IsWifi=($activeNic -and $activeNic.InterfaceDescription -match 'Wireless|Wi-Fi|802.11')
        Build=$os.BuildNumber; OS=$os.Caption
        Available=($null -ne $cpu -and $null -ne $system -and $null -ne $os)
    }
}

# ============================================================
#  TAREAS EN SEGUNDO PLANO (runspaces, no bloquean la GUI)
# ============================================================
# Patron: la GUI crea un hashtable sincronizado ($store), lanza la tarea con
# Start-BackgroundTask y un DispatcherTimer lee $store sin tocar hilos.
$script:BgTasks = @()

function Stop-BackgroundTasks {
    foreach ($task in @($script:BgTasks)) {
        try { if (-not $task.Handle.IsCompleted) { $task.PS.Stop() }; $task.PS.EndInvoke($task.Handle) | Out-Null } catch {}
        try { $task.PS.Dispose(); $task.Runspace.Dispose() } catch {}
    }
    $script:BgTasks=@()
}

function Start-BackgroundTask {
    param([scriptblock]$Script, $Store)
    $pending=@()
    foreach($task in @($script:BgTasks)){
        if($task.Handle.IsCompleted){
            try { $task.PS.EndInvoke($task.Handle) | Out-Null } catch {}
            $task.PS.Dispose(); $task.Runspace.Dispose()
        } else { $pending+=,$task }
    }
    $script:BgTasks=$pending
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
        IntPtr pCommand = Marshal.AllocHGlobal(sizeof(int));
        try {
            Marshal.WriteInt32(pCommand, 4);
            UInt32 status = NtSetSystemInformation(80, pCommand, sizeof(int));
            if (status != 0) throw new InvalidOperationException("Standby purge failed (NTSTATUS 0x" + status.ToString("X8") + ")");
        } finally { Marshal.FreeHGlobal(pCommand); }
    }
}
"@ -ErrorAction SilentlyContinue
}

function Get-RamStats {
    try {
        $os = Get-CimInstance Win32_OperatingSystem -Property FreePhysicalMemory,TotalVisibleMemorySize -ErrorAction SilentlyContinue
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
    [MemoryManager]::PurgeStandby()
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
    param([ValidateRange(1,3650)][int]$Days=30,$CancellationState=$null)
    $cut=(Get-Date).AddDays(-$Days);[long]$bytes=0;$n=0;$failed=0;$skipped=0;$cancelled=$false
    $files=New-Object 'System.Collections.Generic.List[object]'
    $directories=@()
    if(-not (Test-CleanerReparsePath $script:LogDir)){
        foreach($file in @(Get-ChildItem -LiteralPath $script:LogDir -File -Force -ErrorAction SilentlyContinue)){
            if($file.Name -like 'session_*.log' -and $file.LastWriteTime -lt $cut -and $file.FullName -ne $script:LogFile -and -not ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){$files.Add($file)}
        }
    }
    if(-not (Test-CleanerReparsePath $script:BackupDir)){
        $backups=@(Get-ChildItem -LiteralPath $script:BackupDir -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^reg_\d{8}_\d{6}$' -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } | Sort-Object LastWriteTime -Descending)
        # Preserve the newest backup, and never recurse into an unexpected layout.
        foreach($directory in @($backups | Select-Object -Skip 1)){
            if($directory.LastWriteTime -ge $cut){continue}
            $children=@(Get-ChildItem -LiteralPath $directory.FullName -Force -ErrorAction Stop)
            if(@($children | Where-Object {$_.PSIsContainer -or ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $_.LastWriteTime -ge $cut -or $_.Extension -ne '.reg'}).Count -gt 0){$skipped++;continue}
            foreach($file in $children){$files.Add($file)}
            $directories+=,$directory
        }
    }
    if($CancellationState){$CancellationState.Total=$files.Count}
    foreach($file in $files){
        if($CancellationState -and $CancellationState.CancelRequested){$cancelled=$true;break}
        if($CancellationState){$CancellationState.CurrentId=$file.Name;$CancellationState.Completed=$n+$failed}
        try {
            if(Test-CleanerReparsePath $file.FullName){throw 'Ruta redirigida: omitida'}
            Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
            if(Test-Path -LiteralPath $file.FullName){throw 'El archivo sigue presente'}
            $n++;$bytes+=$file.Length
        } catch {$failed++}
    }
    if(-not $cancelled){
        foreach($directory in $directories){
            try {
                $resolved=[IO.Path]::GetFullPath($directory.FullName)
                if([IO.Path]::GetDirectoryName($resolved) -ne [IO.Path]::GetFullPath($script:BackupDir).TrimEnd('\') -or (Test-CleanerReparsePath $resolved)){continue}
                if(@(Get-ChildItem -LiteralPath $resolved -Force -ErrorAction Stop).Count -eq 0){Remove-Item -LiteralPath $resolved -Force -ErrorAction Stop}
            } catch {$failed++}
        }
    }
    Write-Log "Mantenimiento: $n archivos eliminados; $failed errores; $skipped copias conservadas por formato inesperado" $(if($failed){'WARN'}else{'INFO'})
    return @{Items=$n;Bytes=$bytes;Failed=$failed;Skipped=$skipped;Cancelled=$cancelled}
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
    $firefox = Join-Path $env:LOCALAPPDATA 'Mozilla\Firefox\Profiles'
    $ffRoots = @(if (Test-Path -LiteralPath $firefox) {
        Get-ChildItem -LiteralPath $firefox -Directory -ErrorAction SilentlyContinue |
            Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
            ForEach-Object { Join-Path $_.FullName 'cache2' }
    })
    return @{
        'win-temp' = @($env:TEMP, (Join-Path $env:WINDIR 'Temp'))
        'win-prefetch' = @((Join-Path $env:WINDIR 'Prefetch'))
        'chrome-cache' = @((Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data\Default\Cache\Cache_Data'))
        'firefox-cache' = $ffRoots
        'edge-cache' = @((Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data\Default\Cache\Cache_Data'))
        'brave-cache' = @((Join-Path $env:LOCALAPPDATA 'BraveSoftware\Brave-Browser\User Data\Default\Cache\Cache_Data'))
    }
}

function Test-CleanerReparsePath {
    param([string]$Path)
    $current = [IO.Path]::GetFullPath($Path)
    while ($current) {
        if (Test-Path -LiteralPath $current) {
            if ((Get-Item -LiteralPath $current -Force -ErrorAction Stop).Attributes -band [IO.FileAttributes]::ReparsePoint) { return $true }
        }
        $current = [IO.Path]::GetDirectoryName($current)
    }
    return $false
}

function Get-CleanerFiles {
    param([string[]]$Items)
    $paths = Get-CleanerPaths
    $seen = @{}
    $cutoff = (Get-Date).AddDays(-1)
    foreach ($item in @($Items | Select-Object -Unique)) {
        if ($item -eq 'win-recycle') { continue }
        if (-not $paths.ContainsKey($item)) { throw "Categoria de limpieza desconocida: $item" }
        foreach ($rootPath in $paths[$item]) {
            if ([string]::IsNullOrWhiteSpace($rootPath) -or -not (Test-Path -LiteralPath $rootPath -PathType Container)) { continue }
            $rootPath = [IO.Path]::GetFullPath($rootPath).TrimEnd('\')
            if ($rootPath -eq [IO.Path]::GetPathRoot($rootPath).TrimEnd('\')) { throw 'No se permite limpiar una unidad completa' }
            if (Test-CleanerReparsePath $rootPath) { continue }
            $pending = New-Object 'System.Collections.Generic.Stack[string]'
            $pending.Push($rootPath)
            while ($pending.Count -gt 0) {
                $dir = $pending.Pop()
                foreach ($file in @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)) {
                    if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                    $full = $file.FullName
                    # Preserve the running app, its recovery data and all signing keys.
                    $appRoot = [IO.Path]::GetFullPath($script:Root).TrimEnd('\')
                    if ($full.Equals($appRoot, [StringComparison]::OrdinalIgnoreCase) -or $full.StartsWith($appRoot + '\', [StringComparison]::OrdinalIgnoreCase)) { continue }
                    if ($file.PSIsContainer) { $pending.Push($full); continue }
                    if ($file.LastWriteTime -gt $cutoff -or $seen.ContainsKey($full)) { continue }
                    $seen[$full] = $true
                    $file
                }
            }
        }
    }
}

function Get-CleanerAnalysis([string[]]$Items) {
    $sum = (Get-CleanerFiles $Items | Measure-Object -Property Length -Sum).Sum
    if ($null -eq $sum) { return [long]0 }
    return [long]$sum
}

function Invoke-Cleaner {
    param([string[]]$Items,$CancellationState=$null)
    $files = @(Get-CleanerFiles $Items)
    $deleted = 0; $failed = 0; [long]$bytes = 0; $cancelled=$false
    if($CancellationState){$CancellationState.Total=$files.Count}
    foreach ($file in $files) {
        if($CancellationState -and $CancellationState.CancelRequested){$cancelled=$true;break}
        if($CancellationState){$CancellationState.Completed=$deleted+$failed;$CancellationState.CurrentId=$file.Name}
        try {
            # Recheck ancestors immediately before deleting; never recurse through links.
            if (Test-CleanerReparsePath $file.FullName) { throw 'Ruta redirigida: omitida' }
            Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
            if (Test-Path -LiteralPath $file.FullName) { throw 'El archivo sigue presente' }
            $deleted++; $bytes += $file.Length
        } catch { $failed++; Write-Log "Cleaner: $($file.FullName): $($_.Exception.Message)" 'WARN' }
    }
    $recycle = $false
    if (-not $cancelled -and $Items -contains 'win-recycle') {
        if($CancellationState -and $CancellationState.CancelRequested){ $cancelled=$true }
        else {
        try { Clear-RecycleBin -Force -ErrorAction Stop; $recycle = $true }
        catch { $failed++; Write-Log "Papelera: $($_.Exception.Message)" 'WARN' }
    }
        }
    return [pscustomobject]@{ Ok=($failed -eq 0 -and -not $cancelled); Deleted=$deleted; Failed=$failed; Bytes=$bytes; RecycleBin=$recycle; Cancelled=$cancelled }
}
