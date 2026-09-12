<#
  Test-JournalSecurity.ps1
  ------------------------
  Prueba de seguridad del journal de reversion.

  Objetivo: demostrar que NINGUN contenido de un Journal.json importado o
  manipulado puede ejecutar comandos. El journal solo debe aceptar entradas
  con esquema valido, tweak conocido y (para Kind='cmd') una accion del
  registro allowlist con parametros validados.

  No requiere admin y no toca el journal real del usuario.
#>
$root = Split-Path $PSScriptRoot -Parent
$script:fail = 0
$script:pass = 0

function Ok ($m){ Write-Host "  [OK ] $m" -ForegroundColor Green; $script:pass++ }
function Bad($m){ Write-Host "  [FAIL] $m" -ForegroundColor Red; $script:fail++ }

function New-TestJournalLine {
    param($Object)
    return ($Object | ConvertTo-Json -Depth 8 -Compress)
}

# --- Entorno aislado ---------------------------------------------------------
. "$root\Engine\Core.ps1"
. "$root\Engine\Catalog.ps1"
$script:KnownTweakIds = $null
$script:JournalValidationWarned = $true
$script:Journal = Join-Path $env:TEMP ("iso_sec_journal_{0}.jsonl" -f ([guid]::NewGuid().ToString('N')))
$script:LogFile = Join-Path $env:TEMP ("iso_sec_log_{0}.log" -f ([guid]::NewGuid().ToString('N')))
$script:LogDir = $env:TEMP
$canary = Join-Path $env:TEMP ("iso_canary_{0}.txt" -f ([guid]::NewGuid().ToString('N')))

try {
    Write-Host "`n=== ISOMETRY :: test de seguridad del journal ===`n" -ForegroundColor Cyan

    # 1) Entrada maliciosa con RevertCmd (formato antiguo) ---------------------
    $evil = New-TestJournalLine @{
        TweakId = 'game-mode-on'; Kind = 'cmd'
        RevertCmd = "New-Item -Path '$canary' -Force | Out-Null"
    }
    $legit = New-TestJournalLine @{
        TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKCU:\Control Panel\IsoSecTest'
        Name = 'N'; OldValue = 1; OldType = 'DWord'; Existed = $true; NewValue = 5
    }
    [System.IO.File]::WriteAllLines($script:Journal, @($evil, $legit))

    $loaded = @(Get-Journal)
    if ($loaded.Count -eq 1 -and "$($loaded[0].Kind)" -eq 'reg') { Ok 'entrada con RevertCmd crudo rechazada; entrada valida conservada' }
    else { Bad "Get-Journal devolvio $($loaded.Count) entradas (esperado 1 reg)" }

    $res = Restore-Tweak -TweakId 'game-mode-on'
    if (-not (Test-Path $canary)) { Ok 'Restore-Tweak no ejecuto el RevertCmd malicioso (canary ausente)' }
    else { Bad 'EJECUCION ARBITRARIA: el canary fue creado por el journal' }

    # 2) Accion no allowlist ---------------------------------------------------
    $evil2 = New-TestJournalLine @{
        TweakId = 'game-mode-on'; Kind = 'cmd'; Action = 'evil.action'; Params = @{}; Reversible = $true
    }
    [System.IO.File]::WriteAllLines($script:Journal, @($evil2))
    if (@(Get-Journal).Count -eq 0) { Ok 'accion fuera del allowlist rechazada' } else { Bad 'accion desconocida aceptada' }

    # 3) Tweak desconocido -----------------------------------------------------
    $evil3 = New-TestJournalLine @{
        TweakId = 'tweak-inexistente'; Kind = 'reg'; Path = 'HKCU:\Control Panel\X'
        Name = 'N'; OldValue = 0; OldType = 'DWord'; Existed = $false
    }
    [System.IO.File]::WriteAllLines($script:Journal, @($evil3))
    if (@(Get-Journal).Count -eq 0) { Ok 'tweak desconocido rechazado' } else { Bad 'tweak desconocido aceptado' }

    # 4) Parametros maliciosos en accion valida --------------------------------
    $evil4 = New-TestJournalLine @{
        TweakId = 'net-mtu-1420'; Kind = 'cmd'; Action = 'net.mtu'; Reversible = $true
        Params = @{ Map = @{ "Ethernet'; Start-Process calc #" = 1500 } }
    }
    [System.IO.File]::WriteAllLines($script:Journal, @($evil4))
    if (@(Get-Journal).Count -eq 0) { Ok 'parametros con inyeccion rechazados' } else { Bad 'parametros maliciosos aceptados' }

    # 5) Import-Journal solo fusiona lo valido ---------------------------------
    $importPath = Join-Path $env:TEMP ("iso_sec_import_{0}.jsonl" -f ([guid]::NewGuid().ToString('N')))
    $garbage = 'esto no es json'
    $evil5 = New-TestJournalLine @{
        TweakId = 'game-mode-on'; Kind = 'cmd'
        RevertCmd = "New-Item -Path '$canary' -Force | Out-Null"
    }
    [System.IO.File]::WriteAllLines($script:Journal, @($legit))
    [System.IO.File]::WriteAllLines($importPath, @($evil5, $legit, $garbage))
    $imp = Import-Journal -Path $importPath
    if ($imp.Imported -eq 0 -and $imp.Rejected -eq 2) { Ok 'Import-Journal rechazo todo lo no confiable' }
    else { Bad "Import-Journal: imported=$($imp.Imported) rejected=$($imp.Rejected) duplicate=$($imp.Duplicates) (esperado 0/2/1)" }

    # 6) Invoke-TweakCmd rechaza acciones desconocidas -------------------------
    $threw = $false
    try { Invoke-TweakCmd -TweakId 'game-mode-on' -Action 'evil' -ApplyParams @{} -RevertParams @{} } catch { $threw = $true }
    if ($threw) { Ok 'Invoke-TweakCmd rechaza acciones fuera del allowlist' } else { Bad 'Invoke-TweakCmd acepto una accion desconocida' }

    # 7) Parametros de reversion invalidos se detectan ANTES de aplicar --------
    $jBefore = @(Get-Journal).Count
    $threw = $false
    try {
        Invoke-TweakCmd -TweakId 'net-mtu-1420' -Action 'net.mtu' -ApplyParams @{} -RevertParams @{ Map = @{ "bad'name" = 1500 } }
    } catch { $threw = $true }
    if ($threw -and @(Get-Journal).Count -eq $jBefore) { Ok 'reversion invalida detectada antes de aplicar (nada journalizado)' }
    else { Bad 'se aplico un cambio con reversion invalida' }

    # 8) Codigos de salida reales ----------------------------------------------
    $bad = Invoke-TweakCommand 'cmd /c exit 3'
    $good = Invoke-TweakCommand 'cmd /c exit 0'
    if (-not $bad.Ok -and $good.Ok) { Ok 'Invoke-TweakCommand detecta exit codes no cero' } else { Bad "exit codes: bad.Ok=$($bad.Ok) good.Ok=$($good.Ok)" }

    # 9) Entradas fallidas se retienen en el journal ---------------------------
    $failing = New-TestJournalLine @{
        TweakId = 'net-mtu-1420'; Kind = 'cmd'; Action = 'net.mtu'; Reversible = $true
        Params = @{ Map = @{ 'AdaptadorInexistenteXYZ' = 1500 } }
    }
    [System.IO.File]::WriteAllLines($script:Journal, @($failing))
    $r = Restore-Tweak -TweakId 'net-mtu-1420'
    if ($r.Failed -eq 1 -and @(Get-Journal).Count -eq 1) { Ok 'reversion fallida conserva la entrada para reintento' }
    else { Bad "reversion fallida: failed=$($r.Failed) journal=$(@(Get-Journal).Count) (esperado 1 y 1)" }

    Write-Host ""
    if ($script:fail -eq 0) { Write-Host "==> PASS  [OK]  Journal seguro: $($script:pass) comprobaciones." -ForegroundColor Green }
    else { Write-Host "==> FAIL  [X]  $($script:fail) fallo(s) de seguridad." -ForegroundColor Red }
} finally {
    if (Test-Path $script:Journal) { Remove-Item $script:Journal -Force -ErrorAction SilentlyContinue }
    if (Test-Path $canary) { Remove-Item $canary -Force -ErrorAction SilentlyContinue }
    if (Test-Path $importPath) { Remove-Item $importPath -Force -ErrorAction SilentlyContinue }
    if (Test-Path $script:LogFile) { Remove-Item $script:LogFile -Force -ErrorAction SilentlyContinue }
}

if ($script:fail -gt 0) { exit 1 }
exit 0
