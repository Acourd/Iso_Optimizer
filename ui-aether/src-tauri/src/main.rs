#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::ffi::{c_char, c_void, OsStr};
use std::os::windows::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::Command;
use tauri::Manager;

const CREATE_NO_WINDOW: u32 = 0x08000000;
const JSON_MARKER: &str = "__ISO_JSON__";

fn encode_base64_bytes(bytes: &[u8]) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let b0 = chunk[0] as u32;
        let b1 = if chunk.len() > 1 { chunk[1] as u32 } else { 0 };
        let b2 = if chunk.len() > 2 { chunk[2] as u32 } else { 0 };
        let triple = (b0 << 16) | (b1 << 8) | b2;
        out.push(TABLE[((triple >> 18) & 0x3F) as usize] as char);
        out.push(TABLE[((triple >> 12) & 0x3F) as usize] as char);
        out.push(if chunk.len() > 1 {
            TABLE[((triple >> 6) & 0x3F) as usize] as char
        } else {
            '='
        });
        out.push(if chunk.len() > 2 {
            TABLE[(triple & 0x3F) as usize] as char
        } else {
            '='
        });
    }
    out
}

fn encode_ps_utf16le_base64(script: &str) -> String {
    let mut bytes = Vec::with_capacity(script.len() * 2);
    for unit in script.encode_utf16() {
        bytes.extend_from_slice(&unit.to_le_bytes());
    }
    encode_base64_bytes(&bytes)
}

fn extract_json_from_stdout(stdout: &str) -> Result<Value, String> {
    let trimmed = stdout.trim();
    let json_str = if let Some(idx) = trimmed.rfind(JSON_MARKER) {
        trimmed[idx + JSON_MARKER.len()..].trim()
    } else {
        trimmed
    };
    serde_json::from_str(json_str)
        .map_err(|e| format!("Error leyendo JSON del motor: {} (raw: {})", e, json_str))
}

fn validate_nip_filename(filename: &str) -> Result<&str, String> {
    if filename.is_empty()
        || filename.trim() != filename
        || filename.contains('/')
        || filename.contains('\\')
        || filename.contains("..")
        || filename.contains(':')
        || filename.contains('\0')
    {
        return Err("Nombre de archivo .nip invalido.".to_string());
    }
    let path = Path::new(filename);
    if path.file_name() != Some(OsStr::new(filename)) {
        return Err("Nombre de archivo .nip invalido.".to_string());
    }
    match path.extension().and_then(|e| e.to_str()) {
        Some(ext) if ext.eq_ignore_ascii_case("nip") => Ok(filename),
        _ => Err("Solo se permiten perfiles con extension .nip.".to_string()),
    }
}

fn is_valid_engine_root(dir: &Path) -> bool {
    let core = dir.join("Engine").join("Core.ps1");
    let contracts = dir.join("Engine").join("Contracts.json");
    let core_ok = std::fs::symlink_metadata(&core)
        .map(|m| m.is_file())
        .unwrap_or(false);
    let contracts_ok = std::fs::symlink_metadata(&contracts)
        .map(|m| m.is_file())
        .unwrap_or(false);
    core_ok && contracts_ok
}

fn find_project_root() -> Result<PathBuf, String> {
    if let Ok(exe) = std::env::current_exe() {
        if let Some(exe_dir) = exe.parent() {
            if is_valid_engine_root(exe_dir) {
                return Ok(exe_dir.to_path_buf());
            }
            // Only allow walking parent dirs in test/debug builds (e.g. target/debug/deps)
            if cfg!(any(test, debug_assertions)) {
                let mut cur = exe_dir.parent().map(|p| p.to_path_buf());
                while let Some(dir) = cur {
                    if is_valid_engine_root(&dir) {
                        return Ok(dir);
                    }
                    cur = dir.parent().map(|p| p.to_path_buf());
                }
            }
        }
    }
    if cfg!(any(test, debug_assertions)) {
        if let Ok(cwd) = std::env::current_dir() {
            let mut cur = Some(cwd);
            while let Some(dir) = cur {
                if is_valid_engine_root(&dir) {
                    return Ok(dir);
                }
                cur = dir.parent().map(|p| p.to_path_buf());
            }
        }
    }
    Err("No se encontro un directorio de instalacion valido con Engine\\Core.ps1 y Engine\\Contracts.json junto al ejecutable.".to_string())
}

fn clean_ps_stderr(raw: &str) -> String {
    let trimmed = raw.trim();
    if !trimmed.contains("<Objs") && !trimmed.contains("#< CLIXML") {
        return trimmed.to_string();
    }
    let mut err_lines = Vec::new();
    let marker = "S=\"Error\">";
    let mut rest = trimmed;
    while let Some(idx) = rest.find(marker) {
        let after = &rest[idx + marker.len()..];
        if let Some(end) = after.find("</S>") {
            let chunk = after[..end]
                .replace("_x000D__x000A_", " ")
                .replace("_x000A_", " ")
                .replace("_x000D_", " ")
                .replace("&lt;", "<")
                .replace("&gt;", ">")
                .replace("&amp;", "&")
                .trim()
                .to_string();
            if !chunk.is_empty()
                && !chunk.starts_with('+')
                && !chunk.starts_with("En ")
                && !chunk.starts_with("At ")
            {
                err_lines.push(chunk);
            }
            rest = &after[end + 4..];
        } else {
            break;
        }
    }
    if err_lines.is_empty() {
        return "Error ejecutando el motor PowerShell.".to_string();
    }
    let joined = err_lines.join(" | ");
    if joined.chars().count() > 260 {
        format!("{}...", joined.chars().take(260).collect::<String>())
    } else {
        joined
    }
}

fn run_ps_json_with_payload(
    root: &Path,
    script: &str,
    payload_json: Option<&str>,
) -> Result<Value, String> {
    let wrapped = format!(
        "$ErrorActionPreference='Stop'; [Console]::OutputEncoding=[System.Text.Encoding]::UTF8; Set-Location -LiteralPath '{}';\n{}",
        root.display().to_string().replace('\'', "''"),
        script
    );
    let encoded = encode_ps_utf16le_base64(&wrapped);
    let mut cmd = Command::new("powershell.exe");
    cmd.args([
        "-NoProfile",
        "-NonInteractive",
        "-ExecutionPolicy",
        "Bypass",
        "-EncodedCommand",
        &encoded,
    ])
    .creation_flags(CREATE_NO_WINDOW);
    if let Some(json_str) = payload_json {
        cmd.env("ISO_PAYLOAD_B64", encode_base64_bytes(json_str.as_bytes()));
    }
    let output = cmd
        .output()
        .map_err(|e| format!("Error ejecutando PowerShell: {}", e))?;

    let stdout = String::from_utf8_lossy(&output.stdout).trim().to_string();
    let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();

    if !output.status.success() {
        return Err(if !stderr.is_empty() {
            clean_ps_stderr(&stderr)
        } else {
            format!("PowerShell salio con codigo {:?}", output.status.code())
        });
    }

    extract_json_from_stdout(&stdout)
}

fn run_ps_json(root: &Path, script: &str) -> Result<Value, String> {
    run_ps_json_with_payload(root, script, None)
}

fn validate_tweak_id(id: &str) -> Result<(), String> {
    if id.is_empty()
        || id.len() > 80
        || !id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '-' | '_'))
    {
        return Err(format!("ID de contrato no valido: {}", id));
    }
    Ok(())
}

fn build_load_initial_data_script() -> &'static str {
    r#"
. .\Engine\Core.ps1
. .\Engine\Catalog.ps1
. .\Engine\Planning.ps1
. .\Engine\Gaming.ps1
$journalEntries = @()
try { $journalEntries = @(Get-Journal) } catch {}
$appliedSet = @{}
foreach($j in $journalEntries){ if($j.TweakId){ $appliedSet[[string]$j.TweakId] = $true } }

$tweaks = @($script:Catalog | ForEach-Object {
    [ordered]@{
        id = [string]$_.Id
        name = [string]$_.Name
        nameEn = [string]$_.Name_EN
        category = [string]$_.Category
        categoryEn = [string]$_.Category_EN
        risk = [string]$_.Risk
        hardware = [string]$_.Hardware
        why = [string]$_.Why
        whyEn = [string]$_.Why_EN
        informational = [bool]$_.Informational
        applied = $appliedSet.ContainsKey([string]$_.Id)
    }
})

$manualLib = Join-Path $PWD 'Profiles\library_local.json'
$lib = Get-GameLibrary -ManualFile $manualLib
$gpuPrefsPath = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
$gpuPrefsProps = $null
if(Test-Path -LiteralPath $gpuPrefsPath){
    try { $gpuPrefsProps = Get-ItemProperty -LiteralPath $gpuPrefsPath -ErrorAction SilentlyContinue } catch {}
}
$games = @($lib.Games | Where-Object { $_ } | ForEach-Object {
    $gName = [string]$_.Name
    $gExe = [string]$_.Executable
    $gDir = [string]$_.InstallDir
    $leaf = if($gExe){ [System.IO.Path]::GetFileName($gExe) } else { '' }
    $targetExe = $leaf
    $targetPath = $gExe
    if($leaf -ieq 'VALORANT.exe' -or $gName -match '(?i)valorant'){
        $targetExe = 'VALORANT-Win64-Shipping.exe'
        if($gDir){
            $ship = Join-Path $gDir 'ShooterGame\Binaries\Win64\VALORANT-Win64-Shipping.exe'
            if(Test-Path -LiteralPath $ship -PathType Leaf){ $targetPath = $ship }
        }
    }
    $isOpt = $false
    if($targetExe){
        $bkFile = Join-Path $PWD ("Profiles\GameBackups\$targetExe.json")
        if(Test-Path -LiteralPath $bkFile -PathType Leaf){
            $isOpt = $true
        }
    }
    [ordered]@{
        key = [string]$_.Key
        name = $gName
        platform = [string]$_.Platform
        executable = $gExe
        installDir = $gDir
        optimized = [bool]$isOpt
    }
})

$presets = [ordered]@{}
foreach($p in @('uso_general','gaming_competitivo','streaming','avanzado')){
    $pp = Join-Path $PWD "Profiles\$p.json"
    if(Test-Path -LiteralPath $pp){
        $parsedPreset = Get-Content -LiteralPath $pp -Raw -Encoding UTF8 | ConvertFrom-Json
        $presets[$p] = @($parsedPreset | ForEach-Object { [string]$_ } | Where-Object { $_ })
    }
}

$nips = @()
$nipDir = Join-Path $PWD 'Profiles\NIP'
if(Test-Path -LiteralPath $nipDir){
    $nips = @(Get-ChildItem -LiteralPath $nipDir -Filter '*.nip' -File | Sort-Object Name | ForEach-Object {
        [ordered]@{ name = $_.Name; sizeKb = [math]::Round($_.Length / 1KB, 1) }
    })
}

$hw = Get-HardwareInfo
$powerState = 'Unknown'
try { $powerState = [string](Get-AcPowerState) } catch {}
$refreshHz = 60
$refreshRates = @(60)
try {
    $hzVals = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue |
        Where-Object { $_.CurrentRefreshRate -and [int]$_.CurrentRefreshRate -ge 30 } |
        ForEach-Object { [int]$_.CurrentRefreshRate } |
        Sort-Object -Descending -Unique)
    if($hzVals.Count -gt 0){
        $refreshRates = @($hzVals)
        $refreshHz = [int]$hzVals[0]
    }
} catch {}
$activePowerGuid = ''
$activePowerName = ''
$installedPowerPlans = @()
try {
    $apOut = (powercfg /getactivescheme 2>$null | Out-String).Trim()
    if($apOut -match '([0-9a-fA-F-]{36})\s*\((.+)\)'){
        $activePowerGuid = $Matches[1].ToLowerInvariant()
        $activePowerName = $Matches[2].Trim()
    }
    $listLines = @(powercfg /list 2>$null)
    $planList = New-Object 'System.Collections.Generic.List[object]'
    foreach($ln in $listLines){
        $s = [string]$ln
        if($s -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\s*\(([^)]+)\)'){
            $g = $Matches[1].ToLowerInvariant()
            $n = $Matches[2].Trim()
            $isAct = ($s -match '\*\s*$') -or ($g -eq $activePowerGuid)
            $isProt = ($g -eq '381b4222-f694-41f0-9685-ff5bb260df2e')
            $planList.Add([ordered]@{ guid = $g; name = $n; active = [bool]$isAct; protected = [bool]$isProt })
        }
    }
    $installedPowerPlans = @($planList.ToArray())
} catch {}
$res = [ordered]@{
    isAdmin = (Test-Admin)
    hardware = [ordered]@{
        cpu = [string]$hw.CPU
        gpus = @($hw.GPUs | Where-Object { $_ })
        ramGb = [int]$hw.RamGB
        isLaptop = [bool]$hw.IsLaptop
        hasNvidia = [bool]$hw.HasNvidia
        hasAmd = [bool]$hw.HasAMDGpu
        isAmdCpu = [bool]$hw.IsAMD
        isIntelCpu = [bool]$hw.IsIntel
        build = [string]$hw.Build
        powerState = [string]$powerState
        refreshHz = [int]$refreshHz
        refreshRates = @($refreshRates)
    }
    activePowerPlan = [ordered]@{
        guid = $activePowerGuid
        name = $activePowerName
    }
    installedPowerPlans = $installedPowerPlans
    tweaks = $tweaks
    games = $games
    presets = $presets
    nips = $nips
    appliedCount = $appliedSet.Count
}
Write-Output ("__ISO_JSON__" + ($res | ConvertTo-Json -Depth 6 -Compress))
"#
}

fn build_tweak_ids_payload(ids: &[String]) -> Result<String, String> {
    for id in ids {
        validate_tweak_id(id)?;
    }
    serde_json::to_string(ids).map_err(|e| e.to_string())
}

const APPLY_TWEAKS_SCRIPT: &str = r#"
. .\Engine\Core.ps1
. .\Engine\Catalog.ps1
. .\Engine\Planning.ps1
$rawJson = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($env:ISO_PAYLOAD_B64))
$parsedIds = $rawJson | ConvertFrom-Json
$ids = @($parsedIds | ForEach-Object { [string]$_ } | Where-Object { $_ } | Select-Object -Unique)
$okCount = 0; $skipCount = 0; $failCount = 0; $msgs = @()
try {
    if($ids.Count -eq 0){ throw 'Seleccion vacia' }
    if(@(Get-Journal | Where-Object TweakId -eq 'util-game-session').Count){ throw 'Deten primero la sesion de juego activa.' }
    $byId = @{}
    foreach($t in $script:Catalog){ $byId[$t.Id] = $t }
    foreach($id in $ids){
        if(-not $byId.ContainsKey($id) -or $byId[$id].Informational){ throw ("Ajuste no aplicable: " + $id) }
    }
    $policyCtx = Get-CompatibilityContext
    $plan = New-OptimizationPlan -Ids $ids -Context $policyCtx
    Assert-OptimizationPlan $plan
    foreach($tweak in @($script:Catalog | Where-Object { $_.Id -in $ids })){
        if($policyCtx.Hardware.IsLaptop){ $policyCtx.Power = Get-AcPowerState }
        $elig = Get-TweakEligibility $tweak $policyCtx
        if(-not $elig.Allowed){
            $failCount++
            $msgs += ("Bloqueado " + $tweak.Id + ": " + ($elig.Reasons -join ', '))
            continue
        }
        $tx = Invoke-TweakTransaction -TweakId $tweak.Id -Apply $tweak.Apply -ApplyArgs @($tweak.Id)
        if($tx -and $tx.Ok -and $tx.Skipped){
            $skipCount++
            $msgs += ("Sin cambios: " + $tweak.Id)
        } elseif($tx -and $tx.Ok){
            $okCount++
            $msgs += ("OK: " + $tweak.Id)
        } else {
            $failCount++
            $errText = if($tx -and $tx.Error){ $tx.Error } else { 'Error desconocido' }
            $msgs += ("Error " + $tweak.Id + ": " + $errText)
        }
    }
} catch {
    $failCount = [math]::Max(1, $ids.Count - $okCount - $skipCount)
    $msgs += $_.Exception.Message
}
$out = [ordered]@{
    ok = ($failCount -eq 0 -and ($okCount -gt 0 -or $skipCount -gt 0))
    applied = $okCount
    skipped = $skipCount
    failed = $failCount
    messages = @($msgs)
}
Write-Output ("__ISO_JSON__" + ($out | ConvertTo-Json -Depth 4 -Compress))
"#;

const REVERT_TWEAKS_SCRIPT: &str = r#"
. .\Engine\Core.ps1
. .\Engine\Catalog.ps1
$rawJson = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($env:ISO_PAYLOAD_B64))
$parsedIds = $rawJson | ConvertFrom-Json
$ids = @($parsedIds | ForEach-Object { [string]$_ } | Where-Object { $_ } | Select-Object -Unique)
$reverted = 0; $failed = 0; $pending = 0; $ok = $false; $msgs = @()
try {
    if($ids.Count -eq 0){ throw 'Seleccion vacia' }
    $entries = @(Get-Journal | Where-Object { $_.TweakId -in $ids })
    if($entries.Count -eq 0){ throw 'Ninguno de los ajustes seleccionados esta aplicado en el journal.' }
    $res = Restore-SelectedTweaks -TweakIds $ids
    $reverted = [int]$res.Reverted
    $failed = [int]$res.Failed
    $pending = [int]$res.Pending
    $ok = [bool]$res.Ok
    if($ok){
        $msgs += ("Revertidas " + $reverted + " entrada(s) del journal.")
    } else {
        $msgs += ("Reversion incompleta: " + $reverted + " revertida(s), " + $failed + " fallo(s), " + $pending + " pendiente(s).")
    }
} catch {
    $failed = [math]::Max(1, $ids.Count)
    $msgs += $_.Exception.Message
}
$out = [ordered]@{
    ok = $ok
    applied = $reverted
    reverted = $reverted
    failed = $failed
    pending = $pending
    messages = @($msgs)
}
Write-Output ("__ISO_JSON__" + ($out | ConvertTo-Json -Depth 4 -Compress))
"#;

#[tauri::command]
async fn load_initial_data() -> Result<Value, String> {
    tauri::async_runtime::spawn_blocking(|| {
        let root = find_project_root()?;
        run_ps_json(&root, build_load_initial_data_script())
    })
    .await
    .map_err(|e| e.to_string())?
}

#[derive(Deserialize)]
struct IdsPayload {
    ids: Vec<String>,
}

#[tauri::command]
async fn apply_tweaks(payload: IdsPayload) -> Result<Value, String> {
    let payload_json = build_tweak_ids_payload(&payload.ids)?;
    tauri::async_runtime::spawn_blocking(move || {
        let root = find_project_root()?;
        run_ps_json_with_payload(&root, APPLY_TWEAKS_SCRIPT, Some(&payload_json))
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn revert_tweaks(payload: IdsPayload) -> Result<Value, String> {
    let payload_json = build_tweak_ids_payload(&payload.ids)?;
    tauri::async_runtime::spawn_blocking(move || {
        let root = find_project_root()?;
        run_ps_json_with_payload(&root, REVERT_TWEAKS_SCRIPT, Some(&payload_json))
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn create_restore_point() -> Result<Value, String> {
    tauri::async_runtime::spawn_blocking(|| {
        let root = find_project_root()?;
        let script = r#"
. .\Engine\Core.ps1
$ok = $false; $msg = ''
if (-not (Test-Admin)) {
    $msg = 'Se requieren permisos de administrador para crear un punto de restauracion.'
} else {
    $ok = [bool](New-RestorePointSafe -Description 'ISOMETRY Protocol Backup')
    if ($ok) {
        $msg = 'Punto de restauracion creado y verificado correctamente.'
    } else {
        $msg = 'Windows no creo el punto de restauracion (limite de frecuencia de 24h o proteccion del sistema desactivada).'
    }
}
Write-Output ("__ISO_JSON__" + ([ordered]@{ ok = $ok; message = $msg } | ConvertTo-Json -Compress))
"#;
        run_ps_json(&root, script)
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn import_nip(filename: String) -> Result<Value, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let safe_name = validate_nip_filename(&filename)?;
        let root = find_project_root()?;
        let exe = root
            .join("tools")
            .join("NvidiaProfileInspector")
            .join("nvidiaProfileInspector.exe");
        if !exe.exists() {
            return Err(format!("No se encontro {}", exe.display()));
        }
        let nip = root.join("Profiles").join("NIP").join(safe_name);
        if !nip.is_file() {
            return Err(format!("No se encontro el perfil {}", nip.display()));
        }
        let status = Command::new(&exe)
            .args([nip.to_string_lossy().as_ref(), "-silentImport"])
            .current_dir(exe.parent().unwrap())
            .creation_flags(CREATE_NO_WINDOW)
            .status()
            .map_err(|e| e.to_string())?;
        Ok(serde_json::json!({
            "ok": status.success(),
            "code": status.code().unwrap_or(-1),
            "file": safe_name
        }))
    })
    .await
    .map_err(|e| e.to_string())?
}

// ---------------------------------------------------------------------------
// Native NVIDIA NVAPI DRS (Restore Base Profile Defaults without GUI popups)
// ---------------------------------------------------------------------------
mod nvapi_drs {
    use super::*;

    type NvApiStatus = i32;
    type NvDrsSessionHandle = *mut c_void;
    type NvDrsProfileHandle = *mut c_void;

    const NVAPI_OK: NvApiStatus = 0;

    // Official NVAPI nvapi_QueryInterface function IDs
    const ID_NVAPI_INITIALIZE: u32 = 0x0150E828;
    const ID_NVAPI_UNLOAD: u32 = 0xD22BDD7E;
    const ID_NVAPI_DRS_CREATE_SESSION: u32 = 0x0694D52E;
    const ID_NVAPI_DRS_DESTROY_SESSION: u32 = 0xDAD9CFF8;
    const ID_NVAPI_DRS_LOAD_SETTINGS: u32 = 0x375DBD6B;
    const ID_NVAPI_DRS_SAVE_SETTINGS: u32 = 0xFCBC7E14;
    const ID_NVAPI_DRS_GET_BASE_PROFILE: u32 = 0xDA8466A0;
    const ID_NVAPI_DRS_RESTORE_PROFILE_DEFAULT: u32 = 0xFA5F6134;

    const LOAD_LIBRARY_SEARCH_SYSTEM32: u32 = 0x00000800;

    #[link(name = "kernel32")]
    extern "system" {
        fn GetSystemDirectoryW(lp_buffer: *mut u16, u_size: u32) -> u32;
        fn LoadLibraryExW(
            lp_lib_file_name: *const u16,
            h_file: *mut c_void,
            dw_flags: u32,
        ) -> *mut c_void;
        fn GetProcAddress(h_module: *mut c_void, lp_proc_name: *const c_char) -> *mut c_void;
        fn FreeLibrary(h_lib_module: *mut c_void) -> i32;
    }

    type QueryInterfaceFn = unsafe extern "C" fn(u32) -> *mut c_void;
    type InitUnloadFn = unsafe extern "C" fn() -> NvApiStatus;
    type CreateSessionFn = unsafe extern "C" fn(*mut NvDrsSessionHandle) -> NvApiStatus;
    type SessionFn = unsafe extern "C" fn(NvDrsSessionHandle) -> NvApiStatus;
    type GetBaseProfileFn =
        unsafe extern "C" fn(NvDrsSessionHandle, *mut NvDrsProfileHandle) -> NvApiStatus;
    type RestoreProfileDefaultFn =
        unsafe extern "C" fn(NvDrsSessionHandle, NvDrsProfileHandle) -> NvApiStatus;

    struct LibGuard(*mut c_void);
    impl Drop for LibGuard {
        fn drop(&mut self) {
            if !self.0.is_null() {
                unsafe {
                    FreeLibrary(self.0);
                }
            }
        }
    }

    struct NvApiBindings {
        _lib: LibGuard,
        nv_init: InitUnloadFn,
        nv_unload: InitUnloadFn,
        drs_create: CreateSessionFn,
        drs_destroy: SessionFn,
        drs_load: SessionFn,
        drs_save: SessionFn,
        drs_get_base: GetBaseProfileFn,
        drs_restore_default: RestoreProfileDefaultFn,
    }

    impl NvApiBindings {
        fn load() -> Result<Self, String> {
            let mut sys_buf = [0u16; 260];
            let sys_len = unsafe { GetSystemDirectoryW(sys_buf.as_mut_ptr(), sys_buf.len() as u32) } as usize;
            if sys_len == 0 || sys_len >= sys_buf.len() {
                return Err("No se pudo resolver System32 para cargar nvapi64.dll.".to_string());
            }
            let sys_dir = String::from_utf16_lossy(&sys_buf[..sys_len]);
            let dll_path = format!("{}\\nvapi64.dll\0", sys_dir.trim_end_matches('\\'));
            let dll_wide: Vec<u16> = dll_path.encode_utf16().collect();
            let hmod = unsafe {
                LoadLibraryExW(
                    dll_wide.as_ptr(),
                    std::ptr::null_mut(),
                    LOAD_LIBRARY_SEARCH_SYSTEM32,
                )
            };
            if hmod.is_null() {
                return Err(
                    "No se detecto el driver NVIDIA (nvapi64.dll) en este equipo.".to_string(),
                );
            }
            let lib = LibGuard(hmod);

            let qi_ptr = unsafe {
                GetProcAddress(hmod, b"nvapi_QueryInterface\0".as_ptr() as *const c_char)
            };
            if qi_ptr.is_null() {
                return Err("nvapi64.dll no expone nvapi_QueryInterface.".to_string());
            }
            let query_interface: QueryInterfaceFn = unsafe { std::mem::transmute(qi_ptr) };

            let resolve = |id: u32, name: &str| -> Result<*mut c_void, String> {
                let p = unsafe { query_interface(id) };
                if p.is_null() {
                    Err(format!("No se pudo resolver {} en nvapi64.dll.", name))
                } else {
                    Ok(p)
                }
            };

            Ok(Self {
                _lib: lib,
                nv_init: unsafe {
                    std::mem::transmute(resolve(ID_NVAPI_INITIALIZE, "NvAPI_Initialize")?)
                },
                nv_unload: unsafe {
                    std::mem::transmute(resolve(ID_NVAPI_UNLOAD, "NvAPI_Unload")?)
                },
                drs_create: unsafe {
                    std::mem::transmute(resolve(
                        ID_NVAPI_DRS_CREATE_SESSION,
                        "NvAPI_DRS_CreateSession",
                    )?)
                },
                drs_destroy: unsafe {
                    std::mem::transmute(resolve(
                        ID_NVAPI_DRS_DESTROY_SESSION,
                        "NvAPI_DRS_DestroySession",
                    )?)
                },
                drs_load: unsafe {
                    std::mem::transmute(resolve(
                        ID_NVAPI_DRS_LOAD_SETTINGS,
                        "NvAPI_DRS_LoadSettings",
                    )?)
                },
                drs_save: unsafe {
                    std::mem::transmute(resolve(
                        ID_NVAPI_DRS_SAVE_SETTINGS,
                        "NvAPI_DRS_SaveSettings",
                    )?)
                },
                drs_get_base: unsafe {
                    std::mem::transmute(resolve(
                        ID_NVAPI_DRS_GET_BASE_PROFILE,
                        "NvAPI_DRS_GetBaseProfile",
                    )?)
                },
                drs_restore_default: unsafe {
                    std::mem::transmute(resolve(
                        ID_NVAPI_DRS_RESTORE_PROFILE_DEFAULT,
                        "NvAPI_DRS_RestoreProfileDefault",
                    )?)
                },
            })
        }

        fn with_base_profile<F>(&self, f: F) -> Result<String, String>
        where
            F: FnOnce(&Self, NvDrsSessionHandle, NvDrsProfileHandle) -> Result<String, String>,
        {
            let status = unsafe { (self.nv_init)() };
            if status != NVAPI_OK {
                return Err(format!("NvAPI_Initialize fallo (codigo {}).", status));
            }

            let mut session: NvDrsSessionHandle = std::ptr::null_mut();
            let res = (|| -> Result<String, String> {
                let st = unsafe { (self.drs_create)(&mut session) };
                if st != NVAPI_OK || session.is_null() {
                    return Err(format!("NvAPI_DRS_CreateSession fallo (codigo {}).", st));
                }
                let st = unsafe { (self.drs_load)(session) };
                if st != NVAPI_OK {
                    return Err(format!("NvAPI_DRS_LoadSettings fallo (codigo {}).", st));
                }
                let mut base_profile: NvDrsProfileHandle = std::ptr::null_mut();
                let st = unsafe { (self.drs_get_base)(session, &mut base_profile) };
                if st != NVAPI_OK || base_profile.is_null() {
                    return Err(format!("NvAPI_DRS_GetBaseProfile fallo (codigo {}).", st));
                }
                f(self, session, base_profile)
            })();

            if !session.is_null() {
                unsafe {
                    let _ = (self.drs_destroy)(session);
                }
            }
            unsafe {
                let _ = (self.nv_unload)();
            }
            res
        }
    }

    #[cfg(test)]
    pub fn probe_driver_session() -> Result<String, String> {
        let api = NvApiBindings::load()?;
        api.with_base_profile(|_, _, _| Ok("NVAPI DRS read-only probe OK".to_string()))
    }

    pub fn restore_base_profile_defaults() -> Result<String, String> {
        let api = NvApiBindings::load()?;
        api.with_base_profile(|api, session, base_profile| {
            let st = unsafe { (api.drs_restore_default)(session, base_profile) };
            if st != NVAPI_OK {
                return Err(format!(
                    "NvAPI_DRS_RestoreProfileDefault fallo (codigo {}).",
                    st
                ));
            }
            let st = unsafe { (api.drs_save)(session) };
            if st != NVAPI_OK {
                return Err(format!("NvAPI_DRS_SaveSettings fallo (codigo {}).", st));
            }
            Ok(
                "Perfil global de NVIDIA restaurado a valores de fabrica correctamente (NVAPI DRS)."
                    .to_string(),
            )
        })
    }
}

// ---------------------------------------------------------------------------
// ISOMETRY NIP FORGE — Clean-Room Hardware-Adaptive NVIDIA .nip Synthesizer
// ---------------------------------------------------------------------------
mod nip_forge {
    use super::*;

    #[derive(Debug, Deserialize)]
    #[serde(rename_all = "camelCase")]
    pub struct ForgeRequest {
        pub mode: String,
        #[serde(default = "default_refresh_hz")]
        pub refresh_hz: u32,
        #[serde(default = "default_fps_cap_mode")]
        pub fps_cap_mode: String,
        #[serde(default)]
        pub custom_fps: Option<u32>,
        #[serde(default = "default_low_latency")]
        pub low_latency: String,
        #[serde(default = "default_auto")]
        pub power_mode: String,
        #[serde(default = "default_auto")]
        pub vsync_mode: String,
        #[serde(default = "default_unlimited")]
        pub shader_cache: String,
        #[serde(default = "default_auto")]
        pub texture_quality: String,
        #[serde(default = "default_auto")]
        pub preferred_gpu: String,
    }

    fn default_refresh_hz() -> u32 {
        60
    }
    fn default_fps_cap_mode() -> String {
        "auto".to_string()
    }
    fn default_low_latency() -> String {
        "on".to_string()
    }
    fn default_auto() -> String {
        "auto".to_string()
    }
    fn default_unlimited() -> String {
        "unlimited".to_string()
    }

    #[derive(Debug, Clone, Serialize)]
    pub struct NipSetting {
        pub name: &'static str,
        pub id: u32,
        pub value: u32,
        pub label: String,
    }

    #[derive(Debug, Clone)]
    pub struct ForgedProfile {
        pub filename: String,
        pub mode: String,
        pub applied_fps_cap: u32,
        pub settings: Vec<NipSetting>,
    }

    // Verified NVIDIA DRS SettingIDs (RTX & GTX clean-room, zero legacy SLI/3D IDs)
    pub const ID_POWER_MANAGEMENT: u32 = 274197361; // 0x1057EB71 (0=Adaptive, 1=MaxPerf, 5=Optimal)
    pub const ID_PRERENDER_LIMIT: u32 = 8102046; // 0x007BA09E
    pub const ID_ULL_ENABLED: u32 = 277041152; // 0x10835000 (0=Off, 1=On)
    pub const ID_ULL_CPL_STATE: u32 = 390467; // 0x0005F543 (0=Off, 1=On, 2=Ultra)
    pub const ID_FRL_V3: u32 = 277041154; // 0x10835002 (0=Off, 20..1000=FPS)
    pub const ID_FRL_BACKGROUND: u32 = 277041157; // 0x10835005 (0=Off, 5..60=FPS)
    pub const ID_SHADER_CACHE_ENABLED: u32 = 1675263; // 0x00198FFF (1=On)
    pub const ID_SHADER_CACHE_SIZE: u32 = 11306135; // 0x00AC8497 (0xFFFFFFFF=Unlimited)
    pub const ID_TEX_QUALITY: u32 = 13510289; // 0x00CE2691 (0=Quality, 10=Perf, 20=HighPerf)
    pub const ID_TEX_ANISO_SAMPLE_OPT: u32 = 15151633; // 0x00E73211 (1=On)
    pub const ID_TEX_ANISO_FILTER_OPT: u32 = 8703344; // 0x0084CD70 (1=On)
    pub const ID_TEX_TRILINEAR_OPT: u32 = 3066610; // 0x002ECAF2 (0=On, 1=Off)
    pub const ID_TEX_NEG_LOD_BIAS: u32 = 1686376; // 0x0019BB68 (0=Allow)
    pub const ID_PREFERRED_REFRESH: u32 = 6600001; // 0x0064B541 (1=Highest Available)
    pub const ID_VSYNC_MODE: u32 = 11041231; // 0x00A879CF
    pub const ID_TRIPLE_BUFFERING: u32 = 553505273; // 0x20FDD1F9 (0=Off)
    pub const ID_THREADED_OPT: u32 = 549528094; // 0x20C1221E (0=Auto, 1=On, 2=Off)
    pub const ID_AMBIENT_OCCLUSION: u32 = 6714153; // 0x00667329 (0=Off)
    pub const ID_FXAA_ENABLE: u32 = 276089202; // 0x1074C972 (0=Off)
    pub const ID_SILK_SMOOTHNESS: u32 = 9990737; // 0x00987251 (0=Off)
    pub const ID_ANSEL_ENABLE: u32 = 276158834; // 0x1075D972 (0=Off)
    pub const ID_CUDA_SYSMEM_FALLBACK: u32 = 283962569; // 0x10ECECC9 (0=Driver Default)
    pub const ID_GSYNC_GLOBAL_FEATURE: u32 = 278196567; // 0x1094F157 (1=On)
    pub const ID_GSYNC_APP_STATE: u32 = 279476687; // 0x10A879CF (0=Allow)
    // Optimus / Hybrid Laptop Preferred Graphics Processor (NvApiDriverSettings.h)
    pub const ID_SHIM_MCCOMPAT: u32 = 284810368; // 0x10F9DC80 (0=Integrated, 1=HighPerf NVIDIA, 16=Auto-select)
    pub const ID_SHIM_RENDERING_MODE: u32 = 284810369; // 0x10F9DC81 (1=Enable HighPerf NVIDIA)

    pub const VSYNC_FORCE_OFF: u32 = 138504007; // 0x08416747
    pub const VSYNC_FORCE_ON: u32 = 1199655232; // 0x47814940
    pub const VSYNC_APP_CONTROLLED: u32 = 1620202130; // 0x60925292

    pub fn compute_fps_cap(mode: &str, refresh_hz: u32, fps_cap_mode: &str, custom_fps: Option<u32>) -> u32 {
        let hz = refresh_hz.clamp(30, 540);
        match fps_cap_mode {
            "off" => 0,
            "hz_minus_3" => hz.saturating_sub(3).clamp(30, 1000),
            "custom" => custom_fps.unwrap_or(0).clamp(20, 1000),
            _ => match mode {
                "competitive" => 0,
                "gsync_vrr" => hz.saturating_sub(3).clamp(30, 1000),
                "laptop_thermal" => {
                    if hz >= 120 {
                        hz.saturating_sub(3).clamp(30, 1000)
                    } else {
                        hz.clamp(30, 1000)
                    }
                }
                "streaming" => {
                    if hz >= 240 {
                        180
                    } else if hz >= 120 {
                        120
                    } else {
                        60
                    }
                }
                _ => 0,
            },
        }
    }

    pub fn synthesize(req: &ForgeRequest) -> Result<ForgedProfile, String> {
        let mode = req.mode.as_str();
        let filename = match mode {
            "competitive" => "ISOMETRY_FORGE_Competitive.nip",
            "gsync_vrr" => "ISOMETRY_FORGE_GSync_VRR.nip",
            "laptop_thermal" => "ISOMETRY_FORGE_Laptop_Thermal.nip",
            "streaming" => "ISOMETRY_FORGE_Streaming_OBS.nip",
            _ => return Err(format!("Modo NVIDIA Forge no reconocido: {}", req.mode)),
        };

        let (ull_enabled, ull_cpl, ull_label) = match req.low_latency.as_str() {
            "off" => (0u32, 0u32, "Off"),
            "ultra" => (1u32, 2u32, "Ultra"),
            _ => (1u32, 1u32, "On (Reflex-Safe)"),
        };

        let fps_cap = compute_fps_cap(mode, req.refresh_hz, &req.fps_cap_mode, req.custom_fps);
        let (power_val, power_lbl) = match req.power_mode.as_str() {
            "max_perf" => (1u32, "Prefer Maximum Performance"),
            "optimal" => (5u32, "Optimal Power (Fresco en reposo)"),
            "adaptive" => (0u32, "Adaptive"),
            _ => {
                if mode == "laptop_thermal" {
                    (5u32, "Optimal Power (Fresco en reposo)")
                } else {
                    (1u32, "Prefer Maximum Performance")
                }
            }
        };

        let (vsync_val, vsync_lbl) = match req.vsync_mode.as_str() {
            "off" => (VSYNC_FORCE_OFF, "Force Off"),
            "on" => (VSYNC_FORCE_ON, "Force On (G-Sync Ceiling)"),
            "app" => (VSYNC_APP_CONTROLLED, "Application Controlled"),
            _ => match mode {
                "gsync_vrr" => (VSYNC_FORCE_ON, "Force On (G-Sync Ceiling)"),
                "laptop_thermal" => (VSYNC_APP_CONTROLLED, "Application Controlled"),
                _ => (VSYNC_FORCE_OFF, "Force Off"),
            },
        };

        let (tex_val, tex_lbl) = match req.texture_quality.as_str() {
            "high_perf" => (20u32, "High Performance"),
            "perf" => (10u32, "Performance"),
            "quality" => (0u32, "Quality"),
            _ => match mode {
                "laptop_thermal" | "streaming" => (10u32, "Performance"),
                _ => (20u32, "High Performance"),
            },
        };

        let (shader_size_val, shader_size_lbl) = match req.shader_cache.as_str() {
            "10gb" => (10240u32, "10 GB"),
            "default" => (0u32, "Driver Default"),
            _ => (u32::MAX, "Unlimited"),
        };

        let force_dgpu = match req.preferred_gpu.as_str() {
            "high_perf" => true,
            "driver_default" => false,
            _ => mode != "laptop_thermal",
        };

        let bg_fps: u32 = match mode {
            "laptop_thermal" => 30,
            "streaming" => 60,
            _ => 30,
        };

        let mut settings = vec![
            NipSetting {
                name: "Power management mode",
                id: ID_POWER_MANAGEMENT,
                value: power_val,
                label: power_lbl.to_string(),
            },
            NipSetting {
                name: "Maximum pre-rendered frames",
                id: ID_PRERENDER_LIMIT,
                value: 1,
                label: "1".to_string(),
            },
            NipSetting {
                name: "Ultra Low Latency - Enabled",
                id: ID_ULL_ENABLED,
                value: ull_enabled,
                label: if ull_enabled == 1 { "On" } else { "Off" }.to_string(),
            },
            NipSetting {
                name: "Ultra Low Latency - CPL State",
                id: ID_ULL_CPL_STATE,
                value: ull_cpl,
                label: ull_label.to_string(),
            },
            NipSetting {
                name: "Frame Rate Limiter V3",
                id: ID_FRL_V3,
                value: fps_cap,
                label: if fps_cap == 0 {
                    "Off (Sin limite)".to_string()
                } else {
                    format!("{} FPS", fps_cap)
                },
            },
            NipSetting {
                name: "Frame Rate Limiter - Background Application",
                id: ID_FRL_BACKGROUND,
                value: bg_fps,
                label: format!("{} FPS", bg_fps),
            },
            NipSetting {
                name: "Shader Cache",
                id: ID_SHADER_CACHE_ENABLED,
                value: 1,
                label: "On".to_string(),
            },
            NipSetting {
                name: "Shader disk cache maximum size",
                id: ID_SHADER_CACHE_SIZE,
                value: shader_size_val,
                label: shader_size_lbl.to_string(),
            },
            NipSetting {
                name: "Texture filtering - Quality",
                id: ID_TEX_QUALITY,
                value: tex_val,
                label: tex_lbl.to_string(),
            },
            NipSetting {
                name: "Texture filtering - Anisotropic sample optimization",
                id: ID_TEX_ANISO_SAMPLE_OPT,
                value: 1,
                label: "On".to_string(),
            },
            NipSetting {
                name: "Texture filtering - Anisotropic filter optimization",
                id: ID_TEX_ANISO_FILTER_OPT,
                value: 1,
                label: "On".to_string(),
            },
            NipSetting {
                name: "Texture filtering - Trilinear optimization",
                id: ID_TEX_TRILINEAR_OPT,
                value: 0,
                label: "On".to_string(),
            },
            NipSetting {
                name: "Texture filtering - Negative LOD bias",
                id: ID_TEX_NEG_LOD_BIAS,
                value: 0,
                label: "Allow".to_string(),
            },
            NipSetting {
                name: "Preferred refresh rate",
                id: ID_PREFERRED_REFRESH,
                value: 1,
                label: "Highest Available".to_string(),
            },
            NipSetting {
                name: "Vertical Sync",
                id: ID_VSYNC_MODE,
                value: vsync_val,
                label: vsync_lbl.to_string(),
            },
            NipSetting {
                name: "Triple buffering",
                id: ID_TRIPLE_BUFFERING,
                value: 0,
                label: "Off".to_string(),
            },
            NipSetting {
                name: "Threaded optimization",
                id: ID_THREADED_OPT,
                value: 1,
                label: "On".to_string(),
            },
            NipSetting {
                name: "Ambient Occlusion",
                id: ID_AMBIENT_OCCLUSION,
                value: 0,
                label: "Off".to_string(),
            },
            NipSetting {
                name: "Enable FXAA",
                id: ID_FXAA_ENABLE,
                value: 0,
                label: "Off".to_string(),
            },
            NipSetting {
                name: "SILK Smoothness",
                id: ID_SILK_SMOOTHNESS,
                value: 0,
                label: "Off".to_string(),
            },
            NipSetting {
                name: "Ansel - Enabled",
                id: ID_ANSEL_ENABLE,
                value: 0,
                label: "Off".to_string(),
            },
            NipSetting {
                name: "CUDA - Sysmem Fallback Policy",
                id: ID_CUDA_SYSMEM_FALLBACK,
                value: 0,
                label: "Driver Default (VRAM-Safe)".to_string(),
            },
        ];

        if mode == "gsync_vrr" || vsync_val == VSYNC_FORCE_ON {
            settings.push(NipSetting {
                name: "GSYNC - Global Feature",
                id: ID_GSYNC_GLOBAL_FEATURE,
                value: 1,
                label: "On".to_string(),
            });
            settings.push(NipSetting {
                name: "GSYNC - Application State",
                id: ID_GSYNC_APP_STATE,
                value: 0,
                label: "Allow".to_string(),
            });
        }

        if force_dgpu {
            settings.push(NipSetting {
                name: "SHIM_MCCOMPAT - Preferred Graphics Processor",
                id: ID_SHIM_MCCOMPAT,
                value: 1,
                label: "High-Performance NVIDIA Processor".to_string(),
            });
            settings.push(NipSetting {
                name: "SHIM_RENDERING_MODE - Enable Application for Optimus",
                id: ID_SHIM_RENDERING_MODE,
                value: 1,
                label: "Enable High-Performance NVIDIA".to_string(),
            });
        } else {
            settings.push(NipSetting {
                name: "SHIM_MCCOMPAT - Preferred Graphics Processor",
                id: ID_SHIM_MCCOMPAT,
                value: 16,
                label: "Auto-Select (Optimus)".to_string(),
            });
            settings.push(NipSetting {
                name: "SHIM_RENDERING_MODE - Enable Application for Optimus",
                id: ID_SHIM_RENDERING_MODE,
                value: 16,
                label: "Auto-Select (Optimus)".to_string(),
            });
        }

        Ok(ForgedProfile {
            filename: filename.to_string(),
            mode: mode.to_string(),
            applied_fps_cap: fps_cap,
            settings,
        })
    }

    pub fn render_xml(profile: &ForgedProfile) -> String {
        let mut xml = String::from(
            "<?xml version=\"1.0\" encoding=\"utf-16\"?>\r\n<ArrayOfProfile>\r\n  <Profile>\r\n    <ProfileName>Base Profile</ProfileName>\r\n    <Executeables />\r\n    <Settings>\r\n",
        );
        for s in &profile.settings {
            xml.push_str(&format!(
                "      <ProfileSetting>\r\n        <SettingNameInfo>{}</SettingNameInfo>\r\n        <SettingID>{}</SettingID>\r\n        <SettingValue>{}</SettingValue>\r\n        <ValueType>Dword</ValueType>\r\n      </ProfileSetting>\r\n",
                s.name, s.id, s.value
            ));
        }
        xml.push_str("    </Settings>\r\n  </Profile>\r\n</ArrayOfProfile>");
        xml
    }

    pub fn encode_utf16le_with_bom(text: &str) -> Vec<u8> {
        let mut bytes = Vec::with_capacity(2 + text.len() * 2);
        bytes.push(0xFF);
        bytes.push(0xFE);
        for unit in text.encode_utf16() {
            bytes.extend_from_slice(&unit.to_le_bytes());
        }
        bytes
    }
}

#[tauri::command]
async fn restore_nvidia_defaults() -> Result<Value, String> {
    tauri::async_runtime::spawn_blocking(|| match nvapi_drs::restore_base_profile_defaults() {
        Ok(msg) => Ok(serde_json::json!({
            "ok": true,
            "method": "nvapi_drs_restore_base_profile",
            "message": msg
        })),
        Err(err) => Ok(serde_json::json!({
            "ok": false,
            "method": "nvapi_drs_restore_base_profile",
            "message": err
        })),
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn forge_and_import_nip(payload: nip_forge::ForgeRequest) -> Result<Value, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let forged = nip_forge::synthesize(&payload)?;
        let root = find_project_root()?;
        let exe = root
            .join("tools")
            .join("NvidiaProfileInspector")
            .join("nvidiaProfileInspector.exe");
        if !exe.exists() {
            return Err(format!("No se encontro {}", exe.display()));
        }
        let nip_dir = root.join("Profiles").join("NIP");
        std::fs::create_dir_all(&nip_dir)
            .map_err(|e| format!("No se pudo preparar Profiles\\NIP: {}", e))?;
        let nip_path = nip_dir.join(&forged.filename);
        let xml = nip_forge::render_xml(&forged);
        let bytes = nip_forge::encode_utf16le_with_bom(&xml);
        std::fs::write(&nip_path, &bytes)
            .map_err(|e| format!("No se pudo escribir {}: {}", nip_path.display(), e))?;

        let exe_dir = exe
            .parent()
            .ok_or_else(|| "Ruta de ejecutable invalida.".to_string())?;
        let status = Command::new(&exe)
            .args([nip_path.to_string_lossy().as_ref(), "-silentImport"])
            .current_dir(exe_dir)
            .creation_flags(CREATE_NO_WINDOW)
            .status()
            .map_err(|e| e.to_string())?;

        Ok(serde_json::json!({
            "ok": status.success(),
            "code": status.code().unwrap_or(-1),
            "file": forged.filename,
            "mode": forged.mode,
            "appliedFpsCap": forged.applied_fps_cap,
            "settingCount": forged.settings.len(),
            "settings": forged.settings
        }))
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
fn open_npi() -> Result<(), String> {
    let root = find_project_root()?;
    let exe = root
        .join("tools")
        .join("NvidiaProfileInspector")
        .join("nvidiaProfileInspector.exe");
    if !exe.exists() {
        return Err(format!("No se encontro {}", exe.display()));
    }
    let exe_dir = exe
        .parent()
        .ok_or_else(|| "Ruta de ejecutable invalida.".to_string())?;
    Command::new(&exe)
        .current_dir(exe_dir)
        .spawn()
        .map_err(|e| e.to_string())?;
    Ok(())
}

fn build_power_plan_script(plan_id: &str) -> Result<String, String> {
    let (display_name, base_guid, ac_min_cores, dc_min_cores, ac_boost, ac_pcie_off, ac_usb_off) =
        match plan_id {
            "iso-laptop-comp" => (
                "ISOMETRY Laptop Competitivo",
                "381b4222-f694-41f0-9685-ff5bb260df2e",
                100, 10, 2, true, true,
            ),
            "iso-laptop-thermal" => (
                "ISOMETRY Laptop Termico",
                "381b4222-f694-41f0-9685-ff5bb260df2e",
                50, 10, 4, false, true,
            ),
            "win-balanced" => (
                "Windows Equilibrado (CPPC2)",
                "381b4222-f694-41f0-9685-ff5bb260df2e",
                -1, -1, -1, false, false,
            ),
            "iso-ryzen-comp" => (
                "ISOMETRY Ryzen Competitivo",
                "381b4222-f694-41f0-9685-ff5bb260df2e",
                100, 100, 2, true, true,
            ),
            "iso-ryzen-bal" => (
                "ISOMETRY Ryzen Equilibrado",
                "381b4222-f694-41f0-9685-ff5bb260df2e",
                50, 50, 2, true, true,
            ),
            "iso-intel-ecores" => (
                "ISOMETRY Intel Hibrido (E-Cores)",
                "381b4222-f694-41f0-9685-ff5bb260df2e",
                100, 50, 2, true, true,
            ),
            "iso-intel-comp" => (
                "ISOMETRY Intel Competitivo",
                "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c",
                100, 100, 2, true, true,
            ),
            "win-ultimate" => (
                "Windows Maximo Rendimiento",
                "e9a42b02-d5df-448d-aa00-03f14749eb61",
                -1, -1, -1, false, false,
            ),
            _ => return Err(format!("Plan de energia no reconocido: {}", plan_id)),
        };

    let script = format!(
        r#"
$planId = '{plan_id}'
$name = '{display_name}'
$base = '{base_guid}'
$acCores = {ac_min_cores}
$dcCores = {dc_min_cores}
$acBoost = {ac_boost}
$pcieOff = ${ac_pcie_off}
$usbOff = ${ac_usb_off}

$ok = $false; $guid = ''; $activeGuid = ''; $activeName = ''; $msg = ''
$ErrorActionPreference = 'Continue'
try {{
    if ($planId -eq 'win-balanced') {{
        powercfg /setactive $base 2>$null | Out-Null
        $ok = ($LASTEXITCODE -eq 0); $guid = $base
        $msg = if ($ok) {{ "Plan activado: $name" }} else {{ "No se pudo activar $name." }}
    }} elseif ($planId -eq 'win-ultimate') {{
        $existing = (powercfg /list | Select-String -Pattern 'Ultimate Performance|M.ximo rendimiento' | Select-Object -First 1)
        if ($existing -and ($existing.ToString() -match '([0-9a-fA-F-]{{36}})')) {{
            $guid = $Matches[1]
        }} else {{
            $dup = (powercfg /duplicatescheme $base 2>&1 | Out-String)
            if ($dup -match '([0-9a-fA-F-]{{36}})') {{ $guid = $Matches[1] }}
        }}
        if ($guid) {{
            powercfg /setactive $guid 2>$null | Out-Null
            $ok = ($LASTEXITCODE -eq 0)
            $msg = if ($ok) {{ "Plan activado: $name" }} else {{ "No se pudo activar $name." }}
        }} else {{
            $msg = "Windows no permitio desbloquear Ultimate Performance en esta edicion."
        }}
    }} else {{
        $namePattern = '\(' + [regex]::Escape($name) + '\)'
        $existing = (powercfg /list | Where-Object {{ $_ -match $namePattern }} | Select-Object -First 1)
        if ($existing -and ($existing.ToString() -match '([0-9a-fA-F-]{{36}})')) {{
            $guid = $Matches[1]
        }} else {{
            $dup = (powercfg /duplicatescheme $base 2>&1 | Out-String)
            if ($dup -match '([0-9a-fA-F-]{{36}})') {{
                $guid = $Matches[1]
                powercfg /changename $guid "$name" "Plan clean-room generado por ISOMETRY AETHER" 2>$null | Out-Null
            }}
        }}
        if ($guid) {{
            if ($acCores -ge 0) {{ powercfg /setacvalueindex $guid 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c1df-4637-891a-dec35c318583 $acCores 2>$null | Out-Null }}
            if ($dcCores -ge 0) {{ powercfg /setdcvalueindex $guid 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c1df-4637-891a-dec35c318583 $dcCores 2>$null | Out-Null }}
            if ($acBoost -ge 0) {{ powercfg /setacvalueindex $guid 54533251-82be-4824-96c1-47b60b740d00 be337238-0d82-4146-a960-4f3749d470c7 $acBoost 2>$null | Out-Null }}
            if ($pcieOff) {{ powercfg /setacvalueindex $guid 501a4d13-42af-4429-9fd1-a8218c268e20 ee12f906-d277-404b-b6da-e5fa1a576df5 0 2>$null | Out-Null }}
            if ($usbOff) {{ powercfg /setacvalueindex $guid 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0 2>$null | Out-Null }}
            powercfg /setactive $guid 2>$null | Out-Null
            $ok = ($LASTEXITCODE -eq 0)
            $msg = if ($ok) {{ "Plan activado: $name" }} else {{ "Error al activar $name (requiere Administrador)." }}
        }} else {{
            $msg = "No se pudo clonar el esquema base de Windows."
        }}
    }}
    $apOut = (powercfg /getactivescheme 2>$null | Out-String).Trim()
    if ($apOut -match '([0-9a-fA-F-]{{36}})\s*\((.+)\)') {{
        $activeGuid = $Matches[1].ToLowerInvariant()
        $activeName = $Matches[2].Trim()
    }}
    $planList = New-Object 'System.Collections.Generic.List[object]'
    foreach ($ln in @(powercfg /list 2>$null)) {{
        $s = [string]$ln
        if ($s -match '([0-9a-fA-F]{{8}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{12}})\s*\(([^)]+)\)') {{
            $g = $Matches[1].ToLowerInvariant()
            $planList.Add([ordered]@{{ guid = $g; name = $Matches[2].Trim(); active = [bool](($s -match '\*\s*$') -or ($g -eq $activeGuid)); protected = ($g -eq '381b4222-f694-41f0-9685-ff5bb260df2e') }})
        }}
    }}
}} catch {{
    $ok = $false; $msg = $_.Exception.Message
}}
Write-Output ("__ISO_JSON__" + ([ordered]@{{ ok = $ok; planId = $planId; name = $name; guid = $guid; activePowerPlan = [ordered]@{{ guid = $activeGuid; name = $activeName }}; installedPowerPlans = @($planList.ToArray()); message = $msg }} | ConvertTo-Json -Depth 5 -Compress))
"#
    );
    Ok(script)
}

// ---------------------------------------------------------------------------
// ISOMETRY POWER FORGE — Clean-Room Hardware-Adaptive Windows powercfg Synthesizer
// ---------------------------------------------------------------------------
mod power_forge {
    use super::*;

    pub const SCHEME_BALANCED: &str = "381b4222-f694-41f0-9685-ff5bb260df2e";
    pub const SUB_PROCESSOR: &str = "54533251-82be-4824-96c1-47b60b740d00";
    pub const SUB_PCIEXPRESS: &str = "501a4d13-42af-4429-9fd1-a8218c268e20";
    pub const SUB_USB: &str = "2a737441-1930-4402-8d77-b2bebba308a3";
    pub const SUB_DISK: &str = "0012ee47-9041-4b5d-9b77-535fba8b1442";

    pub const GUID_CPMINCORES: &str = "0cc5b647-c1df-4637-891a-dec35c318583";
    pub const GUID_CPMAXCORES: &str = "ea062031-0e34-4ff1-9b6d-eb1059334028";
    pub const GUID_PERFBOOSTMODE: &str = "be337238-0d82-4146-a960-4f3749d470c7";
    pub const GUID_PERFEPP: &str = "36687f9e-e3a5-4dbf-b1dc-15eb381c6863";
    pub const GUID_PROCTHROTTLEMIN: &str = "893dee8e-2bef-41e0-89c6-b55d0929964c";
    pub const GUID_PROCTHROTTLEMAX: &str = "bc5038f7-23e0-4960-96da-33abaf5935ec";
    pub const GUID_IDLEDISABLE: &str = "5d76a2ca-e8c0-402f-a133-2158492d58ad";
    pub const GUID_SCHEDPOLICY: &str = "93b8b6dc-0698-4d1c-9ee4-0644e900c85d";
    pub const GUID_SHORTSCHEDPOLICY: &str = "bae08b81-2d5e-4688-ad6a-13243356654b";
    pub const GUID_PCI_ASPM: &str = "ee12f906-d277-404b-b6da-e5fa1a576df5";
    pub const GUID_USB_SUSPEND: &str = "48e6b7a6-50f5-4782-a5d4-53bb8f07e226";
    pub const GUID_DISK_IDLE: &str = "6738e2c4-e8a5-4a42-b16a-e040e769756e";

    #[derive(Debug, Deserialize)]
    #[serde(rename_all = "camelCase")]
    pub struct PowerForgeRequest {
        pub mode: String,
        #[serde(default = "default_auto")]
        pub boost_mode: String,
        #[serde(default = "default_auto")]
        pub epp_profile: String,
        #[serde(default = "default_auto")]
        pub core_parking: String,
        #[serde(default = "default_auto")]
        pub cpu_vendor: String,
        #[serde(default)]
        pub is_laptop: bool,
        #[serde(default)]
        pub export_pow: bool,
    }

    fn default_auto() -> String {
        "auto".to_string()
    }

    #[derive(Debug, Clone, Serialize)]
    #[serde(rename_all = "camelCase")]
    pub struct PowerSetting {
        pub key: &'static str,
        pub subgroup: &'static str,
        pub setting: &'static str,
        pub ac_value: u32,
        pub dc_value: u32,
        pub ac_label: String,
        pub dc_label: String,
    }

    #[derive(Debug, Clone)]
    pub struct ForgedPowerPlan {
        pub mode: String,
        pub display_name: String,
        pub pow_filename: String,
        pub base_guid: &'static str,
        pub settings: Vec<PowerSetting>,
    }

    fn boost_label(val: u32) -> &'static str {
        match val {
            0 => "Disabled (0)",
            1 => "Enabled (1)",
            2 => "Aggressive (2)",
            3 => "Efficient Enabled (3)",
            4 => "Efficient Aggressive (4)",
            _ => "Custom",
        }
    }

    pub fn synthesize(req: &PowerForgeRequest) -> Result<ForgedPowerPlan, String> {
        let mode = req.mode.as_str();
        let cpu_vendor = req.cpu_vendor.as_str();
        if !matches!(cpu_vendor, "auto" | "amd" | "intel") {
            return Err(format!("Fabricante de CPU no reconocido: {}", req.cpu_vendor));
        }

        let (display_name, pow_filename, def_ac_cores, def_dc_cores, def_ac_boost, def_dc_boost, def_ac_epp, def_dc_epp, ac_aspm, dc_max_cpu) =
            match mode {
                "competitive" => match cpu_vendor {
                    "intel" => (
                        "ISOMETRY Forge Competitive (Intel)",
                        "ISOMETRY_FORGE_Competitive.pow",
                        100u32, 15u32, 2u32, 3u32, 0u32, 65u32, 0u32, 100u32,
                    ),
                    "amd" => (
                        "ISOMETRY Forge Competitive (AMD)",
                        "ISOMETRY_FORGE_Competitive.pow",
                        100u32,
                        10u32,
                        if req.is_laptop { 4u32 } else { 2u32 },
                        3u32,
                        0u32,
                        65u32,
                        0u32,
                        100u32,
                    ),
                    _ => (
                        "ISOMETRY Forge Competitive",
                        "ISOMETRY_FORGE_Competitive.pow",
                        100u32, 10u32, 2u32, 3u32, 0u32, 65u32, 0u32, 100u32,
                    ),
                },
                "thermal_silent" => (
                    "ISOMETRY Forge Thermal",
                    "ISOMETRY_FORGE_Thermal.pow",
                    50u32, 5u32, 4u32, 0u32, 33u32, 75u32, 1u32, 85u32,
                ),
                "ryzen_cppc2" => (
                    "ISOMETRY Forge AMD Ryzen",
                    "ISOMETRY_FORGE_Ryzen_CPPC2.pow",
                    100u32,
                    10u32,
                    if req.is_laptop { 4u32 } else { 2u32 },
                    3u32,
                    if req.is_laptop { 15u32 } else { 10u32 },
                    65u32,
                    0u32,
                    100u32,
                ),
                "intel_hybrid" => (
                    "ISOMETRY Forge Intel Core",
                    "ISOMETRY_FORGE_Intel_Hybrid.pow",
                    100u32,
                    15u32,
                    if req.is_laptop { 4u32 } else { 2u32 },
                    3u32,
                    if req.is_laptop { 15u32 } else { 5u32 },
                    65u32,
                    0u32,
                    100u32,
                ),
                _ => return Err(format!("Modo Power Forge no reconocido: {}", req.mode)),
            };

        let ac_boost = match req.boost_mode.as_str() {
            "auto" => def_ac_boost,
            "aggressive" => 2,
            "efficient_aggressive" => 4,
            "disabled" => 0,
            other => return Err(format!("Modo Boost no reconocido: {}", other)),
        };

        let ac_epp = match req.epp_profile.as_str() {
            "auto" => def_ac_epp,
            "max_perf" => 0,
            "balanced" => 33,
            "eco" => 65,
            other => return Err(format!("Perfil EPP no reconocido: {}", other)),
        };

        let ac_cores = match req.core_parking.as_str() {
            "auto" => def_ac_cores,
            "unpark_all" => 100,
            "balanced" => 50,
            "windows_default" => 10,
            other => return Err(format!("Politica Core Parking no reconocida: {}", other)),
        };

        // Laptop strictly separates DC for battery & thermal longevity; desktop keeps safe fallback on DC
        let dc_cores = if req.is_laptop { def_dc_cores } else { 10 };
        let dc_boost = if req.is_laptop { def_dc_boost } else { 3 };
        let dc_epp = if req.is_laptop { def_dc_epp } else { 50 };
        let dc_aspm = 2u32; // Maximum Power Savings on battery
        let ac_usb = 0u32; // Disabled on AC (zero peripheral drop)
        let dc_usb = 1u32; // Enabled on DC (battery savings)
        let ac_disk_idle = 0u32; // Never sleep NVMe/SSD on AC
        let dc_disk_idle = 300u32; // 5 min on DC

        let mut settings = vec![
            PowerSetting {
                key: "core_parking_min",
                subgroup: SUB_PROCESSOR,
                setting: GUID_CPMINCORES,
                ac_value: ac_cores,
                dc_value: dc_cores,
                ac_label: format!("{}%{}", ac_cores, if ac_cores == 100 { " (Unparked)" } else { "" }),
                dc_label: format!("{}% (Ahorro)", dc_cores),
            },
            PowerSetting {
                key: "core_parking_max",
                subgroup: SUB_PROCESSOR,
                setting: GUID_CPMAXCORES,
                ac_value: 100,
                dc_value: 100,
                ac_label: "100%".to_string(),
                dc_label: "100%".to_string(),
            },
            PowerSetting {
                key: "boost_mode",
                subgroup: SUB_PROCESSOR,
                setting: GUID_PERFBOOSTMODE,
                ac_value: ac_boost,
                dc_value: dc_boost,
                ac_label: boost_label(ac_boost).to_string(),
                dc_label: boost_label(dc_boost).to_string(),
            },
            PowerSetting {
                key: "epp",
                subgroup: SUB_PROCESSOR,
                setting: GUID_PERFEPP,
                ac_value: ac_epp,
                dc_value: dc_epp,
                ac_label: format!("{}%", ac_epp),
                dc_label: format!("{}%", dc_epp),
            },
            // Safety invariant: Min Processor State ALWAYS 5% so CPU enters C-states at idle
            PowerSetting {
                key: "min_cpu_state",
                subgroup: SUB_PROCESSOR,
                setting: GUID_PROCTHROTTLEMIN,
                ac_value: 5,
                dc_value: 5,
                ac_label: "5% (C-States Safe)".to_string(),
                dc_label: "5% (Longevidad)".to_string(),
            },
            PowerSetting {
                key: "max_cpu_state",
                subgroup: SUB_PROCESSOR,
                setting: GUID_PROCTHROTTLEMAX,
                ac_value: 100,
                dc_value: if req.is_laptop { dc_max_cpu } else { 100 },
                ac_label: "100%".to_string(),
                dc_label: format!("{}%", if req.is_laptop { dc_max_cpu } else { 100 }),
            },
            // Safety invariant: Processor Idle ALWAYS enabled (0)
            PowerSetting {
                key: "idle_disable",
                subgroup: SUB_PROCESSOR,
                setting: GUID_IDLEDISABLE,
                ac_value: 0,
                dc_value: 0,
                ac_label: "Enabled (0)".to_string(),
                dc_label: "Enabled (0)".to_string(),
            },
            PowerSetting {
                key: "pcie_aspm",
                subgroup: SUB_PCIEXPRESS,
                setting: GUID_PCI_ASPM,
                ac_value: ac_aspm,
                dc_value: dc_aspm,
                ac_label: if ac_aspm == 0 { "Off (0)" } else { "Moderate (1)" }.to_string(),
                dc_label: "Max Savings (2)".to_string(),
            },
            PowerSetting {
                key: "usb_suspend",
                subgroup: SUB_USB,
                setting: GUID_USB_SUSPEND,
                ac_value: ac_usb,
                dc_value: dc_usb,
                ac_label: "Disabled (0)".to_string(),
                dc_label: "Enabled (1)".to_string(),
            },
            PowerSetting {
                key: "disk_idle",
                subgroup: SUB_DISK,
                setting: GUID_DISK_IDLE,
                ac_value: ac_disk_idle,
                dc_value: dc_disk_idle,
                ac_label: "Never (0)".to_string(),
                dc_label: "5 min (300s)".to_string(),
            },
        ];

        if mode == "intel_hybrid" || (mode == "competitive" && cpu_vendor == "intel") {
            // 2 = Prefer performant processors (P-Cores) on AC; 5 = Automatic on DC
            settings.push(PowerSetting {
                key: "sched_policy",
                subgroup: SUB_PROCESSOR,
                setting: GUID_SCHEDPOLICY,
                ac_value: 2,
                dc_value: 5,
                ac_label: "Prefer P-Cores (2)".to_string(),
                dc_label: "Automatic (5)".to_string(),
            });
            settings.push(PowerSetting {
                key: "short_sched_policy",
                subgroup: SUB_PROCESSOR,
                setting: GUID_SHORTSCHEDPOLICY,
                ac_value: 2,
                dc_value: 5,
                ac_label: "Prefer P-Cores (2)".to_string(),
                dc_label: "Automatic (5)".to_string(),
            });
        }

        Ok(ForgedPowerPlan {
            mode: mode.to_string(),
            display_name: display_name.to_string(),
            pow_filename: pow_filename.to_string(),
            base_guid: SCHEME_BALANCED,
            settings,
        })
    }

    pub fn build_script(plan: &ForgedPowerPlan, export_path: Option<&Path>) -> String {
        let mut cmds = String::new();
        for s in &plan.settings {
            cmds.push_str(&format!(
                "        powercfg /setacvalueindex $guid {} {} {} 2>$null | Out-Null; if ($LASTEXITCODE -eq 0) {{ $appliedParams++ }} else {{ $skippedParams++ }}\n",
                s.subgroup, s.setting, s.ac_value
            ));
            cmds.push_str(&format!(
                "        powercfg /setdcvalueindex $guid {} {} {} 2>$null | Out-Null; if ($LASTEXITCODE -eq 0) {{ $appliedParams++ }} else {{ $skippedParams++ }}\n",
                s.subgroup, s.setting, s.dc_value
            ));
        }

        let export_block = if let Some(p) = export_path {
            let escaped = p.display().to_string().replace('\'', "''");
            format!(
                r#"
        $powPath = '{escaped}'
        $powDir = Split-Path -Parent $powPath
        if (-not (Test-Path -LiteralPath $powDir)) {{ New-Item -ItemType Directory -Path $powDir -Force | Out-Null }}
        if (Test-Path -LiteralPath $powPath) {{ Remove-Item -LiteralPath $powPath -Force }}
        powercfg /export $powPath $guid 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $powPath)) {{
            $exportedPath = $powPath
        }} else {{
            $ok = $false
            $msg = "Plan aplicado, pero powercfg /export fallo al guardar $powPath."
        }}
"#
            )
        } else {
            String::new()
        };

        format!(
            r#"
$mode = '{mode}'
$name = '{name}'
$base = '{base}'
$ok = $false; $guid = ''; $exportedPath = ''; $activeGuid = ''; $activeName = ''; $msg = ''
$appliedParams = 0; $skippedParams = 0
$ErrorActionPreference = 'Continue'
try {{
    $namePattern = '\(' + [regex]::Escape($name) + '\)'
    $existing = (powercfg /list | Where-Object {{ $_ -match $namePattern }} | Select-Object -First 1)
    if ($existing -and ($existing.ToString() -match '([0-9a-fA-F-]{{36}})')) {{
        $guid = $Matches[1]
    }} else {{
        $dup = (powercfg /duplicatescheme $base 2>&1 | Out-String)
        if ($dup -match '([0-9a-fA-F-]{{36}})') {{
            $guid = $Matches[1]
            powercfg /changename $guid "$name" "Clean-room plan forged by ISOMETRY AETHER Power Forge" 2>$null | Out-Null
        }}
    }}
    if ($guid) {{
{cmds}        powercfg /setactive $guid 2>$null | Out-Null
        $ok = ($LASTEXITCODE -eq 0 -and $appliedParams -gt 0)
        $msg = if ($ok -and $skippedParams -gt 0) {{ "Plan forjado y activado: $name ($appliedParams aplicados, $skippedParams omitidos por CPU/SO)" }} elseif ($ok) {{ "Plan forjado y activado: $name" }} else {{ "Error al activar $name (requiere Administrador)." }}
        if ($ok) {{{export_block}        }}
    }} else {{
        $msg = "No se pudo clonar el esquema base Windows Equilibrado."
    }}
    $apOut = (powercfg /getactivescheme 2>$null | Out-String).Trim()
    if ($apOut -match '([0-9a-fA-F-]{{36}})\s*\((.+)\)') {{
        $activeGuid = $Matches[1].ToLowerInvariant()
        $activeName = $Matches[2].Trim()
    }}
    $planList = New-Object 'System.Collections.Generic.List[object]'
    foreach ($ln in @(powercfg /list 2>$null)) {{
        $s = [string]$ln
        if ($s -match '([0-9a-fA-F]{{8}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{12}})\s*\(([^)]+)\)') {{
            $g = $Matches[1].ToLowerInvariant()
            $planList.Add([ordered]@{{ guid = $g; name = $Matches[2].Trim(); active = [bool](($s -match '\*\s*$') -or ($g -eq $activeGuid)); protected = ($g -eq '381b4222-f694-41f0-9685-ff5bb260df2e') }})
        }}
    }}
}} catch {{
    $ok = $false; $msg = $_.Exception.Message
}}
Write-Output ("__ISO_JSON__" + ([ordered]@{{
    ok = $ok
    mode = $mode
    name = $name
    guid = $guid
    settingCount = {setting_count}
    appliedParams = $appliedParams
    skippedParams = $skippedParams
    exportedPath = $exportedPath
    activePowerPlan = [ordered]@{{ guid = $activeGuid; name = $activeName }}
    installedPowerPlans = @($planList.ToArray())
    message = $msg
}} | ConvertTo-Json -Depth 5 -Compress))
"#,
            mode = plan.mode,
            name = plan.display_name.replace('\'', "''"),
            base = plan.base_guid,
            cmds = cmds,
            export_block = export_block,
            setting_count = plan.settings.len()
        )
    }
}

#[tauri::command]
async fn forge_and_apply_power_plan(
    payload: power_forge::PowerForgeRequest,
) -> Result<Value, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let plan = power_forge::synthesize(&payload)?;
        let root = find_project_root()?;
        let export_path = if payload.export_pow {
            Some(root.join("Profiles").join("Power").join(&plan.pow_filename))
        } else {
            None
        };
        let script = power_forge::build_script(&plan, export_path.as_deref());
        run_ps_json(&root, &script)
    })
    .await
    .map_err(|e| e.to_string())?
}

fn validate_power_guid(raw: &str) -> Result<String, String> {
    let g = raw.trim().to_ascii_lowercase();
    let bytes = g.as_bytes();
    let valid = bytes.len() == 36
        && bytes.iter().enumerate().all(|(i, &b)| match i {
            8 | 13 | 18 | 23 => b == b'-',
            _ => b.is_ascii_hexdigit(),
        });
    if !valid {
        return Err(format!("GUID de plan de energia no valido: {}", raw));
    }
    Ok(g)
}

fn build_activate_power_plan_script(guid_raw: &str) -> Result<String, String> {
    let guid = validate_power_guid(guid_raw)?;
    Ok(format!(
        r#"
$ErrorActionPreference = 'Continue'
$target = '{guid}'
$ok = $false
$msg = ''
$activeGuid = ''
$activeName = ''
$planList = New-Object 'System.Collections.Generic.List[object]'
try {{
    powercfg /setactive $target 2>$null | Out-Null
    $ok = ($LASTEXITCODE -eq 0)
    $msg = if ($ok) {{ "Plan de energia activado." }} else {{ "No se pudo activar el plan (requiere Administrador)." }}
    $apOut = (powercfg /getactivescheme 2>$null | Out-String).Trim()
    if ($apOut -match '([0-9a-fA-F-]{{36}})\s*\((.+)\)') {{
        $activeGuid = $Matches[1].ToLowerInvariant()
        $activeName = $Matches[2].Trim()
    }}
    foreach ($ln in @(powercfg /list 2>$null)) {{
        $s = [string]$ln
        if ($s -match '([0-9a-fA-F]{{8}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{12}})\s*\(([^)]+)\)') {{
            $g = $Matches[1].ToLowerInvariant()
            $planList.Add([ordered]@{{ guid = $g; name = $Matches[2].Trim(); active = [bool](($s -match '\*\s*$') -or ($g -eq $activeGuid)); protected = ($g -eq '381b4222-f694-41f0-9685-ff5bb260df2e') }})
        }}
    }}
}} catch {{
    $ok = $false; $msg = $_.Exception.Message
}}
Write-Output ("__ISO_JSON__" + ([ordered]@{{ ok = $ok; activePowerPlan = [ordered]@{{ guid = $activeGuid; name = $activeName }}; installedPowerPlans = @($planList.ToArray()); message = $msg }} | ConvertTo-Json -Depth 5 -Compress))
"#,
        guid = guid
    ))
}

fn build_delete_power_plan_script(guid_raw: &str) -> Result<String, String> {
    let guid = validate_power_guid(guid_raw)?;
    if guid == power_forge::SCHEME_BALANCED {
        return Err("No se puede eliminar Windows Equilibrado (plan base protegido).".to_string());
    }
    Ok(format!(
        r#"
$ErrorActionPreference = 'Continue'
$target = '{guid}'
$balanced = '{balanced}'
$ok = $false
$msg = ''
$activeGuid = ''
$activeName = ''
$planList = New-Object 'System.Collections.Generic.List[object]'
try {{
    $apOut = (powercfg /getactivescheme 2>$null | Out-String).Trim()
    if ($apOut -match '([0-9a-fA-F-]{{36}})' -and $Matches[1].ToLowerInvariant() -eq $target) {{
        powercfg /setactive $balanced 2>$null | Out-Null
    }}
    powercfg /delete $target 2>$null | Out-Null
    $ok = ($LASTEXITCODE -eq 0)
    $msg = if ($ok) {{ "Plan de energia eliminado." }} else {{ "No se pudo eliminar el plan (requiere Administrador o esta protegido por el sistema)." }}
    $apOut2 = (powercfg /getactivescheme 2>$null | Out-String).Trim()
    if ($apOut2 -match '([0-9a-fA-F-]{{36}})\s*\((.+)\)') {{
        $activeGuid = $Matches[1].ToLowerInvariant()
        $activeName = $Matches[2].Trim()
    }}
    foreach ($ln in @(powercfg /list 2>$null)) {{
        $s = [string]$ln
        if ($s -match '([0-9a-fA-F]{{8}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{12}})\s*\(([^)]+)\)') {{
            $g = $Matches[1].ToLowerInvariant()
            $planList.Add([ordered]@{{ guid = $g; name = $Matches[2].Trim(); active = [bool](($s -match '\*\s*$') -or ($g -eq $activeGuid)); protected = ($g -eq '381b4222-f694-41f0-9685-ff5bb260df2e') }})
        }}
    }}
}} catch {{
    $ok = $false; $msg = $_.Exception.Message
}}
Write-Output ("__ISO_JSON__" + ([ordered]@{{ ok = $ok; deletedGuid = $target; activePowerPlan = [ordered]@{{ guid = $activeGuid; name = $activeName }}; installedPowerPlans = @($planList.ToArray()); message = $msg }} | ConvertTo-Json -Depth 5 -Compress))
"#,
        guid = guid,
        balanced = power_forge::SCHEME_BALANCED
    ))
}

#[tauri::command]
async fn activate_installed_power_plan(guid: String) -> Result<Value, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let root = find_project_root()?;
        let script = build_activate_power_plan_script(&guid)?;
        run_ps_json(&root, &script)
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn delete_installed_power_plan(guid: String) -> Result<Value, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let root = find_project_root()?;
        let script = build_delete_power_plan_script(&guid)?;
        run_ps_json(&root, &script)
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn apply_power_plan(plan_id: String) -> Result<Value, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let root = find_project_root()?;
        let script = build_power_plan_script(&plan_id)?;
        run_ps_json(&root, &script)
    })
    .await
    .map_err(|e| e.to_string())?
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct GameOptimizePayload {
    name: String,
    executable: String,
    #[serde(default)]
    install_dir: String,
    #[serde(default)]
    preset: String,
    #[serde(default)]
    revert: bool,
}

fn sanitize_game_exe_name(raw: &str) -> Result<String, String> {
    let leaf = Path::new(raw)
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("")
        .trim();
    if leaf.is_empty()
        || leaf.len() > 140
        || !leaf.to_ascii_lowercase().ends_with(".exe")
        || !leaf
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '.' | ' '))
    {
        return Err(format!("Ejecutable de juego no valido: {}", raw));
    }
    Ok(leaf.to_string())
}

fn build_game_optimize_payload(payload: &GameOptimizePayload) -> Result<String, String> {
    let exe_leaf = sanitize_game_exe_name(&payload.executable)?;
    let preset = match payload.preset.as_str() {
        "balanced" => "balanced",
        _ => "competitive",
    };
    let clean_full_path = payload.executable.trim().replace(['\r', '\n', '\0'], "");
    let clean_install_dir = payload.install_dir.trim().replace(['\r', '\n', '\0'], "");
    let clean_name = payload.name.trim().replace(['\r', '\n', '\0'], "");
    if clean_name.len() > 160 || clean_full_path.len() > 400 || clean_install_dir.len() > 400 {
        return Err("Parametros de juego fuera de rango permitido.".to_string());
    }
    let obj = serde_json::json!({
        "exeLeaf": exe_leaf,
        "exePath": clean_full_path,
        "installDir": clean_install_dir,
        "gameName": clean_name,
        "preset": preset,
        "revert": payload.revert,
    });
    serde_json::to_string(&obj).map_err(|e| e.to_string())
}

const GAME_OPTIMIZE_SCRIPT: &str = r#"
$rawJson = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($env:ISO_PAYLOAD_B64))
$req = $rawJson | ConvertFrom-Json
$exeLeaf = [string]$req.exeLeaf
$exePath = [string]$req.exePath
$installDir = [string]$req.installDir
$gameName = [string]$req.gameName
$preset = [string]$req.preset
$revert = [bool]$req.revert
$ok = $false; $applied = 0; $msg = ''; $targetExe = $exeLeaf; $targetPath = $exePath
$ErrorActionPreference = 'Continue'
try {
    # Resolve real shipping executable for Unreal/Riot launchers (e.g. VALORANT -> VALORANT-Win64-Shipping.exe)
    if ($exeLeaf -ieq 'VALORANT.exe' -or $gameName -match '(?i)valorant') {
        $targetExe = 'VALORANT-Win64-Shipping.exe'
        if ($installDir) {
            $ship = Join-Path $installDir 'ShooterGame\Binaries\Win64\VALORANT-Win64-Shipping.exe'
            if (Test-Path -LiteralPath $ship -PathType Leaf) { $targetPath = $ship }
        }
    } elseif (-not $targetPath -and $installDir -and (Test-Path -LiteralPath $installDir -PathType Container)) {
        $cand = Join-Path $installDir $exeLeaf
        if (Test-Path -LiteralPath $cand -PathType Leaf) { $targetPath = $cand }
    }

    $ifeoPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$targetExe\PerfOptions"
    $gpuPrefs = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    $compatLayers = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
    $backupDir = Join-Path $PWD 'Profiles\GameBackups'
    $backupFile = Join-Path $backupDir ("$targetExe.json")
    $ifeoErr = ''

    if ($revert) {
        if (-not (Test-Path -LiteralPath $backupFile -PathType Leaf)) {
            $ok = $false
            $msg = "No existe respaldo de ISOMETRY para $gameName ($targetExe); se conservan tus preferencias previas."
        } else {
            $snap = Get-Content -LiteralPath $backupFile -Raw -Encoding UTF8 | ConvertFrom-Json
            $snapPath = if ($snap.targetPath) { [string]$snap.targetPath } else { $targetPath }
            if ($snap.ifeoModified) {
                try {
                    if ($snap.ifeoCpuExisted) {
                        if (-not (Test-Path -LiteralPath $ifeoPath)) { New-Item -Path $ifeoPath -Force -ErrorAction Stop | Out-Null }
                        New-ItemProperty -LiteralPath $ifeoPath -Name 'CpuPriorityClass' -Value ([int]$snap.ifeoCpuValue) -PropertyType DWord -Force -ErrorAction Stop | Out-Null
                    } elseif (Test-Path -LiteralPath $ifeoPath) {
                        Remove-ItemProperty -LiteralPath $ifeoPath -Name 'CpuPriorityClass' -ErrorAction SilentlyContinue
                    }
                    if ($snap.ifeoIoExisted) {
                        if (-not (Test-Path -LiteralPath $ifeoPath)) { New-Item -Path $ifeoPath -Force -ErrorAction Stop | Out-Null }
                        New-ItemProperty -LiteralPath $ifeoPath -Name 'IoPriority' -Value ([int]$snap.ifeoIoValue) -PropertyType DWord -Force -ErrorAction Stop | Out-Null
                    } elseif (Test-Path -LiteralPath $ifeoPath) {
                        Remove-ItemProperty -LiteralPath $ifeoPath -Name 'IoPriority' -ErrorAction SilentlyContinue
                    }
                    $applied++
                } catch {
                    $ifeoErr = $_.Exception.Message
                }
            }
            $revertErrs = New-Object 'System.Collections.Generic.List[string]'
            if ($snap.gpuModified -and $snapPath) {
                try {
                    if ($snap.gpuPrefExisted) {
                        if (-not (Test-Path -LiteralPath $gpuPrefs)) { New-Item -Path $gpuPrefs -Force -ErrorAction Stop | Out-Null }
                        New-ItemProperty -LiteralPath $gpuPrefs -Name $snapPath -Value ([string]$snap.gpuPrefValue) -PropertyType String -Force -ErrorAction Stop | Out-Null
                    } elseif (Test-Path -LiteralPath $gpuPrefs) {
                        $gpNow = Get-ItemProperty -LiteralPath $gpuPrefs -ErrorAction Stop
                        if ($gpNow.PSObject.Properties[$snapPath]) {
                            Remove-ItemProperty -LiteralPath $gpuPrefs -Name $snapPath -ErrorAction Stop
                        }
                    }
                    $applied++
                } catch {
                    $revertErrs.Add("GPU: $($_.Exception.Message)")
                }
            }
            if ($snap.compatModified -and $snapPath) {
                try {
                    if ($snap.compatExisted) {
                        if (-not (Test-Path -LiteralPath $compatLayers)) { New-Item -Path $compatLayers -Force -ErrorAction Stop | Out-Null }
                        New-ItemProperty -LiteralPath $compatLayers -Name $snapPath -Value ([string]$snap.compatValue) -PropertyType String -Force -ErrorAction Stop | Out-Null
                    } elseif (Test-Path -LiteralPath $compatLayers) {
                        $clNow = Get-ItemProperty -LiteralPath $compatLayers -ErrorAction Stop
                        if ($clNow.PSObject.Properties[$snapPath]) {
                            Remove-ItemProperty -LiteralPath $compatLayers -Name $snapPath -ErrorAction Stop
                        }
                    }
                    $applied++
                } catch {
                    $revertErrs.Add("Compat/FSO: $($_.Exception.Message)")
                }
            }
            if ($ifeoErr) {
                $ok = $false
                $msg = "Se requieren permisos de Administrador para revertir IFEO de $gameName ($targetExe)."
            } elseif ($revertErrs.Count -gt 0) {
                $ok = $false
                $msg = "Reversion parcial de $gameName ($targetExe); se conserva el respaldo: $($revertErrs -join '; ')"
            } else {
                Remove-Item -LiteralPath $backupFile -Force -ErrorAction SilentlyContinue
                $ok = $true
                $msg = "Preferencias previas restauradas para $gameName ($targetExe)"
            }
        }
    } else {
        # Capture exact prior state BEFORE mutating (only if no snapshot already exists)
        $ifeoCpuExisted = $false; $ifeoCpuVal = $null
        $ifeoIoExisted = $false; $ifeoIoVal = $null
        $gpuPrefExisted = $false; $gpuPrefVal = $null
        $compatExisted = $false; $compatVal = $null
        if (Test-Path -LiteralPath $ifeoPath) {
            $p = Get-ItemProperty -LiteralPath $ifeoPath -ErrorAction SilentlyContinue
            if ($p -and $p.PSObject.Properties['CpuPriorityClass']) { $ifeoCpuExisted = $true; $ifeoCpuVal = [int]$p.CpuPriorityClass }
            if ($p -and $p.PSObject.Properties['IoPriority']) { $ifeoIoExisted = $true; $ifeoIoVal = [int]$p.IoPriority }
        }
        if ($targetPath -and (Test-Path -LiteralPath $gpuPrefs)) {
            $gp = Get-ItemProperty -LiteralPath $gpuPrefs -ErrorAction SilentlyContinue
            if ($gp -and $gp.PSObject.Properties[$targetPath]) { $gpuPrefExisted = $true; $gpuPrefVal = [string]$gp.PSObject.Properties[$targetPath].Value }
        }
        if ($targetPath -and (Test-Path -LiteralPath $compatLayers)) {
            $cl = Get-ItemProperty -LiteralPath $compatLayers -ErrorAction SilentlyContinue
            if ($cl -and $cl.PSObject.Properties[$targetPath]) { $compatExisted = $true; $compatVal = [string]$cl.PSObject.Properties[$targetPath].Value }
        }

        # Persist exact prior-state snapshot to disk BEFORE any registry mutation (fail-closed)
        $createdBackupNow = $false
        if (-not (Test-Path -LiteralPath $backupFile -PathType Leaf)) {
            if (-not (Test-Path -LiteralPath $backupDir -PathType Container)) {
                New-Item -ItemType Directory -Path $backupDir -Force -ErrorAction Stop | Out-Null
            }
            $snapObj = [ordered]@{
                managedByIsometry = $true
                gameName = $gameName
                targetExe = $targetExe
                targetPath = $targetPath
                ifeoModified = $true
                ifeoCpuExisted = $ifeoCpuExisted
                ifeoCpuValue = $ifeoCpuVal
                ifeoIoExisted = $ifeoIoExisted
                ifeoIoValue = $ifeoIoVal
                gpuModified = $true
                gpuPrefExisted = $gpuPrefExisted
                gpuPrefValue = $gpuPrefVal
                compatModified = ($preset -eq 'competitive')
                compatExisted = $compatExisted
                compatValue = $compatVal
            }
            $tmpBackup = "$backupFile.tmp"
            [System.IO.File]::WriteAllText($tmpBackup, ($snapObj | ConvertTo-Json -Depth 4), [System.Text.Encoding]::UTF8)
            Move-Item -LiteralPath $tmpBackup -Destination $backupFile -Force -ErrorAction Stop
            $createdBackupNow = $true
        }

        $ifeoModified = $false; $gpuOk = $false; $compatModified = $false
        # 1. IFEO High CPU + I/O Priority (HKLM — requires Administrator)
        try {
            if (-not (Test-Path -LiteralPath $ifeoPath)) {
                New-Item -Path $ifeoPath -Force -ErrorAction Stop | Out-Null
            }
            New-ItemProperty -LiteralPath $ifeoPath -Name 'CpuPriorityClass' -Value 3 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
            New-ItemProperty -LiteralPath $ifeoPath -Name 'IoPriority' -Value 3 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
            $applied += 2
            $ifeoModified = $true
        } catch {
            $ifeoErr = $_.Exception.Message
        }

        # 2. Windows DirectX High-Performance GPU Preference (HKCU — forces discrete NVIDIA/AMD on Optimus)
        if ($targetPath -and (Test-Path -LiteralPath $targetPath -PathType Leaf)) {
            try {
                if (-not (Test-Path -LiteralPath $gpuPrefs)) {
                    New-Item -Path $gpuPrefs -Force -ErrorAction Stop | Out-Null
                }
                New-ItemProperty -LiteralPath $gpuPrefs -Name $targetPath -Value 'GpuPreference=2;' -PropertyType String -Force -ErrorAction Stop | Out-Null
                $applied++
                $gpuOk = $true

                # 3. Disable Fullscreen Optimizations per-executable on Competitive preset
                if ($preset -eq 'competitive') {
                    if (-not (Test-Path -LiteralPath $compatLayers)) {
                        New-Item -Path $compatLayers -Force -ErrorAction Stop | Out-Null
                    }
                    New-ItemProperty -LiteralPath $compatLayers -Name $targetPath -Value '~ DISABLEDXMAXIMIZEDWINDOWEDMODE HIGHDPIAWARE' -PropertyType String -Force -ErrorAction Stop | Out-Null
                    $applied++
                    $compatModified = $true
                }
            } catch {
                if (-not $ifeoErr) { $ifeoErr = $_.Exception.Message }
            }
        }
        if ($applied -eq 0 -and $createdBackupNow -and (Test-Path -LiteralPath $backupFile -PathType Leaf)) {
            Remove-Item -LiteralPath $backupFile -Force -ErrorAction SilentlyContinue
        }
        if ($ifeoErr -and -not $gpuOk) {
            $ok = $false
            $msg = "Error al optimizar $gameName (ejecuta como Administrador): $ifeoErr"
        } elseif ($ifeoErr -and $gpuOk) {
            $ok = $true
            $msg = "GPU Alto Rend. aplicada para $gameName (ejecuta como Administrador para CPU/IO IFEO)."
        } else {
            $ok = ($applied -gt 0)
            $msg = if ($ok) { "Optimizado $gameName ($targetExe): CPU/IO Alto + GPU Alto Rend." } else { "No se aplicaron cambios para $gameName." }
        }
    }
} catch {
    $ok = $false; $msg = $_.Exception.Message
}
Write-Output ("__ISO_JSON__" + ([ordered]@{
    ok = $ok
    game = $gameName
    targetExe = $targetExe
    targetPath = $targetPath
    applied = $applied
    reverted = $revert
    message = $msg
} | ConvertTo-Json -Depth 4 -Compress))
"#;

#[tauri::command]
async fn optimize_detected_game(payload: GameOptimizePayload) -> Result<Value, String> {
    let payload_json = build_game_optimize_payload(&payload)?;
    tauri::async_runtime::spawn_blocking(move || {
        let root = find_project_root()?;
        run_ps_json_with_payload(&root, GAME_OPTIMIZE_SCRIPT, Some(&payload_json))
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
fn open_win_setting(uri: String) -> Result<(), String> {
    let allowed = [
        "ms-settings:gaming-gamemode",
        "ms-settings:display-advancedgraphics",
        "ms-settings:display",
        "ms-settings:startupapps",
        "ms-settings:powersleep",
        "ms-settings:delivery-optimization-advanced",
    ];
    if !allowed.contains(&uri.as_str()) {
        return Err("URI de configuracion no permitida".to_string());
    }
    Command::new("cmd")
        .args(["/c", "start", "", &uri])
        .creation_flags(CREATE_NO_WINDOW)
        .spawn()
        .map_err(|e| e.to_string())?;
    Ok(())
}

#[tauri::command]
fn set_window_backdrop(app: tauri::AppHandle, theme: String) -> Result<(), String> {
    if let Some(win) = app.get_webview_window("main") {
        let _ = window_vibrancy::clear_mica(&win);
        let _ = window_vibrancy::clear_acrylic(&win);
        match theme.as_str() {
            "fluent-glass" => {
                let _ = window_vibrancy::apply_acrylic(&win, Some((14, 20, 28, 175)));
            }
            "win11-dark" => {
                let _ = window_vibrancy::apply_mica(&win, Some(true));
            }
            "win11-light" => {
                let _ = window_vibrancy::apply_mica(&win, Some(false));
            }
            _ => {
                let _ = window_vibrancy::apply_mica(&win, Some(true));
            }
        }
    }
    Ok(())
}

#[tauri::command]
async fn run_health_scan(skip_deep_clean: Option<bool>) -> Result<Value, String> {
    let root = find_project_root()?;
    let script = if skip_deep_clean.unwrap_or(false) {
        r#"
. "$PWD\Engine\HealthScan.ps1"
$res = Invoke-HealthScan -SkipDeepClean
Write-Output ("__ISO_JSON__" + ($res | ConvertTo-Json -Depth 7 -Compress))
"#
    } else {
        r#"
. "$PWD\Engine\HealthScan.ps1"
$res = Invoke-HealthScan
Write-Output ("__ISO_JSON__" + ($res | ConvertTo-Json -Depth 7 -Compress))
"#
    };
    tauri::async_runtime::spawn_blocking(move || run_ps_json_with_payload(&root, script, None))
        .await
        .map_err(|e| e.to_string())?
}

fn expand_win_env(raw: &str) -> String {
    let mut out = raw.to_string();
    for (var, val) in [
        ("%TEMP%", std::env::var("TEMP").unwrap_or_default()),
        ("%WINDIR%", std::env::var("WINDIR").unwrap_or_else(|_| "C:\\Windows".to_string())),
        ("%LOCALAPPDATA%", std::env::var("LOCALAPPDATA").unwrap_or_default()),
        ("%APPDATA%", std::env::var("APPDATA").unwrap_or_default()),
        ("%PROGRAMDATA%", std::env::var("ProgramData").unwrap_or_default()),
    ] {
        if !val.is_empty() {
            out = out.replace(var, &val);
        }
    }
    out
}

fn is_meta_reparse(m: &std::fs::Metadata) -> bool {
    use std::os::windows::fs::MetadataExt;
    const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x0400;
    m.file_type().is_symlink() || (m.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT) != 0
}

fn is_reparse_point(path: &Path) -> bool {
    match std::fs::symlink_metadata(path) {
        Ok(m) => is_meta_reparse(&m),
        Err(_) => false,
    }
}

fn is_reparse_or_err(path: &Path) -> bool {
    match std::fs::symlink_metadata(path) {
        Ok(m) => is_meta_reparse(&m),
        Err(_) => true,
    }
}

fn has_reparse_ancestor(path: &Path) -> bool {
    for anc in path.ancestors() {
        if is_reparse_or_err(anc) {
            return true;
        }
    }
    false
}

fn normalize_win_path_lower(path: &Path) -> String {
    path.to_string_lossy()
        .replace('/', "\\")
        .trim_end_matches('\\')
        .to_ascii_lowercase()
}

fn is_within_dir(child: &Path, parent: &Path) -> bool {
    let c = normalize_win_path_lower(child);
    let p = normalize_win_path_lower(parent);
    if p.is_empty() {
        return false;
    }
    c == p || c.starts_with(&format!("{}\\", p))
}

fn is_drive_root(path: &Path) -> bool {
    let norm = normalize_win_path_lower(path);
    if norm.len() == 2 && norm.as_bytes()[0].is_ascii_alphabetic() && norm.as_bytes()[1] == b':' {
        return true;
    }
    match path.ancestors().last() {
        Some(last) => normalize_win_path_lower(last) == norm,
        None => false,
    }
}

fn is_file_older_than(meta: &std::fs::Metadata, now: std::time::SystemTime, min_age_secs: u64) -> bool {
    meta.modified()
        .ok()
        .and_then(|m| now.duration_since(m).ok())
        .map(|d| d.as_secs() >= min_age_secs)
        .unwrap_or(false)
}

fn matches_cleaner_filter(name: &str, patterns: &[String], exts: &[String]) -> bool {
    if patterns.is_empty() && exts.is_empty() {
        return true;
    }
    let nl = name.to_ascii_lowercase();
    if !patterns.is_empty() {
        let hit = patterns.iter().any(|pl| {
            if let Some(rest) = pl.strip_suffix('*') {
                nl.starts_with(rest)
            } else if let Some(rest) = pl.strip_prefix('*') {
                nl.ends_with(rest)
            } else if let Some((pre, suf)) = pl.split_once('*') {
                nl.starts_with(pre) && nl.ends_with(suf)
            } else {
                nl == *pl
            }
        });
        if !hit {
            return false;
        }
    }
    if !exts.is_empty() && !exts.iter().any(|el| nl.ends_with(el.as_str())) {
        return false;
    }
    true
}

fn extract_rule_filters_and_paths(r: &Value) -> (Vec<String>, Vec<String>, Vec<PathBuf>) {
    let patterns: Vec<String> = r
        .get("filePatterns")
        .and_then(|v| v.as_array())
        .map(|a| a.iter().filter_map(|x| x.as_str().map(|s| s.to_ascii_lowercase())).collect())
        .unwrap_or_default();
    let exts: Vec<String> = r
        .get("extensions")
        .and_then(|v| v.as_array())
        .map(|a| a.iter().filter_map(|x| x.as_str().map(|s| s.to_ascii_lowercase())).collect())
        .unwrap_or_default();

    let mut target_paths: Vec<PathBuf> = Vec::new();
    if let Some(cr) = r.get("chromiumRoot").and_then(|v| v.as_str()) {
        let base = PathBuf::from(expand_win_env(cr));
        if let Ok(ents) = std::fs::read_dir(&base) {
            for ent in ents.flatten() {
                let fname = ent.file_name().to_string_lossy().to_string();
                if fname == "Default" || fname.starts_with("Profile ") || fname == "Guest Profile" {
                    for sub in ["Cache\\Cache_Data", "Code Cache\\js", "GPUCache"] {
                        let cand = ent.path().join(sub);
                        if cand.is_dir() {
                            target_paths.push(cand);
                        }
                    }
                }
            }
        }
    } else if let Some(fr) = r.get("firefoxRoot").and_then(|v| v.as_str()) {
        let base = PathBuf::from(expand_win_env(fr));
        if let Ok(ents) = std::fs::read_dir(&base) {
            for ent in ents.flatten() {
                let cand = ent.path().join("cache2");
                if cand.is_dir() {
                    target_paths.push(cand);
                }
            }
        }
    } else if let Some(arr) = r.get("paths").and_then(|v| v.as_array()) {
        for item in arr {
            if let Some(ps) = item.as_str() {
                let exp = expand_win_env(ps);
                if !exp.is_empty() {
                    target_paths.push(PathBuf::from(exp));
                }
            }
        }
    }
    (patterns, exts, target_paths)
}

fn scan_dir_stats_native(
    path: &Path,
    min_age_secs: u64,
    patterns: &[String],
    exts: &[String],
    app_root: &Path,
) -> (u64, u64) {
    if is_drive_root(path) || has_reparse_ancestor(path) || is_within_dir(path, app_root) {
        return (0, 0);
    }
    let Ok(meta) = std::fs::symlink_metadata(path) else { return (0, 0) };
    if is_meta_reparse(&meta) { return (0, 0); }
    let now = std::time::SystemTime::now();
    let max_files: u64 = 300_000;
    let mut files: u64 = 0;
    let mut bytes: u64 = 0;

    if meta.is_file() {
        let name = path.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
        if matches_cleaner_filter(&name, patterns, exts) && is_file_older_than(&meta, now, min_age_secs) {
            return (1, meta.len());
        }
        return (0, 0);
    }

    let mut stack = vec![path.to_path_buf()];
    while let Some(dir) = stack.pop() {
        if files >= max_files { break; }
        let Ok(entries) = std::fs::read_dir(&dir) else { continue };
        for ent in entries.flatten() {
            if files >= max_files { break; }
            let p = ent.path();
            if is_within_dir(&p, app_root) { continue; }
            let Ok(m) = std::fs::symlink_metadata(&p) else { continue };
            if is_meta_reparse(&m) { continue; }
            if m.is_dir() {
                stack.push(p);
                continue;
            }
            if !m.is_file() { continue; }
            let name = ent.file_name().to_string_lossy().to_string();
            if !matches_cleaner_filter(&name, patterns, exts) { continue; }
            if !is_file_older_than(&m, now, min_age_secs) { continue; }
            files += 1;
            bytes = bytes.saturating_add(m.len());
        }
    }
    (files, bytes)
}

fn fast_analyze_deep_clean_native(root: &Path, min_age_hours: u64) -> Result<Value, String> {
    let rules_path = root.join("Engine").join("CleanerRules.json");
    let raw = std::fs::read_to_string(&rules_path)
        .map_err(|e| format!("No se pudo leer CleanerRules.json: {}", e))?;
    let rules: Vec<Value> = serde_json::from_str(&raw)
        .map_err(|e| format!("CleanerRules.json invalido: {}", e))?;
    let min_age_secs = min_age_hours.saturating_mul(3600);
    let mut total_bytes: u64 = 0;
    let mut total_files: u64 = 0;
    let mut out_cats: Vec<Value> = Vec::new();

    for r in rules {
        let id = r.get("id").and_then(|v| v.as_str()).unwrap_or("").to_string();
        if id.is_empty() { continue; }
        let group = r.get("group").and_then(|v| v.as_str()).unwrap_or("system");
        let name = r.get("name").and_then(|v| v.as_str()).unwrap_or(&id);
        let name_en = r.get("nameEn").and_then(|v| v.as_str()).unwrap_or(name);
        let risk = r.get("risk").and_then(|v| v.as_str()).unwrap_or("Safe");
        let default_checked = r.get("defaultChecked").and_then(|v| v.as_bool()).unwrap_or(false);
        let read_only = r.get("readOnly").and_then(|v| v.as_bool()).unwrap_or(false);
        let special = r.get("special").and_then(|v| v.as_str()).unwrap_or("");

        if special == "win-old" {
            let exists = Path::new("C:\\Windows.old").is_dir();
            out_cats.push(serde_json::json!({
                "Id": id, "Group": group, "Name": name, "NameEn": name_en,
                "Risk": risk, "DefaultChecked": false, "ReadOnly": true,
                "Bytes": 0, "FileCount": if exists { 1 } else { 0 },
                "Note": if exists { "Detectado. Limpia desde Sensor de almacenamiento." } else { "No presente." }
            }));
            continue;
        }
        if special == "recycle" {
            out_cats.push(serde_json::json!({
                "Id": id, "Group": group, "Name": name, "NameEn": name_en,
                "Risk": risk, "DefaultChecked": default_checked, "ReadOnly": false,
                "Bytes": 0, "FileCount": 0,
                "Note": "Se vacía bajo demanda (ignora filtro de 24 h)"
            }));
            continue;
        }

        let (patterns, exts, target_paths) = extract_rule_filters_and_paths(&r);

        let mut cat_files: u64 = 0;
        let mut cat_bytes: u64 = 0;
        for tp in target_paths {
            if is_drive_root(&tp) || has_reparse_ancestor(&tp) || is_within_dir(&tp, root) { continue; }
            let (f, b) = scan_dir_stats_native(&tp, min_age_secs, &patterns, &exts, root);
            cat_files += f;
            cat_bytes = cat_bytes.saturating_add(b);
        }
        total_files += cat_files;
        total_bytes = total_bytes.saturating_add(cat_bytes);
        out_cats.push(serde_json::json!({
            "Id": id, "Group": group, "Name": name, "NameEn": name_en,
            "Risk": risk, "DefaultChecked": default_checked, "ReadOnly": read_only,
            "Bytes": cat_bytes, "FileCount": cat_files, "Note": ""
        }));
    }

    Ok(serde_json::json!({
        "Ok": true,
        "Engine": "rust-native",
        "MinAgeHours": min_age_hours,
        "TotalBytes": total_bytes,
        "TotalFiles": total_files,
        "Categories": out_cats
    }))
}

#[tauri::command]
async fn run_deep_clean_scan() -> Result<Value, String> {
    let root = find_project_root()?;
    tauri::async_runtime::spawn_blocking(move || fast_analyze_deep_clean_native(&root, 24))
        .await
        .map_err(|e| e.to_string())?
}

fn collect_clean_targets_native(
    path: &Path,
    min_age_secs: u64,
    patterns: &[String],
    exts: &[String],
    app_root: &Path,
) -> Vec<(PathBuf, u64)> {
    let mut out = Vec::new();
    if is_drive_root(path) || has_reparse_ancestor(path) || is_within_dir(path, app_root) {
        return out;
    }
    let Ok(meta) = std::fs::symlink_metadata(path) else { return out };
    if is_reparse_point(path) { return out; }
    let now = std::time::SystemTime::now();
    let max_files: usize = 300_000;

    if meta.is_file() {
        let name = path.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
        if matches_cleaner_filter(&name, patterns, exts) && is_file_older_than(&meta, now, min_age_secs) {
            out.push((path.to_path_buf(), meta.len()));
        }
        return out;
    }

    let mut stack = vec![path.to_path_buf()];
    while let Some(dir) = stack.pop() {
        if out.len() >= max_files { break; }
        let Ok(entries) = std::fs::read_dir(&dir) else { continue };
        for ent in entries.flatten() {
            if out.len() >= max_files { break; }
            let p = ent.path();
            if is_within_dir(&p, app_root) { continue; }
            let Ok(m) = std::fs::symlink_metadata(&p) else { continue };
            if is_meta_reparse(&m) { continue; }
            if m.is_dir() { stack.push(p); continue; }
            if !m.is_file() { continue; }
            let name = ent.file_name().to_string_lossy().to_string();
            if !matches_cleaner_filter(&name, patterns, exts) { continue; }
            if !is_file_older_than(&m, now, min_age_secs) { continue; }
            out.push((p, m.len()));
        }
    }
    out
}

fn fast_deep_clean_native(
    app: &tauri::AppHandle,
    root: &Path,
    categories: &[String],
    min_age_hours: u64,
) -> Result<Value, String> {
    use tauri::Emitter;
    let rules_path = root.join("Engine").join("CleanerRules.json");
    let raw = std::fs::read_to_string(&rules_path)
        .map_err(|e| format!("No se pudo leer CleanerRules.json: {}", e))?;
    let rules: Vec<Value> = serde_json::from_str(&raw)
        .map_err(|e| format!("CleanerRules.json invalido: {}", e))?;
    let min_age_secs = min_age_hours.saturating_mul(3600);

    let mut to_delete: Vec<(PathBuf, u64)> = Vec::new();
    let mut recycle_selected = false;

    for r in rules {
        let id = r.get("id").and_then(|v| v.as_str()).unwrap_or("");
        if !categories.iter().any(|c| c == id) { continue; }
        if r.get("readOnly").and_then(|v| v.as_bool()).unwrap_or(false) { continue; }
        if r.get("special").and_then(|v| v.as_str()).unwrap_or("") == "recycle" {
            recycle_selected = true;
            continue;
        }
        let (patterns, exts, target_paths) = extract_rule_filters_and_paths(&r);

        for tp in target_paths {
            if is_drive_root(&tp) || has_reparse_ancestor(&tp) || is_within_dir(&tp, root) { continue; }
            to_delete.extend(collect_clean_targets_native(&tp, min_age_secs, &patterns, &exts, root));
        }
    }

    let total = to_delete.len() + usize::from(recycle_selected);
    let mut done: usize = 0;
    let mut deleted: u64 = 0;
    let mut in_use: u64 = 0;
    let mut failed: u64 = 0;
    let mut freed_bytes: u64 = 0;
    let mut last_emit = std::time::Instant::now();
    let mut safe_dirs: std::collections::HashSet<PathBuf> = std::collections::HashSet::new();
    let mut blocked_dirs: std::collections::HashSet<PathBuf> = std::collections::HashSet::new();
    let mut recycle_error: Option<String> = None;

    let _ = app.emit("deep-clean-progress", serde_json::json!({
        "percent": 0, "done": 0, "total": total, "deleted": 0, "inUse": 0, "freedBytes": 0
    }));

    for (path, len) in to_delete {
        done += 1;
        let parent_blocked = if let Some(parent) = path.parent() {
            if safe_dirs.contains(parent) {
                false
            } else if blocked_dirs.contains(parent) {
                true
            } else if has_reparse_ancestor(parent) {
                blocked_dirs.insert(parent.to_path_buf());
                true
            } else {
                safe_dirs.insert(parent.to_path_buf());
                false
            }
        } else {
            true
        };
        if parent_blocked || is_reparse_or_err(&path) || is_within_dir(&path, root) {
            in_use += 1;
            continue;
        }
        match std::fs::remove_file(&path) {
            Ok(_) => {
                deleted += 1;
                freed_bytes = freed_bytes.saturating_add(len);
            }
            Err(e) => {
                if e.kind() == std::io::ErrorKind::PermissionDenied
                    || matches!(e.raw_os_error(), Some(32) | Some(33) | Some(5))
                {
                    in_use += 1;
                } else {
                    failed += 1;
                }
            }
        }
        if done == total || last_emit.elapsed().as_millis() >= 70 {
            last_emit = std::time::Instant::now();
            let pct = if total > 0 { ((done as f64 / total as f64) * 100.0).round() as u32 } else { 100 };
            let _ = app.emit("deep-clean-progress", serde_json::json!({
                "percent": pct.min(100), "done": done, "total": total,
                "deleted": deleted, "inUse": in_use, "freedBytes": freed_bytes
            }));
        }
    }

    if recycle_selected {
        let script = "Clear-RecycleBin -Force -ErrorAction Stop; Write-Output '__ISO_JSON__{\"Ok\":true}'";
        match run_ps_json_with_payload(root, script, None) {
            Ok(_) => { deleted += 1; }
            Err(e) => {
                failed += 1;
                recycle_error = Some(e.chars().take(200).collect());
            }
        }
        done += 1;
    }

    let _ = app.emit("deep-clean-progress", serde_json::json!({
        "percent": 100, "done": done, "total": total,
        "deleted": deleted, "inUse": in_use, "freedBytes": freed_bytes
    }));

    Ok(serde_json::json!({
        "Ok": failed == 0,
        "Engine": "rust-native",
        "RecycleError": recycle_error,
        "Deleted": deleted,
        "Failed": failed,
        "InUse": in_use,
        "FreedBytes": freed_bytes
    }))
}

#[tauri::command]
async fn run_deep_clean(app: tauri::AppHandle, categories: Vec<String>) -> Result<Value, String> {
    if categories.is_empty() || categories.len() > 30 {
        return Err("Seleccion de categorias invalida.".to_string());
    }
    let allowed = [
        "win-temp", "win-update-cache", "win-prefetch", "win-thumbnails",
        "win-dumps", "win-logs", "win-delivery-opt", "win-recycle",
        "gpu-shader-cache", "app-discord", "app-steam", "app-vscode",
        "app-spotify", "app-teams", "chrome-cache", "edge-cache",
        "brave-cache", "vivaldi-cache", "opera-cache", "firefox-cache",
    ];
    for c in &categories {
        if !allowed.contains(&c.as_str()) {
            return Err(format!("Categoria no permitida: {}", c));
        }
    }
    let root = find_project_root()?;
    tauri::async_runtime::spawn_blocking(move || fast_deep_clean_native(&app, &root, &categories, 24))
        .await
        .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn get_startup_items() -> Result<Value, String> {
    let root = find_project_root()?;
    let script = r#"
. "$PWD\Engine\Startup.ps1"
$items = @(Get-StartupItems)
$res = [pscustomobject]@{ Ok = $true; Items = $items }
Write-Output ("__ISO_JSON__" + ($res | ConvertTo-Json -Depth 5 -Compress))
"#;
    tauri::async_runtime::spawn_blocking(move || run_ps_json_with_payload(&root, script, None))
        .await
        .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn get_disk_health() -> Result<Value, String> {
    let root = find_project_root()?;
    let script = r#"
. "$PWD\Engine\DiskHealth.ps1"
$res = Get-DiskHealthSummary
Write-Output ("__ISO_JSON__" + ($res | ConvertTo-Json -Depth 5 -Compress))
"#;
    tauri::async_runtime::spawn_blocking(move || run_ps_json_with_payload(&root, script, None))
        .await
        .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn get_privacy_scan() -> Result<Value, String> {
    let root = find_project_root()?;
    let script = r#"
. "$PWD\Engine\PrivacyReg.ps1"
$priv = Get-PrivacyAnalysis
$reg = Get-RegistryIssues
$res = [pscustomobject]@{ Ok = $true; Privacy = $priv; RegistryIssues = $reg }
Write-Output ("__ISO_JSON__" + ($res | ConvertTo-Json -Depth 5 -Compress))
"#;
    tauri::async_runtime::spawn_blocking(move || run_ps_json_with_payload(&root, script, None))
        .await
        .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn toggle_startup_item(id: String, enable: bool) -> Result<Value, String> {
    if id.len() < 8 || id.len() > 32 || !id.chars().all(|c| c.is_ascii_hexdigit()) {
        return Err("ID de elemento de inicio invalido.".to_string());
    }
    let root = find_project_root()?;
    let payload = serde_json::json!({ "id": id, "enable": enable }).to_string();
    let script = r#"
. "$PWD\Engine\Startup.ps1"
$raw = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($env:ISO_PAYLOAD_B64))
$req = $raw | ConvertFrom-Json
$res = if ($req.enable) { Enable-StartupItem -Id ([string]$req.id) } else { Disable-StartupItem -Id ([string]$req.id) }
Write-Output ("__ISO_JSON__" + ($res | ConvertTo-Json -Depth 5 -Compress))
"#;
    tauri::async_runtime::spawn_blocking(move || {
        run_ps_json_with_payload(&root, script, Some(&payload))
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn run_privacy_clean(targets: Vec<String>) -> Result<Value, String> {
    if targets.is_empty() || targets.len() > 10 {
        return Err("Seleccion de privacidad invalida.".to_string());
    }
    let allowed = ["recent-docs", "run-mru", "typed-paths", "dns-cache", "jump-lists"];
    for t in &targets {
        if !allowed.contains(&t.as_str()) {
            return Err(format!("Objetivo de privacidad no permitido: {}", t));
        }
    }
    let root = find_project_root()?;
    let payload = serde_json::json!({ "targets": targets }).to_string();
    let script = r#"
. "$PWD\Engine\PrivacyReg.ps1"
$raw = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($env:ISO_PAYLOAD_B64))
$req = $raw | ConvertFrom-Json
$res = Invoke-PrivacyClean -Targets @($req.targets)
Write-Output ("__ISO_JSON__" + ($res | ConvertTo-Json -Depth 5 -Compress))
"#;
    tauri::async_runtime::spawn_blocking(move || {
        run_ps_json_with_payload(&root, script, Some(&payload))
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn restore_privacy_backup(backup_id: String) -> Result<Value, String> {
    if backup_id.len() < 6
        || backup_id.len() > 64
        || !backup_id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
    {
        return Err("ID de respaldo invalido.".to_string());
    }
    let root = find_project_root()?;
    let payload = serde_json::json!({ "backupId": backup_id }).to_string();
    let script = r#"
. "$PWD\Engine\PrivacyReg.ps1"
$raw = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($env:ISO_PAYLOAD_B64))
$req = $raw | ConvertFrom-Json
$res = Restore-RegistryBackup -BackupId ([string]$req.backupId)
Write-Output ("__ISO_JSON__" + ($res | ConvertTo-Json -Depth 4 -Compress))
"#;
    tauri::async_runtime::spawn_blocking(move || {
        run_ps_json_with_payload(&root, script, Some(&payload))
    })
    .await
    .map_err(|e| e.to_string())?
}

fn files_equal_streaming(a: &Path, b: &Path) -> bool {
    use std::io::Read;
    if is_reparse_point(a) || is_reparse_point(b) {
        return false;
    }
    let Ok(mut fa) = std::fs::File::open(a) else { return false };
    let Ok(mut fb) = std::fs::File::open(b) else { return false };
    let mut ba = [0u8; 65536];
    let mut bb = [0u8; 65536];
    loop {
        let Ok(na) = fa.read(&mut ba) else { return false };
        let Ok(nb) = fb.read(&mut bb) else { return false };
        if na != nb { return false; }
        if na == 0 { return true; }
        if ba[..na] != bb[..nb] { return false; }
    }
}

fn fast_scan_folder_native(root_path: &Path, mode: &str) -> Result<Value, String> {
    if has_reparse_ancestor(root_path) || is_reparse_point(root_path) {
        return Err("Ruta invalida o enlace simbolico/reparse bloqueado.".to_string());
    }
    let meta = std::fs::symlink_metadata(root_path)
        .map_err(|e| format!("Carpeta no accesible: {}", e))?;
    if !meta.is_dir() {
        return Err("Ruta invalida o enlace simbolico bloqueado.".to_string());
    }
    let max_files: usize = 25_000;
    let mut stack = vec![root_path.to_path_buf()];
    let mut scanned: usize = 0;

    if mode == "large" {
        let min_bytes: u64 = 50 * 1024 * 1024;
        let mut found: Vec<(u64, String, String)> = Vec::new();
        while let Some(dir) = stack.pop() {
            if scanned >= max_files { break; }
            let Ok(entries) = std::fs::read_dir(&dir) else { continue };
            for ent in entries.flatten() {
                if scanned >= max_files { break; }
                let ep = ent.path();
                if is_reparse_point(&ep) { continue; }
                let Ok(m) = std::fs::symlink_metadata(&ep) else { continue };
                if m.is_dir() { stack.push(ep); continue; }
                if !m.is_file() { continue; }
                scanned += 1;
                if m.len() >= min_bytes {
                    let name = ent.file_name().to_string_lossy().to_string();
                    let full = ep.to_string_lossy().to_string();
                    found.push((m.len(), name, full));
                }
            }
        }
        found.sort_by(|a, b| b.0.cmp(&a.0));
        found.truncate(40);
        let files_json: Vec<Value> = found
            .into_iter()
            .map(|(sz, name, path)| {
                serde_json::json!({
                    "Name": name,
                    "Path": path,
                    "SizeBytes": sz,
                    "SizeMB": ((sz as f64 / (1024.0 * 1024.0)) * 10.0).round() / 10.0
                })
            })
            .collect();
        return Ok(serde_json::json!({
            "Ok": true,
            "Engine": "rust-native",
            "FilesScanned": scanned,
            "Truncated": scanned >= max_files,
            "Count": files_json.len(),
            "Files": files_json
        }));
    }

    // Native exact-size + 8KB prefix + streaming byte-for-byte duplicate finder (single stat per entry)
    let min_bytes: u64 = 64 * 1024;
    let mut by_size: std::collections::HashMap<u64, Vec<PathBuf>> = std::collections::HashMap::new();
    let mut skipped_errors: u64 = 0;
    while let Some(dir) = stack.pop() {
        if scanned >= max_files { break; }
        let Ok(entries) = std::fs::read_dir(&dir) else { skipped_errors += 1; continue };
        for ent in entries.flatten() {
            if scanned >= max_files { break; }
            let ep = ent.path();
            let Ok(m) = std::fs::symlink_metadata(&ep) else { skipped_errors += 1; continue };
            if is_meta_reparse(&m) { continue; }
            if m.is_dir() { stack.push(ep); continue; }
            if !m.is_file() || m.len() < min_bytes { continue; }
            scanned += 1;
            by_size.entry(m.len()).or_default().push(ep);
        }
    }

    let read_prefix = |p: &Path| -> Option<[u8; 4096]> {
        use std::io::Read;
        let mut f = std::fs::File::open(p).ok()?;
        let mut buf = [0u8; 4096];
        let n = f.read(&mut buf).ok()?;
        if n == 0 { return None; }
        Some(buf)
    };

    let mut groups: Vec<(u64, u64, Vec<String>)> = Vec::new();
    let mut total_reclaim: u64 = 0;
    for (sz, paths) in by_size {
        if paths.len() < 2 { continue; }
        let mut by_prefix: std::collections::HashMap<[u8; 4096], Vec<PathBuf>> = std::collections::HashMap::new();
        for p in paths {
            if let Some(pref) = read_prefix(&p) {
                by_prefix.entry(pref).or_default().push(p);
            } else {
                skipped_errors += 1;
            }
        }
        let mut buckets: Vec<Vec<PathBuf>> = Vec::new();
        for (_pref, sub) in by_prefix {
            if sub.len() < 2 { continue; }
            let mut sub_buckets: Vec<Vec<PathBuf>> = Vec::new();
            for p in sub {
                let mut matched = false;
                for b in &mut sub_buckets {
                    if files_equal_streaming(&b[0], &p) {
                        b.push(p.clone());
                        matched = true;
                        break;
                    }
                }
                if !matched {
                    sub_buckets.push(vec![p]);
                }
            }
            buckets.extend(sub_buckets);
        }
        for b in buckets {
            if b.len() >= 2 {
                let reclaim = sz.saturating_mul((b.len() - 1) as u64);
                total_reclaim = total_reclaim.saturating_add(reclaim);
                let str_paths = b.into_iter().map(|p| p.to_string_lossy().to_string()).collect();
                groups.push((reclaim, sz, str_paths));
            }
        }
    }
    groups.sort_by(|a, b| b.0.cmp(&a.0));
    groups.truncate(50);
    let groups_json: Vec<Value> = groups
        .into_iter()
        .map(|(reclaim, sz, paths)| {
            serde_json::json!({
                "Count": paths.len(),
                "SizeBytes": sz,
                "SizeKB": ((sz as f64 / 1024.0) * 10.0).round() / 10.0,
                "ReclaimableBytes": reclaim,
                "Paths": paths
            })
        })
        .collect();
    Ok(serde_json::json!({
        "Ok": true,
        "Engine": "rust-native",
        "SkippedErrors": skipped_errors,
        "FilesScanned": scanned,
        "Truncated": scanned >= max_files,
        "GroupCount": groups_json.len(),
        "ReclaimableBytes": total_reclaim,
        "Groups": groups_json
    }))
}

#[tauri::command]
async fn scan_disk_folder(path: String, mode: String) -> Result<Value, String> {
    let trimmed = path.trim().to_string();
    if trimmed.is_empty() || trimmed.contains('\0') || trimmed.len() > 500 {
        return Err("Ruta de carpeta invalida.".to_string());
    }
    if mode != "large" && mode != "duplicates" {
        return Err("Modo de escaneo invalido.".to_string());
    }
    tauri::async_runtime::spawn_blocking(move || fast_scan_folder_native(Path::new(&trimmed), &mode))
        .await
        .map_err(|e| e.to_string())?
}

fn fast_space_map_native(root_path: &Path, max_files: usize) -> Result<Value, String> {
    if !root_path.is_absolute() {
        return Err("La ruta debe ser absoluta.".to_string());
    }
    if has_reparse_ancestor(root_path) || is_reparse_point(root_path) {
        return Err("Ruta invalida o enlace simbolico/reparse bloqueado.".to_string());
    }
    let meta = std::fs::symlink_metadata(root_path)
        .map_err(|e| format!("Carpeta no accesible: {}", e))?;
    if !meta.is_dir() {
        return Err("La ruta especificada no es una carpeta valida.".to_string());
    }

    let entries_iter = std::fs::read_dir(root_path)
        .map_err(|e| format!("No se pudo leer la carpeta: {}", e))?;

    let mut scanned: usize = 0;
    let mut skipped_errors: u64 = 0;
    let mut truncated = false;
    let mut direct_bytes: u64 = 0;
    let mut direct_files: u64 = 0;
    let mut buckets: Vec<(u64, u64, String, String, bool)> = Vec::new();

    for top_res in entries_iter {
        if scanned >= max_files {
            truncated = true;
            break;
        }
        let Ok(top) = top_res else {
            skipped_errors = skipped_errors.saturating_add(1);
            continue;
        };
        let tp = top.path();
        if is_reparse_point(&tp) {
            continue;
        }
        let Ok(tm) = std::fs::symlink_metadata(&tp) else {
            skipped_errors = skipped_errors.saturating_add(1);
            continue;
        };
        if tm.is_file() {
            scanned += 1;
            direct_files += 1;
            direct_bytes = direct_bytes.saturating_add(tm.len());
            continue;
        }
        if !tm.is_dir() {
            continue;
        }

        let name = top.file_name().to_string_lossy().to_string();
        let full = tp.to_string_lossy().to_string();
        let mut dir_bytes: u64 = 0;
        let mut dir_files: u64 = 0;
        let mut stack = vec![tp];
        while let Some(d) = stack.pop() {
            if scanned >= max_files {
                truncated = true;
                break;
            }
            let Ok(sub_ents) = std::fs::read_dir(&d) else {
                skipped_errors = skipped_errors.saturating_add(1);
                continue;
            };
            for ent_res in sub_ents {
                if scanned >= max_files {
                    truncated = true;
                    break;
                }
                let Ok(ent) = ent_res else {
                    skipped_errors = skipped_errors.saturating_add(1);
                    continue;
                };
                let ep = ent.path();
                if is_reparse_point(&ep) {
                    continue;
                }
                let Ok(ft) = ent.file_type() else {
                    skipped_errors = skipped_errors.saturating_add(1);
                    continue;
                };
                if ft.is_symlink() {
                    continue;
                }
                if ft.is_dir() {
                    stack.push(ep);
                    continue;
                }
                if !ft.is_file() {
                    continue;
                }
                let Ok(em) = ent.metadata() else {
                    skipped_errors = skipped_errors.saturating_add(1);
                    continue;
                };
                scanned += 1;
                dir_files += 1;
                dir_bytes = dir_bytes.saturating_add(em.len());
            }
        }
        if dir_bytes > 0 || dir_files > 0 {
            buckets.push((dir_bytes, dir_files, name, full, true));
        }
    }

    if direct_bytes > 0 {
        buckets.push((
            direct_bytes,
            direct_files,
            "(Archivos directos)".to_string(),
            root_path.to_string_lossy().to_string(),
            false,
        ));
    }

    let total_bytes: u64 = buckets.iter().fold(0u64, |acc, b| acc.saturating_add(b.0));
    buckets.sort_by(|a, b| b.0.cmp(&a.0));
    buckets.truncate(12);

    let items_json: Vec<Value> = buckets
        .into_iter()
        .map(|(bytes, files, name, path, is_dir)| {
            let pct = if total_bytes > 0 {
                ((bytes as f64 / total_bytes as f64) * 1000.0).round() / 10.0
            } else {
                0.0
            };
            serde_json::json!({
                "Name": name,
                "Path": path,
                "Bytes": bytes,
                "FileCount": files,
                "IsDir": is_dir,
                "Percent": pct
            })
        })
        .collect();

    let parent_path = root_path
        .parent()
        .map(|p| p.to_string_lossy().to_string())
        .unwrap_or_default();

    Ok(serde_json::json!({
        "Ok": true,
        "Engine": "rust-native",
        "RootPath": root_path.to_string_lossy().to_string(),
        "ParentPath": parent_path,
        "TotalBytes": total_bytes,
        "FilesScanned": scanned,
        "SkippedErrors": skipped_errors,
        "Truncated": truncated,
        "Entries": items_json
    }))
}

#[tauri::command]
async fn scan_space_map(path: Option<String>) -> Result<Value, String> {
    let raw = path.unwrap_or_default().trim().to_string();
    let target = if raw.is_empty() {
        std::env::var("USERPROFILE").unwrap_or_else(|_| "C:\\Users".to_string())
    } else {
        raw
    };
    if target.is_empty() || target.contains('\0') || target.len() > 500 {
        return Err("Ruta de mapa de espacio invalida.".to_string());
    }
    tauri::async_runtime::spawn_blocking(move || fast_space_map_native(Path::new(&target), 120_000))
        .await
        .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn get_root_cause_diagnostics(days: Option<u32>) -> Result<Value, String> {
    let clamped = days.unwrap_or(30).clamp(1, 90);
    let root = find_project_root()?;
    let payload = serde_json::json!({ "days": clamped }).to_string();
    let script = r#"
. "$PWD\Engine\Diagnostics.ps1"
$raw = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($env:ISO_PAYLOAD_B64))
$req = $raw | ConvertFrom-Json
$res = Get-RootCauseDiagnostics -Days ([int]$req.days)
Write-Output ("__ISO_JSON__" + ($res | ConvertTo-Json -Depth 6 -Compress))
"#;
    tauri::async_runtime::spawn_blocking(move || {
        run_ps_json_with_payload(&root, script, Some(&payload))
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn get_software_health() -> Result<Value, String> {
    let root = find_project_root()?;
    let script = r#"
. "$PWD\Engine\SoftwareHealth.ps1"
$updates = Get-WingetOutdatedApps
$apps = Get-InstalledAppsHealth
$res = [pscustomobject]@{ Ok = $true; Updates = $updates; Installed = $apps }
Write-Output ("__ISO_JSON__" + ($res | ConvertTo-Json -Depth 6 -Compress))
"#;
    tauri::async_runtime::spawn_blocking(move || run_ps_json_with_payload(&root, script, None))
        .await
        .map_err(|e| e.to_string())?
}

fn is_valid_winget_package_id(id: &str) -> bool {
    id.len() >= 2
        && id.len() <= 120
        && id.chars().next().map(|c| c.is_ascii_alphanumeric()).unwrap_or(false)
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-' | '+'))
}

#[tauri::command]
async fn update_winget_app(id: String) -> Result<Value, String> {
    if !is_valid_winget_package_id(&id) {
        return Err("ID de paquete winget invalido.".to_string());
    }
    tauri::async_runtime::spawn_blocking(move || {
        let output = Command::new("winget.exe")
            .args([
                "upgrade",
                "--id",
                &id,
                "--exact",
                "--accept-source-agreements",
                "--accept-package-agreements",
                "--disable-interactivity",
            ])
            .creation_flags(CREATE_NO_WINDOW)
            .output()
            .map_err(|e| format!("No se pudo ejecutar winget.exe: {}", e))?;
        let stdout = String::from_utf8_lossy(&output.stdout).trim().to_string();
        let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();
        let text = if !stdout.is_empty() { stdout } else { stderr };
        Ok(serde_json::json!({
            "Ok": output.status.success(),
            "Engine": "rust-native",
            "Id": id,
            "ExitCode": output.status.code().unwrap_or(-1),
            "Output": text
        }))
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn repair_windows_update() -> Result<Value, String> {
    let root = find_project_root()?;
    let script = r#"
. "$PWD\Engine\SoftwareHealth.ps1"
$res = Repair-WindowsUpdate
Write-Output ("__ISO_JSON__" + ($res | ConvertTo-Json -Depth 4 -Compress))
"#;
    tauri::async_runtime::spawn_blocking(move || run_ps_json_with_payload(&root, script, None))
        .await
        .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn run_volume_trim(drive_letter: String) -> Result<Value, String> {
    let ch = drive_letter.trim().chars().next().unwrap_or('\0');
    if drive_letter.trim().len() != 1 || !ch.is_ascii_alphabetic() {
        return Err("Letra de unidad invalida.".to_string());
    }
    let root = find_project_root()?;
    let payload = serde_json::json!({ "driveLetter": ch.to_ascii_uppercase().to_string() }).to_string();
    let script = r#"
. "$PWD\Engine\DiskHealth.ps1"
$raw = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($env:ISO_PAYLOAD_B64))
$req = $raw | ConvertFrom-Json
$res = Invoke-VolumeTrim -DriveLetter ([string]$req.driveLetter)
Write-Output ("__ISO_JSON__" + ($res | ConvertTo-Json -Depth 4 -Compress))
"#;
    tauri::async_runtime::spawn_blocking(move || {
        run_ps_json_with_payload(&root, script, Some(&payload))
    })
    .await
    .map_err(|e| e.to_string())?
}

fn decode_win_console_bytes(bytes: &[u8]) -> String {
    if bytes.is_empty() {
        return String::new();
    }
    let has_utf16le_bom = bytes.len() >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE;
    let body = if has_utf16le_bom { &bytes[2..] } else { bytes };
    let looks_utf16le = if has_utf16le_bom {
        true
    } else if body.len() >= 4 && body.len() % 2 == 0 {
        let pairs = body.len() / 2;
        let sample = pairs.min(64);
        let null_hi = (0..sample).filter(|&i| body[i * 2 + 1] == 0).count();
        let non_null_lo = (0..sample).filter(|&i| body[i * 2] != 0).count();
        null_hi * 4 >= sample * 3 && non_null_lo * 4 >= sample * 3
    } else {
        false
    };
    if looks_utf16le {
        let units: Vec<u16> = body
            .chunks_exact(2)
            .map(|c| u16::from_le_bytes([c[0], c[1]]))
            .collect();
        return String::from_utf16_lossy(&units).replace('\0', "");
    }
    String::from_utf8_lossy(bytes).replace('\0', "")
}

#[tauri::command]
async fn run_integrity_check(mode: String) -> Result<Value, String> {
    let allowed = ["CheckHealth", "ScanHealth", "RestoreHealth", "SfcScan"];
    if !allowed.contains(&mode.as_str()) {
        return Err("Modo de integridad no permitido.".to_string());
    }
    tauri::async_runtime::spawn_blocking(move || {
        let (exe, args): (&str, Vec<&str>) = match mode.as_str() {
            "SfcScan" => ("sfc.exe", vec!["/scannow"]),
            "CheckHealth" => ("dism.exe", vec!["/Online", "/Cleanup-Image", "/CheckHealth"]),
            "ScanHealth" => ("dism.exe", vec!["/Online", "/Cleanup-Image", "/ScanHealth"]),
            "RestoreHealth" => ("dism.exe", vec!["/Online", "/Cleanup-Image", "/RestoreHealth"]),
            _ => return Err("Modo invalido".to_string()),
        };
        let output = Command::new(exe)
            .args(&args)
            .creation_flags(CREATE_NO_WINDOW)
            .output()
            .map_err(|e| format!("No se pudo ejecutar {}: {}", exe, e))?;
        let raw = decode_win_console_bytes(&output.stdout);
        let err = decode_win_console_bytes(&output.stderr);
        let out = if !raw.trim().is_empty() { raw.trim().to_string() } else { err.trim().to_string() };
        Ok(serde_json::json!({
            "Ok": output.status.success(),
            "Engine": "rust-native",
            "Mode": mode,
            "ExitCode": output.status.code().unwrap_or(-1),
            "Output": out
        }))
    })
    .await
    .map_err(|e| e.to_string())?
}

fn main() {
    tauri::Builder::default()
        .setup(|app| {
            if let Some(win) = app.get_webview_window("main") {
                let _ = window_vibrancy::apply_mica(&win, Some(true));
            }
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            load_initial_data,
            apply_tweaks,
            revert_tweaks,
            create_restore_point,
            import_nip,
            restore_nvidia_defaults,
            forge_and_import_nip,
            open_npi,
            apply_power_plan,
            forge_and_apply_power_plan,
            activate_installed_power_plan,
            delete_installed_power_plan,
            optimize_detected_game,
            open_win_setting,
            set_window_backdrop,
            run_health_scan,
            run_deep_clean_scan,
            run_deep_clean,
            get_startup_items,
            get_disk_health,
            get_privacy_scan,
            toggle_startup_item,
            run_privacy_clean,
            restore_privacy_backup,
            scan_disk_folder,
            scan_space_map,
            get_root_cause_diagnostics,
            get_software_health,
            update_winget_app,
            repair_windows_update,
            run_volume_trim,
            run_integrity_check
        ])
        .run(tauri::generate_context!())
        .expect("error while running ISOMETRY Protocol");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encode_ps_base64_matches_powershell_utf16le() {
        // "Write-Output 1" in UTF-16LE base64
        assert_eq!(encode_ps_utf16le_base64("hi"), "aABpAA==");
        assert_eq!(encode_ps_utf16le_base64(""), "");
    }

    #[test]
    fn extract_json_handles_noisy_stdout_and_marker() {
        let raw = "01:00:00 [INFO] noisy log\n__ISO_JSON__{\"ok\":true,\"count\":3}";
        let val = extract_json_from_stdout(raw).expect("valid marker json");
        assert_eq!(val["ok"], Value::Bool(true));
        assert_eq!(val["count"], Value::from(3));
    }

    #[test]
    fn extract_json_rejects_invalid_payload() {
        assert!(extract_json_from_stdout("__ISO_JSON__not-json").is_err());
    }

    #[test]
    fn build_power_plan_script_validates_allowlist() {
        let s = build_power_plan_script("iso-laptop-comp").expect("valid laptop plan");
        assert!(s.contains("ISOMETRY Laptop Competitivo"));
        assert!(build_power_plan_script("iso-ryzen-comp").is_ok());
        assert!(build_power_plan_script("iso-intel-ecores").is_ok());
        assert!(build_power_plan_script("win-balanced").is_ok());
        assert!(build_power_plan_script("win-ultimate").is_ok());
        assert!(build_power_plan_script("evil; calc.exe").is_err());
    }

    #[test]
    fn validate_nip_filename_blocks_traversal_and_bad_extensions() {
        assert_eq!(validate_nip_filename("Custom.nip").unwrap(), "Custom.nip");
        assert_eq!(
            validate_nip_filename("Sample-Profile.NIP").unwrap(),
            "Sample-Profile.NIP"
        );
        assert!(validate_nip_filename("").is_err());
        assert!(validate_nip_filename("..\\secret.nip").is_err());
        assert!(validate_nip_filename("../secret.nip").is_err());
        assert!(validate_nip_filename("sub/Custom.nip").is_err());
        assert!(validate_nip_filename("C:\\Custom.nip").is_err());
        assert!(validate_nip_filename("Custom.exe").is_err());
        assert!(validate_nip_filename(" Custom.nip ").is_err());
    }

    #[test]
    fn ps_bridge_load_initial_data_and_safe_guards_work_end_to_end() {
        let root = find_project_root().expect("project root with Engine/Core.ps1");

        // 1. Real read-only load_initial_data against Engine/
        let data = run_ps_json(&root, build_load_initial_data_script())
            .expect("load_initial_data must succeed");
        let tweaks = data["tweaks"].as_array().expect("tweaks array");
        assert!(
            tweaks.len() >= 75,
            "expected full catalog, got {}",
            tweaks.len()
        );
        assert!(data["hardware"]["cpu"].as_str().is_some());
        assert!(
            data["hardware"]["refreshHz"].as_u64().unwrap_or(0) >= 30,
            "expected valid refreshHz >= 30, got {:?}",
            data["hardware"]["refreshHz"]
        );
        let uso = data["presets"]["uso_general"]
            .as_array()
            .expect("uso_general preset array");
        assert!(
            uso.len() >= 10 && uso.iter().all(|v| v.is_string()),
            "presets must be flat string arrays, got {:?}",
            uso
        );
        let gaming = data["presets"]["gaming_competitivo"]
            .as_array()
            .expect("gaming_competitivo preset array");
        assert!(
            gaming.len() >= 20 && gaming.iter().all(|v| v.is_string()),
            "gaming_competitivo preset must be flat string array, got {:?}",
            gaming
        );
        assert!(data["nips"].as_array().is_some());
        let active_pwr_guid = data["activePowerPlan"]["guid"]
            .as_str()
            .expect("activePowerPlan.guid string");
        assert_eq!(
            active_pwr_guid.len(),
            36,
            "expected 36-char active power plan GUID, got {:?}",
            data["activePowerPlan"]
        );
        assert!(
            !data["activePowerPlan"]["name"]
                .as_str()
                .unwrap_or("")
                .is_empty(),
            "expected non-empty active power plan name"
        );

        // 2. Empty apply_tweaks rejected cleanly without mutating
        let empty_apply = run_ps_json_with_payload(
            &root,
            APPLY_TWEAKS_SCRIPT,
            Some(&build_tweak_ids_payload(&[]).unwrap()),
        )
        .expect("empty apply returns JSON");
        assert_eq!(empty_apply["ok"], Value::Bool(false));
        assert_eq!(empty_apply["applied"], Value::from(0));

        // 2b. Injection payloads in tweak IDs rejected in Rust BEFORE spawning PowerShell
        assert!(build_tweak_ids_payload(&["game-mode-on'; calc.exe".to_string()]).is_err());
        assert!(build_tweak_ids_payload(&["bad id with space".to_string()]).is_err());
        assert!(build_tweak_ids_payload(&["".to_string()]).is_err());

        // 3. Unknown tweak ID rejected cleanly before any mutation
        let bad_apply = run_ps_json_with_payload(
            &root,
            APPLY_TWEAKS_SCRIPT,
            Some(&build_tweak_ids_payload(&["nonexistent-tweak-id".to_string()]).unwrap()),
        )
        .expect("unknown apply returns JSON");
        assert_eq!(bad_apply["ok"], Value::Bool(false));
        assert_eq!(bad_apply["applied"], Value::from(0));
        assert!(bad_apply["failed"].as_u64().unwrap_or(0) >= 1);
        let bad_msgs = bad_apply["messages"].to_string();
        assert!(
            bad_msgs.contains("Ajuste no aplicable: nonexistent-tweak-id"),
            "unexpected message: {}",
            bad_msgs
        );

        // 4. Conflicting tweaks rejected by Planning.ps1 with POLICY_TCP_CONFLICT
        // (proves PS 5.1 ConvertFrom-Json parsed individual IDs via ISO_PAYLOAD_B64)
        let conflict_apply = run_ps_json_with_payload(
            &root,
            APPLY_TWEAKS_SCRIPT,
            Some(
                &build_tweak_ids_payload(&[
                    "net-autotuning-off".to_string(),
                    "net-autotuning-normal".to_string(),
                ])
                .unwrap(),
            ),
        )
        .expect("conflict apply returns JSON");
        assert_eq!(conflict_apply["ok"], Value::Bool(false));
        assert_eq!(conflict_apply["applied"], Value::from(0));
        let conflict_msgs = conflict_apply["messages"].to_string();
        assert!(
            conflict_msgs.contains("POLICY_TCP_CONFLICT"),
            "expected POLICY_TCP_CONFLICT from Planning.ps1, got: {}",
            conflict_msgs
        );

        // 5. Informational tweak rejected cleanly before any mutation
        let info_apply = run_ps_json_with_payload(
            &root,
            APPLY_TWEAKS_SCRIPT,
            Some(&build_tweak_ids_payload(&["nv-pstate-laptop-skip".to_string()]).unwrap()),
        )
        .expect("informational apply returns JSON");
        assert_eq!(info_apply["ok"], Value::Bool(false));
        assert!(
            info_apply["messages"]
                .to_string()
                .contains("Ajuste no aplicable: nv-pstate-laptop-skip"),
            "unexpected informational message: {:?}",
            info_apply["messages"]
        );

        // 6. Empty revert_tweaks rejected cleanly without mutating
        let empty_revert = run_ps_json_with_payload(
            &root,
            REVERT_TWEAKS_SCRIPT,
            Some(&build_tweak_ids_payload(&[]).unwrap()),
        )
        .expect("empty revert returns JSON");
        assert_eq!(empty_revert["ok"], Value::Bool(false));
        assert_eq!(empty_revert["reverted"], Value::from(0));

        // 7. Non-applied revert_tweaks parses individual IDs and rejects cleanly
        let not_applied_revert = run_ps_json_with_payload(
            &root,
            REVERT_TWEAKS_SCRIPT,
            Some(&build_tweak_ids_payload(&["nonexistent-revert-id".to_string()]).unwrap()),
        )
        .expect("non-applied revert returns JSON");
        assert_eq!(not_applied_revert["ok"], Value::Bool(false));
        assert!(
            not_applied_revert["messages"]
                .to_string()
                .contains("Ninguno de los ajustes seleccionados"),
            "unexpected revert message: {:?}",
            not_applied_revert["messages"]
        );
    }

    #[test]
    fn nip_forge_computes_accurate_fps_caps_and_boundaries() {
        // Competitive default is uncapped (0)
        assert_eq!(nip_forge::compute_fps_cap("competitive", 144, "auto", None), 0);
        // G-Sync Blur Busters formula: Hz - 3
        assert_eq!(nip_forge::compute_fps_cap("gsync_vrr", 144, "auto", None), 141);
        assert_eq!(nip_forge::compute_fps_cap("gsync_vrr", 165, "auto", None), 162);
        assert_eq!(nip_forge::compute_fps_cap("gsync_vrr", 240, "auto", None), 237);
        assert_eq!(nip_forge::compute_fps_cap("gsync_vrr", 60, "auto", None), 57);
        // Boundary: 0 Hz clamps to 30 -> 30 - 3 clamped to 30
        assert_eq!(nip_forge::compute_fps_cap("gsync_vrr", 0, "auto", None), 30);
        // Laptop thermal: Hz-3 when >= 120, else Hz
        assert_eq!(nip_forge::compute_fps_cap("laptop_thermal", 144, "auto", None), 141);
        assert_eq!(nip_forge::compute_fps_cap("laptop_thermal", 60, "auto", None), 60);
        // Streaming: exact 60fps cadence multiples
        assert_eq!(nip_forge::compute_fps_cap("streaming", 60, "auto", None), 60);
        assert_eq!(nip_forge::compute_fps_cap("streaming", 144, "auto", None), 120);
        assert_eq!(nip_forge::compute_fps_cap("streaming", 240, "auto", None), 180);
        // Explicit overrides
        assert_eq!(nip_forge::compute_fps_cap("gsync_vrr", 144, "off", None), 0);
        assert_eq!(nip_forge::compute_fps_cap("competitive", 144, "hz_minus_3", None), 141);
        assert_eq!(nip_forge::compute_fps_cap("competitive", 144, "custom", Some(120)), 120);
        assert_eq!(nip_forge::compute_fps_cap("competitive", 144, "custom", Some(5)), 20);
        assert_eq!(nip_forge::compute_fps_cap("competitive", 144, "custom", Some(5000)), 1000);
    }

    #[test]
    fn nip_forge_synthesizes_clean_room_profiles_and_valid_utf16le_xml() {
        // 1. G-Sync VRR profile
        let req = nip_forge::ForgeRequest {
            mode: "gsync_vrr".to_string(),
            refresh_hz: 165,
            fps_cap_mode: "auto".to_string(),
            custom_fps: None,
            low_latency: "on".to_string(),
            power_mode: "auto".to_string(),
            vsync_mode: "auto".to_string(),
            shader_cache: "unlimited".to_string(),
            texture_quality: "auto".to_string(),
            preferred_gpu: "auto".to_string(),
        };
        let prof = nip_forge::synthesize(&req).expect("gsync_vrr must succeed");
        assert_eq!(prof.filename, "ISOMETRY_FORGE_GSync_VRR.nip");
        assert_eq!(prof.applied_fps_cap, 162);
        assert!(prof.settings.iter().any(|s| s.id == nip_forge::ID_VSYNC_MODE && s.value == nip_forge::VSYNC_FORCE_ON));
        assert!(prof.settings.iter().any(|s| s.id == nip_forge::ID_FRL_V3 && s.value == 162));
        assert!(prof.settings.iter().any(|s| s.id == nip_forge::ID_GSYNC_GLOBAL_FEATURE && s.value == 1));
        assert_eq!(nip_forge::ID_CUDA_SYSMEM_FALLBACK, 0x10ECECC9);
        assert!(prof.settings.iter().any(|s| s.id == nip_forge::ID_CUDA_SYSMEM_FALLBACK && s.value == 0));
        assert!(prof.settings.iter().any(|s| s.id == nip_forge::ID_TEX_TRILINEAR_OPT && s.value == 0));
        assert!(prof.settings.iter().any(|s| s.id == nip_forge::ID_ANSEL_ENABLE && s.value == 0));
        // Optimus High-Performance NVIDIA processor forced on G-Sync VRR
        assert!(prof.settings.iter().any(|s| s.id == nip_forge::ID_SHIM_MCCOMPAT && s.value == 1));
        assert!(prof.settings.iter().any(|s| s.id == nip_forge::ID_SHIM_RENDERING_MODE && s.value == 1));

        // 2. Laptop thermal uses Optimal Power (5) + App Controlled VSync + 30 FPS bg cap + Auto-select GPU
        let laptop_req = nip_forge::ForgeRequest {
            mode: "laptop_thermal".to_string(),
            refresh_hz: 144,
            fps_cap_mode: "auto".to_string(),
            custom_fps: None,
            low_latency: "ultra".to_string(),
            power_mode: "auto".to_string(),
            vsync_mode: "auto".to_string(),
            shader_cache: "10gb".to_string(),
            texture_quality: "quality".to_string(),
            preferred_gpu: "auto".to_string(),
        };
        let laptop = nip_forge::synthesize(&laptop_req).expect("laptop_thermal must succeed");
        assert!(laptop.settings.iter().any(|s| s.id == nip_forge::ID_POWER_MANAGEMENT && s.value == 5));
        assert!(laptop.settings.iter().any(|s| s.id == nip_forge::ID_VSYNC_MODE && s.value == nip_forge::VSYNC_APP_CONTROLLED));
        assert!(laptop.settings.iter().any(|s| s.id == nip_forge::ID_ULL_CPL_STATE && s.value == 2));
        assert!(laptop.settings.iter().any(|s| s.id == nip_forge::ID_FRL_BACKGROUND && s.value == 30));
        assert!(laptop.settings.iter().any(|s| s.id == nip_forge::ID_SHADER_CACHE_SIZE && s.value == 10240));
        assert!(laptop.settings.iter().any(|s| s.id == nip_forge::ID_TEX_QUALITY && s.value == 0));
        assert!(laptop.settings.iter().any(|s| s.id == nip_forge::ID_SHIM_MCCOMPAT && s.value == 16));
        assert!(laptop.settings.iter().any(|s| s.id == nip_forge::ID_SHIM_RENDERING_MODE && s.value == 16));

        // 2b. Explicit interactive overrides (force HighPerf GPU even on laptop_thermal + adaptive power)
        let custom_req = nip_forge::ForgeRequest {
            mode: "laptop_thermal".to_string(),
            refresh_hz: 144,
            fps_cap_mode: "custom".to_string(),
            custom_fps: Some(140),
            low_latency: "on".to_string(),
            power_mode: "adaptive".to_string(),
            vsync_mode: "off".to_string(),
            shader_cache: "default".to_string(),
            texture_quality: "high_perf".to_string(),
            preferred_gpu: "high_perf".to_string(),
        };
        let custom = nip_forge::synthesize(&custom_req).expect("custom overrides must succeed");
        assert_eq!(custom.applied_fps_cap, 140);
        assert!(custom.settings.iter().any(|s| s.id == nip_forge::ID_POWER_MANAGEMENT && s.value == 0));
        assert!(custom.settings.iter().any(|s| s.id == nip_forge::ID_VSYNC_MODE && s.value == nip_forge::VSYNC_FORCE_OFF));
        assert!(custom.settings.iter().any(|s| s.id == nip_forge::ID_SHADER_CACHE_SIZE && s.value == 0));
        assert!(custom.settings.iter().any(|s| s.id == nip_forge::ID_SHIM_MCCOMPAT && s.value == 1));
        assert!(custom.settings.iter().any(|s| s.id == nip_forge::ID_SHIM_RENDERING_MODE && s.value == 1));

        // 3. XML + UTF-16LE BOM encoding check
        let xml = nip_forge::render_xml(&prof);
        assert!(xml.starts_with("<?xml version=\"1.0\" encoding=\"utf-16\"?>"));
        assert!(xml.contains("<ProfileName>Base Profile</ProfileName>"));
        assert!(xml.contains("<SettingID>277041154</SettingID>"));
        assert!(xml.contains("<SettingValue>162</SettingValue>"));
        let bytes = nip_forge::encode_utf16le_with_bom(&xml);
        assert_eq!(&bytes[0..2], &[0xFF, 0xFE]);
        assert_eq!(bytes.len() % 2, 0);

        // 4. Invalid mode rejected
        let bad = nip_forge::ForgeRequest {
            mode: "evil_mode".to_string(),
            refresh_hz: 144,
            fps_cap_mode: "auto".to_string(),
            custom_fps: None,
            low_latency: "on".to_string(),
            power_mode: "auto".to_string(),
            vsync_mode: "auto".to_string(),
            shader_cache: "unlimited".to_string(),
            texture_quality: "auto".to_string(),
            preferred_gpu: "auto".to_string(),
        };
        assert!(nip_forge::synthesize(&bad).is_err());
    }

    #[test]
    fn game_optimizer_validates_executables_and_builds_safe_scripts() {
        assert_eq!(sanitize_game_exe_name("VALORANT.exe").unwrap(), "VALORANT.exe");
        assert_eq!(
            sanitize_game_exe_name(r"C:\Riot Games\VALORANT\live\VALORANT.exe").unwrap(),
            "VALORANT.exe"
        );
        assert!(sanitize_game_exe_name("evil.bat").is_err());
        assert!(sanitize_game_exe_name("calc.exe; whoami").is_err());
        assert!(sanitize_game_exe_name("").is_err());

        let payload = GameOptimizePayload {
            name: "VALORANT".to_string(),
            executable: r"C:\Riot Games\VALORANT\live\VALORANT.exe".to_string(),
            install_dir: r"C:\Riot Games\VALORANT\live".to_string(),
            preset: "competitive".to_string(),
            revert: false,
        };
        let payload_json = build_game_optimize_payload(&payload).expect("valid game payload");
        assert!(payload_json.contains("VALORANT.exe"));
        assert!(GAME_OPTIMIZE_SCRIPT.contains("$env:ISO_PAYLOAD_B64"));
        assert!(GAME_OPTIMIZE_SCRIPT.contains("Profiles\\GameBackups"));
        assert!(GAME_OPTIMIZE_SCRIPT.contains("managedByIsometry"));
        assert!(GAME_OPTIMIZE_SCRIPT.contains("VALORANT-Win64-Shipping.exe"));
        assert!(GAME_OPTIMIZE_SCRIPT.contains("GpuPreference=2;"));
        assert!(GAME_OPTIMIZE_SCRIPT.contains("DISABLEDXMAXIMIZEDWINDOWEDMODE"));
        assert!(GAME_OPTIMIZE_SCRIPT.contains("-ErrorAction Stop"));
        assert!(GAME_OPTIMIZE_SCRIPT.contains("revertErrs"));
        assert!(GAME_OPTIMIZE_SCRIPT.contains("Reversion parcial"));
    }

    #[test]
    fn adaptive_mission_filter_passes_planning_policy_for_all_four_profiles() {
        let root = find_project_root().expect("project root with Engine/Core.ps1");
        let data = run_ps_json(&root, build_load_initial_data_script())
            .expect("load_initial_data must succeed");
        let hw = &data["hardware"];
        let has_nv = hw["hasNvidia"].as_bool().unwrap_or(false);
        let has_amd_gpu = hw["hasAmd"].as_bool().unwrap_or(false);
        let is_amd_cpu = hw["isAmdCpu"].as_bool().unwrap_or(false);
        let is_intel_cpu = hw["isIntelCpu"].as_bool().unwrap_or(false);
        let is_laptop = hw["isLaptop"].as_bool().unwrap_or(false);
        let ram_gb = hw["ramGb"].as_u64().unwrap_or(16);
        let build = hw["build"].as_str().and_then(|s| s.parse::<u32>().ok()).unwrap_or(0);
        let power_state = hw["powerState"].as_str().unwrap_or("Unknown");
        let tweaks = data["tweaks"].as_array().expect("tweaks");

        for preset_key in ["uso_general", "gaming_competitivo", "streaming", "avanzado"] {
            let preset_ids = data["presets"][preset_key]
                .as_array()
                .expect("preset array");
            let mut filtered: Vec<String> = Vec::new();
            for v in preset_ids {
                let id = v.as_str().unwrap();
                let Some(tw) = tweaks.iter().find(|t| t["id"].as_str() == Some(id)) else { continue };
                if tw["informational"].as_bool().unwrap_or(false) { continue; }
                let req_hw = tw["hardware"].as_str().unwrap_or("All").to_ascii_lowercase();
                if req_hw == "nvidia" && !has_nv { continue; }
                if req_hw == "amdgpu" && !has_amd_gpu { continue; }
                if req_hw == "amd" && !is_amd_cpu { continue; }
                if req_hw == "intel" && !is_intel_cpu { continue; }
                if req_hw == "laptop" && !is_laptop { continue; }
                if id == "sys-global-timer-res" && build > 0 && build < 22000 { continue; }
                if is_laptop
                    && power_state != "AC"
                    && matches!(id, "power-boost-aggressive" | "cpu-unpark")
                {
                    continue;
                }
                if ram_gb <= 8 && matches!(id, "cpu-svchost-split" | "sys-memcompression-off") {
                    continue;
                }
                filtered.push(id.to_string());
            }
            assert!(!filtered.is_empty(), "preset {} filtered to empty", preset_key);
            let ids_json = serde_json::to_string(&filtered).unwrap().replace('\'', "''");
            let check_script = format!(
                r#"
. .\Engine\Core.ps1
. .\Engine\Catalog.ps1
. .\Engine\Planning.ps1
$parsed = '{}' | ConvertFrom-Json
$ids = @($parsed | ForEach-Object {{ [string]$_ }})
$ctx = Get-CompatibilityContext
$plan = New-OptimizationPlan -Ids $ids -Context $ctx
$err = ''
try {{ Assert-OptimizationPlan $plan }} catch {{ $err = $_.Exception.Message }}
Write-Output ("__ISO_JSON__" + ([ordered]@{{ canApply = [bool]$plan.CanApply; blocked = [int]$plan.Blocked; err = $err }} | ConvertTo-Json -Compress))
"#,
                ids_json
            );
            let res = run_ps_json(&root, &check_script).expect("planning check json");
            assert_eq!(
                res["canApply"],
                Value::Bool(true),
                "preset {} failed Assert-OptimizationPlan: {:?}",
                preset_key,
                res
            );
        }
    }

    #[test]
    fn power_forge_synthesizes_clean_room_plans_with_safety_invariants() {
        // 1. Laptop Competitive separates AC vs DC and enforces 5% min CPU & idle enabled
        let req = power_forge::PowerForgeRequest {
            mode: "competitive".to_string(),
            boost_mode: "auto".to_string(),
            epp_profile: "auto".to_string(),
            core_parking: "auto".to_string(),
            cpu_vendor: "auto".to_string(),
            is_laptop: true,
            export_pow: false,
        };
        let plan = power_forge::synthesize(&req).expect("competitive must succeed");
        assert_eq!(plan.base_guid, power_forge::SCHEME_BALANCED);
        assert_eq!(plan.pow_filename, "ISOMETRY_FORGE_Competitive.pow");
        assert!(plan
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_CPMINCORES && s.ac_value == 100 && s.dc_value == 10));
        assert!(plan
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_PERFBOOSTMODE && s.ac_value == 2 && s.dc_value == 3));
        assert!(plan
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_PROCTHROTTLEMIN && s.ac_value == 5 && s.dc_value == 5));
        assert!(plan
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_IDLEDISABLE && s.ac_value == 0 && s.dc_value == 0));
        assert!(plan
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_PCI_ASPM && s.ac_value == 0 && s.dc_value == 2));
        assert!(plan
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_USB_SUSPEND && s.ac_value == 0 && s.dc_value == 1));

        // 2. Ryzen CPPC2 uses Efficient Aggressive (4) & EPP 15 by default, respects overrides
        let ryzen_req = power_forge::PowerForgeRequest {
            mode: "ryzen_cppc2".to_string(),
            boost_mode: "efficient_aggressive".to_string(),
            epp_profile: "max_perf".to_string(),
            core_parking: "balanced".to_string(),
            cpu_vendor: "amd".to_string(),
            is_laptop: false,
            export_pow: true,
        };
        let ryzen = power_forge::synthesize(&ryzen_req).expect("ryzen_cppc2 must succeed");
        assert!(ryzen
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_PERFBOOSTMODE && s.ac_value == 4));
        assert!(ryzen
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_PERFEPP && s.ac_value == 0));
        assert!(ryzen
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_CPMINCORES && s.ac_value == 50));

        // 3. Intel Hybrid includes P-Core / E-Core heterogeneous scheduling policies
        let intel_req = power_forge::PowerForgeRequest {
            mode: "intel_hybrid".to_string(),
            boost_mode: "auto".to_string(),
            epp_profile: "auto".to_string(),
            core_parking: "auto".to_string(),
            cpu_vendor: "intel".to_string(),
            is_laptop: true,
            export_pow: false,
        };
        let intel = power_forge::synthesize(&intel_req).expect("intel_hybrid must succeed");
        assert!(intel
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_SCHEDPOLICY && s.ac_value == 2 && s.dc_value == 5));
        assert!(intel
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_SHORTSCHEDPOLICY && s.ac_value == 2 && s.dc_value == 5));

        // 4. Thermal Silent lowers DC max CPU to 85% and disables DC boost on laptops
        let therm_req = power_forge::PowerForgeRequest {
            mode: "thermal_silent".to_string(),
            boost_mode: "disabled".to_string(),
            epp_profile: "eco".to_string(),
            core_parking: "windows_default".to_string(),
            cpu_vendor: "auto".to_string(),
            is_laptop: true,
            export_pow: false,
        };
        let therm = power_forge::synthesize(&therm_req).expect("thermal_silent must succeed");
        assert!(therm
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_PROCTHROTTLEMAX && s.ac_value == 100 && s.dc_value == 85));
        assert!(therm
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_PERFBOOSTMODE && s.ac_value == 0 && s.dc_value == 0));

        // 5. Script generation with .pow export contains expected powercfg commands,
        //    exact display-name regex, and PS 5.1 stderr resilience ($ErrorActionPreference='Continue')
        let export_p = Path::new(r"C:\Temp\ISOMETRY\Profiles\Power\ISOMETRY_FORGE_Ryzen_CPPC2.pow");
        let script = power_forge::build_script(&ryzen, Some(export_p));
        assert!(script.contains("$ErrorActionPreference = 'Continue'"));
        assert!(script.contains(r"$namePattern = '\(' + [regex]::Escape($name) + '\)'"));
        assert!(script.contains("powercfg /setacvalueindex $guid 54533251-82be-4824-96c1-47b60b740d00 893dee8e-2bef-41e0-89c6-b55d0929964c 5"));
        assert!(script.contains("powercfg /export $powPath $guid"));
        assert!(script.contains("ISOMETRY_FORGE_Ryzen_CPPC2.pow"));

        // 5b. Real PS 5.1 bridge test: run_ps_json prepends $ErrorActionPreference='Stop',
        //     so overriding to 'Continue' must allow surviving a powercfg stderr failure without aborting.
        let root = find_project_root().expect("project root");
        let stderr_resilience = run_ps_json(
            &root,
            r#"
$ErrorActionPreference = 'Continue'
$survived = $false
$exitCode = -1
try {
    powercfg /q 381b4222-f694-41f0-9685-ff5bb260df2e 54533251-82be-4824-96c1-47b60b740d00 00000000-0000-0000-0000-000000000000 2>$null | Out-Null
    $exitCode = $LASTEXITCODE
    $survived = $true
} catch {
    $survived = $false
}
Write-Output ("__ISO_JSON__" + ([ordered]@{ survived = $survived; exitCode = $exitCode } | ConvertTo-Json -Compress))
"#,
        )
        .expect("stderr resilience script must return JSON");
        assert_eq!(stderr_resilience["survived"], Value::Bool(true));
        assert_ne!(stderr_resilience["exitCode"].as_i64().unwrap_or(0), 0);

        // 4b. Competitive auto-adapts to Intel (P-Core hybrid scheduler) vs AMD (CPPC2 laptop boost)
        let comp_intel = power_forge::synthesize(&power_forge::PowerForgeRequest {
            mode: "competitive".to_string(),
            boost_mode: "auto".to_string(),
            epp_profile: "auto".to_string(),
            core_parking: "auto".to_string(),
            cpu_vendor: "intel".to_string(),
            is_laptop: true,
            export_pow: false,
        })
        .expect("competitive intel must succeed");
        assert_eq!(comp_intel.display_name, "ISOMETRY Forge Competitive (Intel)");
        assert!(comp_intel
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_SCHEDPOLICY && s.ac_value == 2 && s.dc_value == 5));
        assert!(comp_intel
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_SHORTSCHEDPOLICY && s.ac_value == 2 && s.dc_value == 5));

        let comp_amd_laptop = power_forge::synthesize(&power_forge::PowerForgeRequest {
            mode: "competitive".to_string(),
            boost_mode: "auto".to_string(),
            epp_profile: "auto".to_string(),
            core_parking: "auto".to_string(),
            cpu_vendor: "amd".to_string(),
            is_laptop: true,
            export_pow: false,
        })
        .expect("competitive amd laptop must succeed");
        assert_eq!(comp_amd_laptop.display_name, "ISOMETRY Forge Competitive (AMD)");
        assert!(comp_amd_laptop
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_PERFBOOSTMODE && s.ac_value == 4));
        assert!(comp_amd_laptop
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_PERFEPP && s.ac_value == 0));
        assert!(!comp_amd_laptop
            .settings
            .iter()
            .any(|s| s.setting == power_forge::GUID_SCHEDPOLICY));

        // 6. Invalid inputs rejected cleanly
        let bad_mode = power_forge::PowerForgeRequest {
            mode: "evil; calc.exe".to_string(),
            boost_mode: "auto".to_string(),
            epp_profile: "auto".to_string(),
            core_parking: "auto".to_string(),
            cpu_vendor: "auto".to_string(),
            is_laptop: false,
            export_pow: false,
        };
        assert!(power_forge::synthesize(&bad_mode).is_err());

        let bad_boost = power_forge::PowerForgeRequest {
            mode: "competitive".to_string(),
            boost_mode: "turbo_999".to_string(),
            epp_profile: "auto".to_string(),
            core_parking: "auto".to_string(),
            cpu_vendor: "auto".to_string(),
            is_laptop: false,
            export_pow: false,
        };
        assert!(power_forge::synthesize(&bad_boost).is_err());

        let bad_vendor = power_forge::PowerForgeRequest {
            mode: "competitive".to_string(),
            boost_mode: "auto".to_string(),
            epp_profile: "auto".to_string(),
            core_parking: "auto".to_string(),
            cpu_vendor: "arm64; calc.exe".to_string(),
            is_laptop: false,
            export_pow: false,
        };
        assert!(power_forge::synthesize(&bad_vendor).is_err());
    }

    #[test]
    fn nvapi_drs_readonly_session_probe_succeeds_when_driver_present() {
        let nvapi_dll = Path::new(r"C:\Windows\System32\nvapi64.dll");
        if nvapi_dll.exists() {
            let msg = nvapi_drs::probe_driver_session()
                .expect("read-only NVAPI DRS session probe must succeed on NVIDIA hosts");
            assert!(msg.contains("NVAPI DRS"));
        }
    }

    #[test]
    fn load_initial_data_script_does_not_shadow_core_journal_variable() {
        let script = build_load_initial_data_script();
        // PowerShell variables are case-insensitive: assigning $journal = ... in dot-sourced scope
        // overwrites Engine\Core.ps1's $script:Journal path variable and forces appliedCount to 0.
        assert!(
            !script.to_ascii_lowercase().contains("$journal ="),
            "build_load_initial_data_script must not assign $journal (shadows $script:Journal)"
        );
        let root = find_project_root().expect("project root");
        let data = run_ps_json(&root, script).expect("load_initial_data script must return JSON");
        let journal_path = root.join("Journal.json");
        if journal_path.exists()
            && std::fs::metadata(&journal_path)
                .map(|m| m.len() > 20)
                .unwrap_or(false)
        {
            let applied_count = data["appliedCount"].as_u64().unwrap_or(0);
            assert!(
                applied_count > 0,
                "Expected appliedCount > 0 when Journal.json has entries, got 0"
            );
        }
        let installed = data["installedPowerPlans"]
            .as_array()
            .expect("installedPowerPlans array");
        assert!(!installed.is_empty(), "installedPowerPlans must not be empty");
    }

    #[test]
    fn power_plan_hygiene_validates_guids_and_protects_balanced() {
        assert!(validate_power_guid("381b4222-f694-41f0-9685-ff5bb260df2e").is_ok());
        assert!(validate_power_guid("not-a-guid").is_err());
        assert!(validate_power_guid("381b4222-f694-41f0-9685-ff5bb260df2e; calc.exe").is_err());

        // Balanced plan is strictly protected from deletion
        assert!(build_delete_power_plan_script(power_forge::SCHEME_BALANCED).is_err());

        // Deleting a custom plan switches to Balanced first if active, then runs powercfg /delete
        let del = build_delete_power_plan_script("aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")
            .expect("valid custom guid");
        assert!(del.contains("powercfg /setactive $balanced"));
        assert!(del.contains("powercfg /delete $target"));
    }

    #[test]
    fn clean_ps_stderr_strips_clixml_and_extracts_error_text() {
        let raw = "#< CLIXML\n<Objs Version=\"1.1.0.1\"><Obj S=\"progress\"></Obj><S S=\"Error\">Join-Path : Drive not found._x000D__x000A_</S><S S=\"Error\">+ line 48_x000D__x000A_</S><S S=\"Error\">En C:\\test.ps1:48_x000D__x000A_</S><S S=\"Error\">At C:\\test.ps1:48 char:5_x000D__x000A_</S></Objs>";
        let cleaned = clean_ps_stderr(raw);
        assert!(cleaned.contains("Drive not found."));
        assert!(!cleaned.contains("CLIXML"));
        assert!(!cleaned.contains("+ line 48"));
        assert!(!cleaned.contains("En C:\\test.ps1"));
        assert!(!cleaned.contains("At C:\\test.ps1"));
    }

    #[test]
    fn path_containment_is_component_aware_and_blocks_drive_roots() {
        assert!(is_within_dir(Path::new(r"C:\App\Engine\Core.ps1"), Path::new(r"C:\App")));
        assert!(!is_within_dir(Path::new(r"C:\App2\file.tmp"), Path::new(r"C:\App")));
        assert!(is_drive_root(Path::new(r"C:\")));
        assert!(is_drive_root(Path::new(r"C:")));
        assert!(!is_drive_root(Path::new(r"C:\Windows\Temp")));
    }

    #[test]
    fn fast_scan_folder_native_finds_large_and_exact_duplicates() {
        let dir = std::env::temp_dir().join("isometry_rust_scan_test");
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("create test dir");
        let dup_data = vec![42u8; 70_000];
        let uniq_data = vec![99u8; 70_000];
        std::fs::write(dir.join("a.bin"), &dup_data).expect("write a");
        std::fs::write(dir.join("b.bin"), &dup_data).expect("write b");
        std::fs::write(dir.join("c.bin"), &uniq_data).expect("write c");

        let res = fast_scan_folder_native(&dir, "duplicates").expect("duplicate scan");
        assert_eq!(res["Ok"].as_bool(), Some(true));
        assert_eq!(res["GroupCount"].as_u64(), Some(1));
        assert_eq!(res["ReclaimableBytes"].as_u64(), Some(70_000));

        let large_res = fast_scan_folder_native(&dir, "large").expect("large scan");
        assert_eq!(large_res["Ok"].as_bool(), Some(true));
        assert_eq!(large_res["Count"].as_u64(), Some(0));

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn decode_win_console_bytes_preserves_utf16le_accents_and_utf8() {
        let sample = "Protección de recursos de Windows: sesión válida.";
        let mut utf16_bytes = Vec::new();
        for u in sample.encode_utf16() {
            utf16_bytes.extend_from_slice(&u.to_le_bytes());
        }
        assert_eq!(decode_win_console_bytes(&utf16_bytes), sample);

        let utf8_sample = "Operación completada correctamente.";
        assert_eq!(decode_win_console_bytes(utf8_sample.as_bytes()), utf8_sample);
    }

    #[test]
    fn winget_package_id_allows_plus_and_rejects_injection() {
        assert!(is_valid_winget_package_id("Microsoft.VCRedist.2015+.x86"));
        assert!(is_valid_winget_package_id("Notepad++.Notepad++"));
        assert!(is_valid_winget_package_id("XP8K4RGX25G3GM"));
        assert!(!is_valid_winget_package_id("bad id; calc"));
        assert!(!is_valid_winget_package_id("-leading-dash"));
        assert!(!is_valid_winget_package_id("a"));
    }

    #[test]
    fn fast_space_map_native_aggregates_folders_and_computes_shares() {
        let dir = std::env::temp_dir().join("isometry_space_map_test");
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(dir.join("Heavy\\Nested")).expect("create heavy");
        std::fs::create_dir_all(dir.join("Light")).expect("create light");
        std::fs::write(dir.join("Heavy\\Nested\\big.bin"), vec![1u8; 80_000]).expect("write big");
        std::fs::write(dir.join("Light\\small.bin"), vec![2u8; 20_000]).expect("write small");

        let res = fast_space_map_native(&dir, 1000).expect("space map");
        assert_eq!(res["Ok"].as_bool(), Some(true));
        assert_eq!(res["TotalBytes"].as_u64(), Some(100_000));
        assert_eq!(res["SkippedErrors"].as_u64(), Some(0));
        let entries = res["Entries"].as_array().expect("entries array");
        assert_eq!(entries.len(), 2);
        assert_eq!(entries[0]["Name"].as_str(), Some("Heavy"));
        assert_eq!(entries[0]["Bytes"].as_u64(), Some(80_000));
        assert_eq!(entries[0]["Percent"].as_f64(), Some(80.0));
        assert_eq!(entries[0]["IsDir"].as_bool(), Some(true));

        assert!(fast_space_map_native(Path::new("relative\\path"), 100).is_err());

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn cleaner_filter_and_fail_closed_reparse_behave_correctly() {
        let pats = vec!["thumbcache_*".to_string(), "*.tmp".to_string()];
        let exts = vec![".log".to_string()];
        assert!(matches_cleaner_filter("ThumbCache_96.LOG", &pats, &exts));
        assert!(!matches_cleaner_filter("ThumbCache_96.DB", &pats, &exts));
        assert!(matches_cleaner_filter("anything.TMP", &["*.tmp".to_string()], &[]));
        assert!(matches_cleaner_filter("anything.bin", &[], &[]));
        // Fail-closed: nonexistent path must be treated as blocked/reparse
        assert!(is_reparse_or_err(Path::new(r"Z:\__nonexistent_isometry_reparse_test__")));
    }
}
