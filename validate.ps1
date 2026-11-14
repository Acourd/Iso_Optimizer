<#
  validate.ps1 — Red de seguridad del proyecto.
  Ejecutar DESPUES de que cualquier herramienta (Claude / Gemini / Antigravity) edite el codigo.
  Comprueba 9 cosas y arregla el problema mas comun (BOM) automaticamente:
    1. Encoding UTF-8 con BOM en los .ps1   (auto-fix)
    2. Parseo sin errores de sintaxis
    3. La GUI se construye sin excepciones   (selftest headless)
    4. El motor de reversion (journal) funciona  (test aislado en HKCU)
    5. Seguridad del journal: ningun contenido importado puede ejecutar comandos
    6. Paridad fuentes <-> ISO_Optimizer.exe
    7. Perfiles: existen, apuntan a tweaks reales y respetan riesgo esperado
    8. Contratos del journal: Engine\Contracts.json coincide con Catalog.ps1
    9. Firma Authenticode del EXE (-RequireSignature la exige; sin el flag informa)
  No requiere admin. Salida clara PASS / FAIL.
#>
param(
    [switch]$RequireSignature
)
$root = $PSScriptRoot
. "$root\tests\Test-Environment.ps1"
Initialize-TestEnvironment
try {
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
Write-Host "[1/9] Encoding UTF-8 BOM"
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
Write-Host "`n[2/9] Parseo de sintaxis"
foreach ($f in @(Get-ChildItem -Path $root -Filter '*.ps1' -Recurse -File | Where-Object { $_.FullName -notmatch '\\(Backups|Logs)\\' } | ForEach-Object FullName)) {
    if (-not (Test-Path $f)) { continue }
    $errs = $null
    [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$errs) | Out-Null
    if ($errs) { Bad "$(Split-Path $f -Leaf):"; $errs | ForEach-Object { Write-Host "         L$($_.Extent.StartLineNumber): $($_.Message)" -ForegroundColor Red } }
    else { Ok (Split-Path $f -Leaf) }
}

# 3) Selftest de la GUI (headless) ------------------------------------------
Write-Host "`n[3/9] Construccion de la GUI (selftest)"
$env:ISOMETRIA_NOSHOW = '1'
$out = & powershell -NoProfile -ExecutionPolicy Bypass -File "$root\IsometryProtocol.ps1" 2>&1
$env:ISOMETRIA_NOSHOW = $null
$line = ($out | Where-Object { $_ -match 'SELFTEST' } | Select-Object -First 1)
if ($LASTEXITCODE -eq 0 -and $line) {
    $script:SourceSelftest = ($line -replace '.*SELFTEST:\s*','').Trim()
    Ok $script:SourceSelftest
} else { Bad "la GUI no se construyo"; $out | Select-Object -Last 6 | ForEach-Object { Write-Host "         $_" -ForegroundColor Red } }

# 4) Motor de reversion (journal) en sandbox HKCU ---------------------------
Write-Host "`n[4/9] Motor de reversion (journal)"
try {
    . "$root\Engine\Core.ps1"
    . "$root\Engine\Catalog.ps1"
    $script:Journal = Join-Path $script:TestSandbox 'iso_validate.jsonl'      # journal aislado, NO el real
    $script:JournalValidationWarned = $true
    foreach ($jf in @($script:Journal, "$($script:Journal).bak", "$($script:Journal).old", "$($script:Journal).head", "$($script:Journal).head.bak", "$($script:Journal).tmp", "$($script:Journal).lock")) {
        Remove-Item $jf -Force -ErrorAction SilentlyContinue
    }
    $script:ConsumedIds = $null; $script:ConsumedIdsStamp = $null; $script:JournalIntegrityFailed = $false
    # Contrato sintetico solo para este test (sumado a los reales del catalogo).
    $script:ExtraTweakIds += 'V_TEST'
    $script:TestContracts = @{
        'V_TEST' = [pscustomobject]@{
            Reg     = @(
                [pscustomobject]@{ Path = 'HKCU:\Control Panel\IsometriaTunerValidate'; Name = 'N'; Type = 'DWord' },
                [pscustomobject]@{ Path = 'HKCU:\Control Panel\IsometriaTunerValidate'; Name = 'E'; Type = 'DWord' }
            )
            Service = @(); Action = @()
        }
    }
    $tp = 'HKCU:\Control Panel\IsometriaTunerValidate'
    reg delete 'HKCU\Control Panel\IsometriaTunerValidate' /f *> $null
    Set-RegValue -TweakId 'V_TEST' -Path $tp -Name 'N' -Value 7 -Type DWord | Out-Null
    New-ItemProperty -Path $tp -Name 'E' -Value 99 -PropertyType DWord -Force | Out-Null
    Set-RegValue -TweakId 'V_TEST' -Path $tp -Name 'E' -Value 1 -Type DWord | Out-Null
    Restore-Tweak -TweakId 'V_TEST' | Out-Null
    $n = Get-RegValue $tp 'N'; $e = Get-RegValue $tp 'E'; $j = @(Get-Journal).Count
    if (($null -eq $n) -and ($e -eq 99) -and ($j -eq 0)) { Ok "reversion correcta (nuevo->borrado, previo->restaurado, journal limpio)" }
    else { Bad "reversion incorrecta: N=$n (esp <null>)  E=$e (esp 99)  journal=$j (esp 0)" }
    if (Test-Path $tp) { Ok "clave conservada porque contenia un valor preexistente (E)" }
    else { Bad "la clave fue eliminada aunque contenia el valor preexistente E" }

    # Clave creada por el tweak y vacia tras revertir: debe eliminarse.
    reg delete 'HKCU\Control Panel\IsometriaTunerValidate' /f *> $null
    Set-RegValue -TweakId 'V_TEST' -Path $tp -Name 'N' -Value 5 -Type DWord | Out-Null
    Restore-Tweak -TweakId 'V_TEST' | Out-Null
    if (-not (Test-Path $tp)) { Ok "clave de registro creada por el tweak eliminada al revertir" }
    else { Bad "la clave $tp sigue existiendo tras revertir" }

    # Una reversion que falla debe conservar la entrada (no perder recuperacion)
    foreach ($jf in @($script:Journal, "$($script:Journal).bak", "$($script:Journal).old", "$($script:Journal).head", "$($script:Journal).head.bak", "$($script:Journal).tmp", "$($script:Journal).lock")) {
        Remove-Item $jf -Force -ErrorAction SilentlyContinue
    }
    $script:ConsumedIds = $null; $script:ConsumedIdsStamp = $null; $script:JournalIntegrityFailed = $false
    Add-JournalEntry @{
        TweakId = 'net-mtu-1420'; Kind = 'cmd'; Action = 'net.mtu'; Reversible = $true
        Params = @{ Map = @{ 'AdaptadorInexistenteXYZ' = 1500 } }
    } | Out-Null
    $rr = Restore-Tweak -TweakId 'net-mtu-1420'
    if ($rr.Failed -eq 1 -and @(Get-Journal).Count -eq 1) { Ok "reversion fallida conserva la entrada (reintentable)" }
    else { Bad "reversion fallida perdio la entrada: failed=$($rr.Failed) journal=$(@(Get-Journal).Count)" }

    reg delete 'HKCU\Control Panel\IsometriaTunerValidate' /f *> $null
    foreach ($jf in @($script:Journal, "$($script:Journal).bak", "$($script:Journal).old", "$($script:Journal).head", "$($script:Journal).head.bak", "$($script:Journal).tmp", "$($script:Journal).lock")) {
        Remove-Item $jf -Force -ErrorAction SilentlyContinue
    }
    $script:ConsumedIds = $null; $script:ConsumedIdsStamp = $null; $script:JournalIntegrityFailed = $false
} catch { Bad "excepcion en el motor: $($_.Exception.Message)" }

# 5) Seguridad y transacciones del journal -----------------------------------
Write-Host "`n[5/9] Seguridad y transacciones del journal"
& powershell -NoProfile -ExecutionPolicy Bypass -File "$root\tests\Test-JournalSecurity.ps1"
if ($LASTEXITCODE -eq 0) { Ok "journal blindado (contratos exactos + proveniencia + esquema)" }
else { Bad "fallaron las pruebas de seguridad del journal" }
& powershell -NoProfile -ExecutionPolicy Bypass -File "$root\tests\Test-TransactionRollback.ps1"
if ($LASTEXITCODE -eq 0) { Ok "mutaciones transaccionales (assert de contrato + rollback compensado)" }
else { Bad "fallaron las pruebas de transacciones/rollback" }

& powershell -NoProfile -ExecutionPolicy Bypass -File "$root\tests\Test-Hardening.ps1"
if ($LASTEXITCODE -eq 0) { Ok 'regresiones de endurecimiento' } else { Bad 'fallaron regresiones de endurecimiento' }
& powershell -NoProfile -ExecutionPolicy Bypass -File "$root\tests\Test-Catalog.ps1"
if ($LASTEXITCODE -eq 0) { Ok 'catalogo completo simulado (sin optimizaciones reales)' } else { Bad 'fallo la simulacion del catalogo' }

& powershell -NoProfile -ExecutionPolicy Bypass -File "$root\tests\Test-Operations.ps1"
if ($LASTEXITCODE -eq 0) { Ok 'operaciones en segundo plano y cancelacion' } else { Bad 'fallaron pruebas de operaciones' }
& powershell -NoProfile -ExecutionPolicy Bypass -File "$root\tests\Test-Verification.ps1"
if ($LASTEXITCODE -eq 0) { Ok 'verificacion de estado posterior a comandos' } else { Bad 'fallaron pruebas de verificacion' }

& powershell -NoProfile -ExecutionPolicy Bypass -File "$root\tests\Test-Lab.ps1"
if ($LASTEXITCODE -eq 0) { Ok 'laboratorio: guardas y ciclo de pruebas simulados; VM real no ejecutada' } else { Bad 'fallaron pruebas del laboratorio' }

& powershell -NoProfile -ExecutionPolicy Bypass -File "$root\tests\Test-Presentation.ps1"
if ($LASTEXITCODE -eq 0) { Ok 'presentacion: caches, filtros y consultas de estado' } else { Bad 'fallaron pruebas de presentacion' }

& powershell -NoProfile -ExecutionPolicy Bypass -File "$root\tests\Test-Workflow.ps1"
if ($LASTEXITCODE -eq 0) { Ok 'compatibilidad, planes, perfiles y mediciones' } else { Bad 'fallaron pruebas de workflow' }

& powershell -NoProfile -ExecutionPolicy Bypass -File "$root\tests\Test-Gaming.ps1"
if ($LASTEXITCODE -eq 0) { Ok 'biblioteca, sesiones, graficos y captura con fixtures aislados' } else { Bad 'fallaron pruebas del producto gaming' }

& powershell -NoProfile -ExecutionPolicy Bypass -File "$root\tests\Test-Network.ps1"
if ($LASTEXITCODE -eq 0) { Ok 'red: TCP, rutas, muestras y DNS con fixtures locales' } else { Bad 'fallaron pruebas de red' }

# 6) Paridad fuentes <-> EXE -------------------------------------------------
Write-Host "`n[6/9] Paridad fuentes <-> ISO_Optimizer.exe"
try {
    $exe = Join-Path $root 'ISO_Optimizer.exe'
    if (-not (Test-Path $exe)) { Bad "no existe ISO_Optimizer.exe (ejecuta build.ps1)" }
    else {
        $bytes = [System.IO.File]::ReadAllBytes($exe)
        $asm = [System.Reflection.Assembly]::Load($bytes)
        $stream = $asm.GetManifestResourceStream('script.ps1')
        if (-not $stream) { Bad "el EXE no contiene el recurso script.ps1" }
        else {
            $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)
            $embedded = $reader.ReadToEnd(); $reader.Close()
            function ConvertTo-Normalized([string]$t) { return ($t -replace "`r`n", "`n") }
            . "$root\tools\Build-Consolidated.ps1"
            $expected = ConvertTo-Normalized (New-ConsolidatedSource -Root $root)
            $emb = ConvertTo-Normalized $embedded
            if ($emb -eq $expected) { Ok "el EXE embebe el consolidado actual byte a byte (wrapper, recursos y fuentes)" }
            elseif ($emb.Length -ne $expected.Length) { Bad "EXE desactualizado: consolidado embebido $($emb.Length) chars vs $($expected.Length) esperados (rebuild con build.ps1)" }
            else {
                $diffAt = 0
                $max = [Math]::Min($emb.Length, $expected.Length)
                while ($diffAt -lt $max -and $emb[$diffAt] -eq $expected[$diffAt]) { $diffAt++ }
                Bad "EXE desactualizado: primera diferencia en el caracter $diffAt (rebuild con build.ps1)"
            }

            # Exercise embedded resources without external Profiles/Engine files.
            # The explicit runtime folder prevents the script host's base directory from being used.
            $bundleRuntime=Join-Path $script:TestSandbox 'bundle-runtime'
            New-Item -ItemType Directory -Path $bundleRuntime -Force | Out-Null
            $bundleScript=Join-Path $script:TestSandbox 'bundle-selftest.ps1'
            $prefix='$script:RuntimeRoot = '''+$bundleRuntime.Replace("'","''")+''';'+[Environment]::NewLine
            [IO.File]::WriteAllText($bundleScript,($prefix+$embedded),(New-Object Text.UTF8Encoding($true)))
            $env:ISOMETRIA_NOSHOW='1'
            try{$bundleOutput=& powershell -NoProfile -ExecutionPolicy Bypass -File $bundleScript 2>&1;$bundleExit=$LASTEXITCODE}
            finally{$env:ISOMETRIA_NOSHOW=$null}
            $bundleLine=($bundleOutput | Where-Object {$_ -match 'SELFTEST:'} | Select-Object -First 1) -replace '.*SELFTEST:\s*',''
            if($bundleExit -eq 0 -and $bundleLine.Trim() -eq $script:SourceSelftest){Ok 'consolidado sin archivos externos: perfiles, locales y GUI verificados'}
            else{Bad 'fallo el autoensayo aislado del consolidado';$bundleOutput | Select-Object -Last 8 | ForEach-Object {Write-Host "         $_" -ForegroundColor Red}}

            # Comportamiento real del EXE: se ejecuta headless y se compara su
            # selftest con el de las fuentes (requiere proceso elevado por el
            # manifiesto requireAdministrator).
            $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
            if ($isAdmin) {
                $selfFile = Join-Path $env:TEMP 'iso_exe_selftest.txt'
                Remove-Item $selfFile -Force -ErrorAction SilentlyContinue
                $env:ISOMETRIA_NOSHOW = '1'
                $env:ISOMETRIA_SELFTEST_FILE = $selfFile
                try {
                    $proc = Start-Process -FilePath $exe -PassThru -Wait
                    $exeExit = $proc.ExitCode
                } finally {
                    $env:ISOMETRIA_NOSHOW = $null
                    $env:ISOMETRIA_SELFTEST_FILE = $null
                }
                $exeLine = ''
                if (Test-Path $selfFile) { $exeLine = ((Get-Content $selfFile -Raw) -replace '^SELFTEST:\s*','').Trim() }
                Remove-Item $selfFile -Force -ErrorAction SilentlyContinue
                if ($exeExit -eq 0 -and $exeLine -eq $script:SourceSelftest) { Ok "el EXE ejecutado produce el mismo selftest que las fuentes ($exeLine)" }
                else { Bad "comportamiento del EXE distinto: exit=$exeExit selftest='$exeLine' (fuente='$($script:SourceSelftest)')" }
            } else {
                Write-Host "  [WARN] proceso no elevado: no se pudo ejecutar el EXE headless para comparar comportamiento." -ForegroundColor Yellow
            }
        }
    }
} catch { Bad "no se pudo verificar el EXE: $($_.Exception.Message)" }

# 7) Perfiles ---------------------------------------------------------------
Write-Host "`n[7/9] Perfiles"
try {
    if (-not $script:Catalog) {
        . "$root\Engine\Catalog.ps1"
    }
    $profileDir = Join-Path $root 'Profiles'
    $f0 = $script:fail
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

    if ($script:fail -eq $f0) { Ok "perfiles validos (ids y riesgos)" }
} catch { Bad "excepcion validando perfiles: $($_.Exception.Message)" }

# 8) Contratos del journal vs catalogo ---------------------------------------
Write-Host "`n[8/9] Contratos del journal (Engine\Contracts.json)"
try {
    $tmpContracts = Join-Path $script:TestSandbox 'iso_contracts_check.json'
    & powershell -NoProfile -ExecutionPolicy Bypass -File "$root\tools\New-JournalContracts.ps1" -OutPath $tmpContracts | Out-Null
    if (-not (Test-Path $tmpContracts)) { Bad "no se pudo regenerar Contracts.json" }
    else {
        $expected = (Get-Content $tmpContracts -Raw -Encoding UTF8) | ConvertFrom-Json
        $actualPath = Join-Path $root 'Engine\Contracts.json'
        if (-not (Test-Path $actualPath)) { Bad "falta Engine\Contracts.json (genera con tools\New-JournalContracts.ps1)" }
        else {
            $actual = (Get-Content $actualPath -Raw -Encoding UTF8) | ConvertFrom-Json
            $exp = $expected | ConvertTo-Json -Depth 8 -Compress
            $act = $actual | ConvertTo-Json -Depth 8 -Compress
            if ($exp -eq $act) { Ok "contratos sincronizados con Catalog.ps1" }
            else { Bad "Engine\Contracts.json esta desactualizado: regenera con tools\New-JournalContracts.ps1" }
        }
        Remove-Item $tmpContracts -Force -ErrorAction SilentlyContinue
    }
} catch { Bad "no se pudieron verificar los contratos: $($_.Exception.Message)" }

# 9) Firma Authenticode ------------------------------------------------------
Write-Host "`n[9/9] Firma Authenticode del EXE"
try {
    $exePath = Join-Path $root 'ISO_Optimizer.exe'
    if (-not (Test-Path $exePath)) { Bad "no existe ISO_Optimizer.exe" }
    else {
        $sig = Get-AuthenticodeSignature -FilePath $exePath
        if ($sig.Status -eq 'Valid') { Ok "firma valida: $($sig.SignerCertificate.Subject)" }
        elseif ($RequireSignature) { Bad "se requiere firma valida y el EXE esta en estado '$($sig.Status)'" }
        else { Write-Host "  [WARN] EXE sin firma valida ('$($sig.Status)'); usa -RequireSignature en releases." -ForegroundColor Yellow }
    }
} catch { Bad "no se pudo verificar la firma: $($_.Exception.Message)" }

# Resultado ------------------------------------------------------------------
Write-Host ""
if ($fail -eq 0) { Write-Host "==> PASS  [OK]  El proyecto esta integro." -ForegroundColor Green }
else { Write-Host "==> FAIL  [X]  $fail problema(s). Revisa arriba (o llevalo a Claude)." -ForegroundColor Red; exit 1 }

} finally { Remove-TestEnvironment }
