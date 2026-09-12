<#
  Test-JournalSecurity.ps1
  ------------------------
  Prueba de seguridad del journal de reversion.

  Objetivo: demostrar que NINGUN contenido de un Journal.json importado o
  manipulado puede ejecutar comandos NI escribir en rutas/servicios/acciones
  que su tweak no declara (contratos exactos de Engine\Contracts.json).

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

function Test-EntryRejected {
    param($Entry, [string]$Message)
    [System.IO.File]::WriteAllLines($script:Journal, @(New-TestJournalLine $Entry))
    if (@(Get-Journal).Count -eq 0) { Ok $Message } else { Bad "$Message (la entrada fue aceptada)" }
}

function Test-EntryAccepted {
    param($Entry, [string]$Message)
    [System.IO.File]::WriteAllLines($script:Journal, @(New-TestJournalLine $Entry))
    if (@(Get-Journal).Count -eq 1) { Ok $Message } else { Bad "$Message (la entrada fue rechazada)" }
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

    # 1) Ejecucion arbitraria con RevertCmd (formato antiguo) ------------------
    $evil = New-TestJournalLine @{
        TweakId = 'net-mtu-1420'; Kind = 'cmd'
        RevertCmd = "New-Item -Path '$canary' -Force | Out-Null"
    }
    # Entrada valida de contrato que falla sin tocar el sistema (adaptador inexistente).
    $legit = @{ TweakId = 'net-mtu-1420'; Kind = 'cmd'; Action = 'net.mtu'; Reversible = $true; Params = @{ Map = @{ 'AdaptadorInexistenteXYZ' = 1500 } } }
    [System.IO.File]::WriteAllLines($script:Journal, @($evil, (New-TestJournalLine $legit)))

    $loaded = @(Get-Journal)
    if ($loaded.Count -eq 1 -and "$($loaded[0].Kind)" -eq 'cmd') { Ok 'entrada con RevertCmd crudo rechazada; contrato valido conservado' }
    else { Bad "Get-Journal devolvio $($loaded.Count) entradas (esperado 1 cmd)" }

    $res = Restore-Tweak -TweakId 'net-mtu-1420'
    if (-not (Test-Path $canary)) { Ok 'Restore-Tweak no ejecuto el RevertCmd malicioso (canary ausente)' }
    else { Bad 'EJECUCION ARBITRARIA: el canary fue creado por el journal' }

    # 2) Accion no allowlist ---------------------------------------------------
    Test-EntryRejected @{
        TweakId = 'game-mode-on'; Kind = 'cmd'; Action = 'evil.action'; Params = @{}; Reversible = $true
    } 'accion fuera del allowlist rechazada'

    # 3) Tweak desconocido -----------------------------------------------------
    Test-EntryRejected @{
        TweakId = 'tweak-inexistente'; Kind = 'reg'; Path = 'HKCU:\Control Panel\X'
        Name = 'N'; OldValue = 0; OldType = 'DWord'; Existed = $false
    } 'tweak desconocido rechazado'

    # 4) Parametros maliciosos en accion valida --------------------------------
    Test-EntryRejected @{
        TweakId = 'net-mtu-1420'; Kind = 'cmd'; Action = 'net.mtu'; Reversible = $true
        Params = @{ Map = @{ "Ethernet'; Start-Process calc #" = 1500 } }
    } 'parametros con inyeccion rechazados'

    # 5) PERSISTENCIA: tweak conocido + ruta Run -------------------------------
    Test-EntryRejected @{
        TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
        Name = 'Evil'; OldValue = 'C:\evil.exe'; OldType = 'String'; Existed = $true
    } 'ruta Run (HKCU) rechazada por contrato'

    Test-EntryRejected @{
        TweakId = 'cpu-systemresponsiveness'; Kind = 'reg'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\EvilSvc'
        Name = 'ImagePath'; OldValue = 'C:\evil.exe'; OldType = 'String'; Existed = $true
    } 'ImagePath de servicio falso en HKLM rechazado por contrato'

    # 6) Ruta valida pero de OTRO tweak (acciones cruzadas) ---------------------
    Test-EntryRejected @{
        TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR'
        Name = 'AllowGameDVR'; OldValue = 1; OldType = 'DWord'; Existed = $true
    } 'ruta de otro tweak rechazada'

    Test-EntryRejected @{
        TweakId = 'game-mode-on'; Kind = 'cmd'; Action = 'power.setactive'; Reversible = $true
        Params = @{ Scheme = 'SCHEME_MIN' }
    } 'accion cruzada (game-mode-on no declara power.setactive) rechazada'

    Test-EntryRejected @{
        TweakId = 'svc-sysmain-manual'; Kind = 'service'; Name = 'DiagTrack'; OldValue = 'Auto'
    } 'servicio no declarado por el tweak rechazado'

    # 7) Campo extra no salta el contrato --------------------------------------
    Test-EntryRejected @{
        TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
        Name = 'Evil'; OldValue = 'x'; OldType = 'String'; Existed = $true; Extra = 'ignorame'; RevertCmd = 'calc'
    } 'campos extra no saltan la validacion de contrato'

    # 8) Entrada legitima de contrato aceptada ---------------------------------
    Test-EntryAccepted @{
        TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKCU:\SOFTWARE\Microsoft\GameBar'
        Name = 'AutoGameModeEnabled'; OldValue = 0; OldType = 'DWord'; Existed = $true; NewValue = 1
    } 'entrada valida segun contrato aceptada'

    # 8b) Rutas dinamicas SIN firma local: rechazadas --------------------------
    $wildPath = 'HKLM:\SYSTEM\CurrentControlSet\Enum\PCI\VEN_10DE&DEV_9999\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties'
    Test-EntryRejected @{
        TweakId = 'net-msi-mode'; Kind = 'reg'; Path = $wildPath
        Name = 'MSISupported'; OldValue = 0; OldType = 'DWord'; Existed = $true
    } 'ruta dinamica (Enum\*) sin firma HMAC rechazada (no abarca dispositivos no capturados)'

    Test-EntryRejected @{
        TweakId = 'net-tcp-latency'; Kind = 'reg'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\{fake-guid}'
        Name = 'TcpAckFrequency'; OldValue = 0; OldType = 'DWord'; Existed = $true
    } 'ruta dinamica (Interfaces\*) sin firma HMAC rechazada'

    Test-EntryRejected @{
        TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Enum\*\Device Parameters'
        Name = 'X'; OldValue = 0; OldType = 'DWord'; Existed = $false
    } 'ruta con comodin literal (*) en el journal rechazada'

    # 8c) La misma ruta dinamica FIRMADA por la maquina si se acepta -----------
    if (Test-Path $script:Journal) { Remove-Item $script:Journal -Force }
    $sigId = Add-JournalEntry @{
        TweakId = 'net-msi-mode'; Kind = 'reg'; Path = $wildPath
        Name = 'MSISupported'; OldValue = 0; OldType = 'DWord'; Existed = $true
    }
    if (@(Get-Journal).Count -eq 1) { Ok 'ruta dinamica firmada localmente aceptada (proveniencia verificada)' }
    else { Bad 'una entrada firmada localmente fue rechazada' }

    # 9) Import-Journal solo fusiona lo valido ---------------------------------
    $importPath = Join-Path $env:TEMP ("iso_sec_import_{0}.jsonl" -f ([guid]::NewGuid().ToString('N')))
    $garbage = 'esto no es json'
    $evil5 = New-TestJournalLine @{
        TweakId = 'game-mode-on'; Kind = 'cmd'
        RevertCmd = "New-Item -Path '$canary' -Force | Out-Null"
    }
    [System.IO.File]::WriteAllLines($script:Journal, @((New-TestJournalLine $legit)))
    [System.IO.File]::WriteAllLines($importPath, @($evil5, (New-TestJournalLine $legit), $garbage))
    $imp = Import-Journal -Path $importPath
    if ($imp.Imported -eq 0 -and $imp.Rejected -eq 2) { Ok 'Import-Journal rechazo todo lo no confiable' }
    else { Bad "Import-Journal: imported=$($imp.Imported) rejected=$($imp.Rejected) duplicate=$($imp.Duplicates) (esperado 0/2/1)" }

    # 10) Invoke-TweakCmd rechaza acciones desconocidas ------------------------
    $threw = $false
    try { Invoke-TweakCmd -TweakId 'game-mode-on' -Action 'evil' -ApplyParams @{} -RevertParams @{} } catch { $threw = $true }
    if ($threw) { Ok 'Invoke-TweakCmd rechaza acciones fuera del allowlist' } else { Bad 'Invoke-TweakCmd acepto una accion desconocida' }

    # 11) Parametros de reversion invalidos se detectan ANTES de aplicar -------
    $jBefore = @(Get-Journal).Count
    $threw = $false
    try {
        Invoke-TweakCmd -TweakId 'net-mtu-1420' -Action 'net.mtu' -ApplyParams @{} -RevertParams @{ Map = @{ "bad'name" = 1500 } }
    } catch { $threw = $true }
    if ($threw -and @(Get-Journal).Count -eq $jBefore) { Ok 'reversion invalida detectada antes de aplicar (nada journalizado)' }
    else { Bad 'se aplico un cambio con reversion invalida' }

    # 12) Codigos de salida reales ---------------------------------------------
    $bad = Invoke-TweakCommand 'cmd /c exit 3'
    $good = Invoke-TweakCommand 'cmd /c exit 0'
    if (-not $bad.Ok -and $good.Ok) { Ok 'Invoke-TweakCommand detecta exit codes no cero' } else { Bad "exit codes: bad.Ok=$($bad.Ok) good.Ok=$($good.Ok)" }

    # 13) Entradas fallidas se retienen en el journal --------------------------
    $failing = @{
        TweakId = 'net-mtu-1420'; Kind = 'cmd'; Action = 'net.mtu'; Reversible = $true
        Params = @{ Map = @{ 'AdaptadorInexistenteXYZ' = 1500 } }
    }
    [System.IO.File]::WriteAllLines($script:Journal, @(New-TestJournalLine $failing))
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
