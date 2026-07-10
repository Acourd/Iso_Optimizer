<#
  validate.ps1 — Red de seguridad del proyecto.
  Ejecutar DESPUES de que cualquier herramienta (Claude / Gemini / Antigravity) edite el codigo.
  Comprueba 5 cosas y arregla el problema mas comun (BOM) automaticamente:
    1. Encoding UTF-8 con BOM en los .ps1   (auto-fix)
    2. Parseo sin errores de sintaxis
    3. La GUI se construye sin excepciones   (selftest headless)
    4. El motor de reversion (journal) funciona  (test aislado en HKCU)
    5. Perfiles: existen, apuntan a tweaks reales y respetan riesgo esperado
  No requiere admin. Salida clara PASS / FAIL.
#>
$root = $PSScriptRoot
# Archivos a validar
$files = @(
    "$root\Engine\Core.ps1",
    "$root\Engine\Catalog.ps1",
    "$root\IsometryProtocol.ps1"
)
$fail = 0
function Ok ($m){ Write-Host "  [OK ] $m" -ForegroundColor Green }
function Bad($m){ Write-Host "  [FAIL] $m" -ForegroundColor Red; $script:fail++ }
function Fix($m){ Write-Host "  [FIX] $m" -ForegroundColor Yellow }
function Read-ProfileIds($Path) {
    $data = Get-Content $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    $ids = New-Object System.Collections.ArrayList
    foreach ($item in $data) {
        if ($item -is [System.Array]) {
            foreach ($inner in $item) { if ($inner) { [void]$ids.Add([string]$inner) } }
        } elseif ($item) {
            [void]$ids.Add([string]$item)
        }
    }
    return @($ids)
}

Write-Host "`n=== ISOMETRIA Tuner :: validate ===`n" -ForegroundColor Cyan

# 1) BOM (auto-fix) ----------------------------------------------------------
Write-Host "[1/5] Encoding UTF-8 BOM"
$bom = New-Object System.Text.UTF8Encoding($true)
foreach ($f in $files) {
    if (-not (Test-Path $f)) { Bad "no existe: $(Split-Path $f -Leaf)"; continue }
    $b = [System.IO.File]::ReadAllBytes($f)
    $hasBom = $b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF
    if ($hasBom) { Ok (Split-Path $f -Leaf) }
    else {
        $txt = [System.IO.File]::ReadAllText($f, [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::WriteAllText($f, $txt, $bom)
        Fix "BOM re-aplicado a $(Split-Path $f -Leaf)"
    }
}

# 2) Parseo ------------------------------------------------------------------
Write-Host "`n[2/5] Parseo de sintaxis"
foreach ($f in $files) {
    if (-not (Test-Path $f)) { continue }
    $errs = $null
    [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$errs) | Out-Null
    if ($errs) { Bad "$(Split-Path $f -Leaf):"; $errs | ForEach-Object { Write-Host "         L$($_.Extent.StartLineNumber): $($_.Message)" -ForegroundColor Red } }
    else { Ok (Split-Path $f -Leaf) }
}

# 3) Selftest de la GUI (headless) ------------------------------------------
Write-Host "`n[3/5] Construccion de la GUI (selftest)"
$env:ISOMETRIA_NOSHOW = '1'
$out = & powershell -NoProfile -ExecutionPolicy Bypass -File "$root\IsometryProtocol.ps1" 2>&1
$env:ISOMETRIA_NOSHOW = $null
$line = ($out | Where-Object { $_ -match 'SELFTEST' } | Select-Object -First 1)
if ($line) { Ok ($line -replace '.*SELFTEST:\s*','') }
else { Bad "la GUI no se construyo"; $out | Select-Object -Last 6 | ForEach-Object { Write-Host "         $_" -ForegroundColor Red } }

# 4) Motor de reversion (journal) en sandbox HKCU ---------------------------
Write-Host "`n[4/5] Motor de reversion (journal)"
try {
    . "$root\Engine\Core.ps1"
    $script:Journal = Join-Path $env:TEMP 'iso_validate.jsonl'      # journal aislado, NO el real
    if (Test-Path $script:Journal) { [System.IO.File]::Delete($script:Journal) }
    $tp = 'HKCU:\Software\IsometriaTunerValidate'
    Set-RegValue -TweakId 'V_NEW' -Path $tp -Name 'N' -Value 7 -Type DWord | Out-Null
    New-ItemProperty -Path $tp -Name 'E' -Value 99 -PropertyType DWord -Force | Out-Null
    Set-RegValue -TweakId 'V_EXIST' -Path $tp -Name 'E' -Value 1 -Type DWord | Out-Null
    Restore-Tweak -TweakId 'V_NEW' | Out-Null
    Restore-Tweak -TweakId 'V_EXIST' | Out-Null
    $n = Get-RegValue $tp 'N'; $e = Get-RegValue $tp 'E'; $j = @(Get-Journal).Count
    if (($null -eq $n) -and ($e -eq 99) -and ($j -eq 0)) { Ok "reversion correcta (nuevo->borrado, previo->restaurado, journal limpio)" }
    else { Bad "reversion incorrecta: N=$n (esp <null>)  E=$e (esp 99)  journal=$j (esp 0)" }
    reg delete 'HKCU\Software\IsometriaTunerValidate' /f *> $null
    if (Test-Path $script:Journal) { [System.IO.File]::Delete($script:Journal) }
} catch { Bad "excepcion en el motor: $($_.Exception.Message)" }

# 5) Perfiles ---------------------------------------------------------------
Write-Host "`n[5/5] Perfiles"
try {
    . "$root\Engine\Catalog.ps1"
    $profileDir = Join-Path $root 'Profiles'
    $requiredProfiles = @(
        'uso_general.json',
        'gaming_competitivo.json',
        'streaming.json',
        'avanzado.json'
    )
    $riskMap = @{}
    foreach ($t in $script:Catalog) { $riskMap[$t.Id] = $t.Risk }

    foreach ($profile in $requiredProfiles) {
        $path = Join-Path $profileDir $profile
        if (-not (Test-Path $path)) { Bad "perfil faltante: $profile"; continue }
        try { $ids = @(Read-ProfileIds $path) }
        catch { Bad "perfil invalido: $profile ($($_.Exception.Message))"; continue }
        foreach ($id in $ids) {
            if (-not $riskMap.ContainsKey($id)) { Bad "tweak desconocido en ${profile}: $id" }
        }
    }

    $safeIds = @(Read-ProfileIds (Join-Path $profileDir 'uso_general.json'))
    foreach ($id in $safeIds) {
        if ($riskMap.ContainsKey($id) -and $riskMap[$id] -ne 'Safe') {
            Bad "SEGURO contiene tweak no Safe: $id ($($riskMap[$id]))"
        }
    }

    $advIds = @(Read-ProfileIds (Join-Path $profileDir 'avanzado.json'))
    foreach ($id in $advIds) {
        if ($riskMap.ContainsKey($id) -and $riskMap[$id] -in @('High','Danger')) {
            Bad "AVANZADO contiene tweak High/Danger: $id ($($riskMap[$id]))"
        }
    }

    if ($script:fail -eq 0) { Ok "perfiles validos (ids y riesgos)" }
} catch { Bad "excepcion validando perfiles: $($_.Exception.Message)" }

# Resultado ------------------------------------------------------------------
Write-Host ""
if ($fail -eq 0) { Write-Host "==> PASS  [OK]  El proyecto esta integro." -ForegroundColor Green }
else { Write-Host "==> FAIL  [X]  $fail problema(s). Revisa arriba (o llevalo a Claude)." -ForegroundColor Red; exit 1 }
