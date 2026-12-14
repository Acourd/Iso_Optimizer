<#
  Test-JournalSecurity.ps1
  ------------------------
  Prueba de seguridad del journal de reversion.

  Objetivo: demostrar que NINGUNA entrada importada o manipulada puede
  ejecutar comandos ni tocar recursos que su tweak no declara:
    - TODA entrada del journal exige firma HMAC de esta maquina (no solo las
      rutas con comodines).
    - Firma falsificada / payload manipulado -> rechazado.
    - Rutas Run / ImagePath / cruzadas / campos extra -> rechazado.
    - Reinicio (misma clave) acepta; perdida de clave (otra clave) rechaza.

  No requiere admin. Usa journal y clave aislados por LOCALAPPDATA temporal
  para las pruebas de reinicio/pérdida.
#>
$root = Split-Path $PSScriptRoot -Parent
$script:fail = 0
$script:pass = 0
function Ok ($m){ Write-Host "  [OK ] $m" -ForegroundColor Green; $script:pass++ }
function Bad($m){ Write-Host "  [FAIL] $m" -ForegroundColor Red; $script:fail++ }

function New-TestJournalLine { param($Object) return ($Object | ConvertTo-Json -Depth 8 -Compress) }

# Limpia journal + sidecars (head/bak/lock): los tests escriben el journal a
# mano y el head firmado, correctamente, sanearia el contenido manipulado.
function Clear-JournalFiles {
    foreach ($f in @("$($script:Journal)", "$($script:Journal).bak", "$($script:Journal).old", "$($script:Journal).head", "$($script:Journal).head.bak", "$($script:Journal).tmp", "$($script:Journal).lock")) {
        Remove-Item $f -Force -ErrorAction SilentlyContinue
    }
    $script:ConsumedIds = $null
    $script:ConsumedIdsStamp = $null
    $script:JournalIntegrityFailed = $false
}

function Test-UnsignedRejected {
    param($Entry, [string]$Message)
    Clear-JournalFiles
    [System.IO.File]::WriteAllLines($script:Journal, @(New-TestJournalLine $Entry))
    if (@(Get-Journal).Count -eq 0) { Ok $Message } else { Bad "$Message (la entrada sin firma fue aceptada)" }
}

function Test-SignedAccepted {
    param([hashtable]$Entry, [string]$Message)
    Clear-JournalFiles
    Add-JournalEntry $Entry | Out-Null
    if (@(Get-Journal).Count -eq 1) { Ok $Message } else { Bad "$Message (la entrada firmada fue rechazada)" }
}

function Invoke-IsolatedPowerShell {
    param([string]$ScriptText)
    $f = Join-Path $env:TEMP ("iso_child_{0}.ps1" -f ([guid]::NewGuid().ToString('N')))
    Set-Content -Path $f -Value $ScriptText -Encoding UTF8
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $f 2>&1
    $code = $LASTEXITCODE
    Remove-Item $f -Force -ErrorAction SilentlyContinue
    return @{ Output = (($out | Out-String).Trim()); Exit = $code }
}

# --- Entorno aislado ---------------------------------------------------------
. "$PSScriptRoot\Test-Environment.ps1"
Initialize-TestEnvironment
. "$root\Engine\Core.ps1"
. "$root\Engine\Catalog.ps1"
$script:KnownTweakIds = $null
$script:JournalValidationWarned = $true
$script:Journal = Join-Path $script:TestSandbox ("iso_sec_journal_{0}.jsonl" -f ([guid]::NewGuid().ToString('N')))
$script:LogFile = Join-Path $script:TestSandbox ("iso_sec_log_{0}.log" -f ([guid]::NewGuid().ToString('N')))
$script:LogDir = $script:TestSandbox
$canary = Join-Path $env:TEMP ("iso_canary_{0}.txt" -f ([guid]::NewGuid().ToString('N')))
$script:ExtraTweakIds += 'V_SEC'
$script:TestContracts = @{
    'V_SEC' = [pscustomobject]@{
        Reg = @([pscustomobject]@{ Path = 'HKCU:\Control Panel\IsoSecTest'; Name = 'N'; Type = 'DWord' })
        Service = @(); Action = @()
    }
}

try {
    Write-Host "`n=== ISOMETRY :: test de seguridad del journal ===`n" -ForegroundColor Cyan

    # 1) Ejecucion arbitraria con RevertCmd (formato antiguo) ------------------
    $legit = @{ TweakId = 'net-mtu-1420'; Kind = 'cmd'; Action = 'net.mtu'; Reversible = $true; Params = @{ Map = @{ 'AdaptadorInexistenteXYZ' = 1500 } } }
    Clear-JournalFiles
    Add-JournalEntry $legit | Out-Null   # entrada firmada y valida (falla al revertir, sin tocar el sistema)
    Add-Content -Path $script:Journal -Value (New-TestJournalLine @{
        TweakId = 'net-mtu-1420'; Kind = 'cmd'
        RevertCmd = "New-Item -Path '$canary' -Force | Out-Null"
    })
    $loaded = @(Get-Journal)
    if ($loaded.Count -eq 1 -and -not (Test-Path $canary)) { Ok 'entrada sin firma con RevertCmd crudo rechazada' }
    else { Bad "Get-Journal devolvio $($loaded.Count) entradas (esperado 1)" }
    Restore-Tweak -TweakId 'net-mtu-1420' | Out-Null
    if (-not (Test-Path $canary)) { Ok 'Restore-Tweak no ejecuto el RevertCmd no firmado' }
    else { Bad 'EJECUCION ARBITRARIA: el canary fue creado' }

    # 2) Entradas SIN firma rechazadas en TODOS los tipos -----------------------
    Test-UnsignedRejected @{ TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKCU:\SOFTWARE\Microsoft\GameBar'; Name = 'AutoGameModeEnabled'; OldValue = 0; OldType = 'DWord'; Existed = $true } 'registro concreto sin firma rechazado'
    Test-UnsignedRejected @{ TweakId = 'net-mtu-1420'; Kind = 'cmd'; Action = 'net.mtu'; Reversible = $true; Params = @{ Map = @{ 'Ethernet' = 1500 } } } 'comando sin firma rechazado'
    Test-UnsignedRejected @{ TweakId = 'svc-sysmain-manual'; Kind = 'service'; Name = 'SysMain'; OldValue = 'Auto' } 'servicio sin firma rechazado'
    Test-UnsignedRejected @{ TweakId = 'net-root-ca-update'; Kind = 'cmd'; Action = 'cert.rootsync'; Reversible = $true; Params = @{ Thumbs = @('AB12CD34EF567890AB12CD34EF567890AB12CD34') } } 'cmd forjado (cert.rootsync) sin firma rechazado'

    # 3) Acciones/tweaks/rutas no permitidas ------------------------------------
    Test-UnsignedRejected @{ TweakId = 'game-mode-on'; Kind = 'cmd'; Action = 'evil.action'; Params = @{}; Reversible = $true } 'accion fuera del allowlist rechazada'
    Test-UnsignedRejected @{ TweakId = 'tweak-inexistente'; Kind = 'reg'; Path = 'HKCU:\Control Panel\X'; Name = 'N'; OldValue = 0; OldType = 'DWord'; Existed = $false } 'tweak desconocido rechazado'
    Test-UnsignedRejected @{ TweakId = 'net-mtu-1420'; Kind = 'cmd'; Action = 'net.mtu'; Reversible = $true; Params = @{ Map = @{ "Ethernet'; Start-Process calc #" = 1500 } } } 'parametros con inyeccion rechazados'
    Test-UnsignedRejected @{ TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Name = 'Evil'; OldValue = 'C:\evil.exe'; OldType = 'String'; Existed = $true } 'ruta Run (HKCU) rechazada'
    Test-UnsignedRejected @{ TweakId = 'cpu-systemresponsiveness'; Kind = 'reg'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\EvilSvc'; Name = 'ImagePath'; OldValue = 'C:\evil.exe'; OldType = 'String'; Existed = $true } 'ImagePath falso en HKLM rechazado'
    Test-UnsignedRejected @{ TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR'; Name = 'AllowGameDVR'; OldValue = 1; OldType = 'DWord'; Existed = $true } 'ruta de otro tweak rechazada'
    Test-UnsignedRejected @{ TweakId = 'game-mode-on'; Kind = 'cmd'; Action = 'power.setactive'; Reversible = $true; Params = @{ Scheme = 'SCHEME_MIN' } } 'accion cruzada rechazada'
    Test-UnsignedRejected @{ TweakId = 'svc-sysmain-manual'; Kind = 'service'; Name = 'DiagTrack'; OldValue = 'Auto' } 'servicio no declarado por el tweak rechazado'
    Test-UnsignedRejected @{ TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Name = 'Evil'; OldValue = 'x'; OldType = 'String'; Existed = $true; Extra = 'ignorame'; RevertCmd = 'calc' } 'campos extra no saltan la validacion'

    # 4) Rutas dinamicas: sin firma rechazadas; firmadas aceptadas ---------------
    $wildPath = 'HKLM:\SYSTEM\CurrentControlSet\Enum\PCI\VEN_10DE&DEV_9999\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties'
    Test-UnsignedRejected @{ TweakId = 'net-msi-mode'; Kind = 'reg'; Path = $wildPath; Name = 'MSISupported'; OldValue = 0; OldType = 'DWord'; Existed = $true } 'ruta dinamica (Enum\*) sin firma rechazada'
    Test-UnsignedRejected @{ TweakId = 'net-tcp-latency'; Kind = 'reg'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\{fake-guid}'; Name = 'TcpAckFrequency'; OldValue = 0; OldType = 'DWord'; Existed = $true } 'ruta dinamica (Interfaces\*) sin firma rechazada'
    Test-UnsignedRejected @{ TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Enum\*\Device Parameters'; Name = 'X'; OldValue = 0; OldType = 'DWord'; Existed = $false } 'comodin literal (*) en el journal rechazado'
    Clear-JournalFiles
    Add-JournalEntry @{ TweakId = 'net-msi-mode'; Kind = 'reg'; Path = $wildPath; Name = 'MSISupported'; OldValue = 0; OldType = 'DWord'; Existed = $true } | Out-Null
    if (@(Get-Journal).Count -eq 1) { Ok 'ruta dinamica firmada localmente aceptada (proveniencia verificada)' } else { Bad 'una entrada firmada localmente fue rechazada' }

    # 5) Entradas firmadas validas aceptadas ------------------------------------
    Test-SignedAccepted @{ TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKCU:\SOFTWARE\Microsoft\GameBar'; Name = 'AutoGameModeEnabled'; OldValue = 0; OldType = 'DWord'; Existed = $true; NewValue = 1 } 'registro concreto firmado aceptado'
    Test-SignedAccepted @{ TweakId = 'svc-sysmain-manual'; Kind = 'service'; Name = 'SysMain'; OldValue = 'Auto'; WasRunning = $true; NewValue = 'Manual' } 'servicio firmado aceptado'
    Test-SignedAccepted @{ TweakId = 'net-mtu-1420'; Kind = 'cmd'; Action = 'net.mtu'; Reversible = $true; Params = @{ Map = @{ 'Ethernet' = 1500 } } } 'comando firmado aceptado'

    # 6) Firma falsificada / payload manipulado ---------------------------------
    Test-SignedAccepted @{ TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKCU:\SOFTWARE\Microsoft\GameBar'; Name = 'AutoGameModeEnabled'; OldValue = 0; OldType = 'DWord'; Existed = $true } 'entrada firmada para prueba de firma falsificada' | Out-Null
    $line = (Get-Content $script:Journal -TotalCount 1)
    $obj = $line | ConvertFrom-Json
    $obj.Sig = 'AAAA' + $obj.Sig.Substring(4)
    [System.IO.File]::WriteAllLines($script:Journal, @(($obj | ConvertTo-Json -Depth 8 -Compress)))
    $jf = @(Get-Journal)
    $forged = @($jf | Where-Object { "$($_.Sig)" -like 'AAAA*' }).Count
    if ($jf.Count -le 1 -and $forged -eq 0) { Ok 'firma falsificada: contenido no aceptado (journal saneado o bloqueado)' }
    else { Bad "se acepto una firma falsificada (entradas=$($jf.Count) forged=$forged)" }

    Test-SignedAccepted @{ TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKCU:\SOFTWARE\Microsoft\GameBar'; Name = 'AutoGameModeEnabled'; OldValue = 0; OldType = 'DWord'; Existed = $true } 'entrada firmada para prueba de payload manipulado' | Out-Null
    $obj = (Get-Content $script:Journal -TotalCount 1) | ConvertFrom-Json
    $obj.OldValue = 1   # payload manipulado, firma intacta
    [System.IO.File]::WriteAllLines($script:Journal, @(($obj | ConvertTo-Json -Depth 8 -Compress)))
    $jp = @(Get-Journal)
    $forgedOld = @($jp | Where-Object { "$($_.OldValue)" -eq '1' }).Count
    if ($jp.Count -le 1 -and $forgedOld -eq 0) { Ok 'payload manipulado: no aceptado (journal saneado o bloqueado)' }
    else { Bad "se acepto un payload manipulado (entradas=$($jp.Count) old=1=$forgedOld)" }

    # 7) Import-Journal ----------------------------------------------------------
    $importPath = Join-Path $script:TestSandbox ("iso_sec_import_{0}.jsonl" -f ([guid]::NewGuid().ToString('N')))
    Clear-JournalFiles
    Add-JournalEntry @{ TweakId = 'game-mode-on'; Kind = 'reg'; Path = 'HKCU:\SOFTWARE\Microsoft\GameBar'; Name = 'AutoGameModeEnabled'; OldValue = 0; OldType = 'DWord'; Existed = $true } | Out-Null
    $signedLine = (Get-Content $script:Journal -TotalCount 1)
    $evil5 = New-TestJournalLine @{ TweakId = 'game-mode-on'; Kind = 'cmd'; RevertCmd = "New-Item -Path '$canary' -Force | Out-Null" }
    [System.IO.File]::WriteAllLines($importPath, @($evil5, $signedLine, 'esto no es json'))
    $imp = Import-Journal -Path $importPath
    if ($imp.Imported -eq 0 -and $imp.Rejected -eq 2) { Ok 'Import-Journal rechazo todo lo no confiable' }
    else { Bad "Import-Journal: imported=$($imp.Imported) rejected=$($imp.Rejected) duplicate=$($imp.Duplicates) (esperado 0/2/1)" }

    # 8) Reinicio (misma clave) y perdida de clave (otra clave) ------------------
    Clear-JournalFiles
    $childA = @"
. '$root\Engine\Core.ps1'
. '$root\Engine\Catalog.ps1'
`$script:Journal = '$($script:Journal)'
`$script:LogDir = '$($env:TEMP)'; `$script:LogFile = Join-Path '$($env:TEMP)' 'iso_child_a.log'
Add-JournalEntry @{ TweakId='game-mode-on'; Kind='reg'; Path='HKCU:\SOFTWARE\Microsoft\GameBar'; Name='AutoGameModeEnabled'; OldValue=0; OldType='DWord'; Existed=`$true } | Out-Null
Write-Output ('COUNT=' + @(Get-Journal).Count)
"@
    $rA = Invoke-IsolatedPowerShell $childA
    if ($rA.Output -match 'COUNT=1') { Ok 'reinicio: la entrada firmada se valida en un proceso nuevo (misma clave)' } else { Bad "reinicio: hijo A devolvio '$($rA.Output)'" }

    $otherLocal = Join-Path $script:TestSandbox 'other-key'
    New-Item -ItemType Directory -Path $otherLocal -Force | Out-Null
    $childB = @"
`$env:LOCALAPPDATA = '$otherLocal'
. '$root\Engine\Core.ps1'
. '$root\Engine\Catalog.ps1'
`$script:Journal = '$($script:Journal)'
`$script:LogDir = '$($env:TEMP)'; `$script:LogFile = Join-Path '$($env:TEMP)' 'iso_child_b.log'
`$count = @(Get-Journal).Count
`$blocked = 0
`$curGm = try { Get-ItemPropertyValue -Path 'HKCU:\SOFTWARE\Microsoft\GameBar' -Name 'AutoGameModeEnabled' -ErrorAction Stop } catch { -1 }
`$nextGm = if (`$curGm -eq 1) { 0 } else { 1 }
try { Set-RegValue -TweakId 'game-mode-on' -Path 'HKCU:\SOFTWARE\Microsoft\GameBar' -Name 'AutoGameModeEnabled' -Value `$nextGm -Type DWord } catch { `$blocked = 1 }
Write-Output ('COUNT=' + `$count + ' BLOCKED=' + `$blocked)
"@
    $rB = Invoke-IsolatedPowerShell $childB
    if ($rB.Output -match 'COUNT=0 BLOCKED=1') { Ok 'perdida de clave: entradas invisibles y NUEVAS mutaciones bloqueadas' } else { Bad "perdida de clave: hijo B devolvio '$($rB.Output)'" }
    # Removed with the verified test sandbox in finally.

    # 9) API de mutacion ---------------------------------------------------------
    [System.IO.File]::WriteAllLines($script:Journal, @(''))
    $threw = $false
    try { Invoke-TweakCmd -TweakId 'game-mode-on' -Action 'evil' -ApplyParams @{} -RevertParams @{} } catch { $threw = $true }
    if ($threw) { Ok 'Invoke-TweakCmd rechaza acciones fuera del allowlist' } else { Bad 'Invoke-TweakCmd acepto una accion desconocida' }

    $jBefore = @(Get-Journal).Count
    $threw = $false
    try { Invoke-TweakCmd -TweakId 'net-mtu-1420' -Action 'net.mtu' -ApplyParams @{} -RevertParams @{ Map = @{ "bad'name" = 1500 } } } catch { $threw = $true }
    if ($threw -and @(Get-Journal).Count -eq $jBefore) { Ok 'reversion invalida detectada antes de aplicar (nada journalizado)' } else { Bad 'se aplico un cambio con reversion invalida' }

    $bad = Invoke-TweakCommand 'cmd /c exit 3'
    $good = Invoke-TweakCommand 'cmd /c exit 0'
    if (-not $bad.Ok -and $good.Ok) { Ok 'Invoke-TweakCommand detecta exit codes no cero' } else { Bad "exit codes: bad.Ok=$($bad.Ok) good.Ok=$($good.Ok)" }

    # 10) Entradas fallidas se retienen -----------------------------------------
    Clear-JournalFiles
    Add-JournalEntry @{ TweakId = 'net-mtu-1420'; Kind = 'cmd'; Action = 'net.mtu'; Reversible = $true; Params = @{ Map = @{ 'AdaptadorInexistenteXYZ' = 1500 } } } | Out-Null
    $r = Restore-Tweak -TweakId 'net-mtu-1420'
    if ($r.Failed -eq 1 -and @(Get-Journal).Count -eq 1) { Ok 'reversion fallida conserva la entrada para reintento' }
    else { Bad "reversion fallida: failed=$($r.Failed) journal=$(@(Get-Journal).Count) (esperado 1 y 1)" }

    # 11) Anti-replay: una entrada ya consumida no puede reimportarse ----------
    foreach ($f in @("$($script:Journal)", "$($script:Journal).bak", "$($script:Journal).old", "$($script:Journal).head", "$($script:Journal).head.bak", "$($script:Journal).lock", "$($script:Journal).tmp")) {
        Remove-Item $f -Force -ErrorAction SilentlyContinue
    }
    Set-RegValue -TweakId 'V_SEC' -Path 'HKCU:\Control Panel\IsoSecTest' -Name 'N' -Value 5 -Type DWord | Out-Null
    $replayLine = (Get-Content $script:Journal -TotalCount 1)
    $rv = Restore-Tweak -TweakId 'V_SEC'
    reg delete 'HKCU\Control Panel\IsoSecTest' /f *> $null
    $tombstonePresent = [bool](Select-String -Path $script:Journal -Pattern '"consumed"' -Quiet)
    [System.IO.File]::WriteAllLines($script:Journal, @($replayLine))
    if ($rv.Failed -eq 0 -and @(Get-Journal).Count -eq 0) { Ok 'replay directo: entrada ya consumida rechazada' }
    else { Bad "replay directo: failed=$($rv.Failed) journal=$(@(Get-Journal).Count)" }
    if ($tombstonePresent) { Ok 'el consumo vive como lapida firmada dentro del journal (sin archivo aparte)' }
    else { Bad 'no se encontro lapida de consumo en el journal' }
    $replayFile = Join-Path $env:TEMP ("iso_replay_{0}.jsonl" -f ([guid]::NewGuid().ToString('N')))
    [System.IO.File]::WriteAllLines($replayFile, @($replayLine))
    $impReplay = Import-Journal -Path $replayFile
    if ($impReplay.Imported -eq 0 -and $impReplay.Rejected -eq 1) { Ok 'replay por importacion: entrada consumida rechazada' }
    else { Bad "replay import: imported=$($impReplay.Imported) rejected=$($impReplay.Rejected)" }
    Remove-Item $replayFile -Force -ErrorAction SilentlyContinue

    # 12) Recuperacion ante journal con corrupcion PARCIAL (.bak) ----------------
    foreach ($f in @("$($script:Journal)", "$($script:Journal).bak", "$($script:Journal).old", "$($script:Journal).head", "$($script:Journal).head.bak", "$($script:Journal).tmp")) {
        Remove-Item $f -Force -ErrorAction SilentlyContinue
    }
    Add-JournalEntry @{ TweakId = 'V_SEC'; Kind = 'reg'; Path = 'HKCU:\Control Panel\IsoSecTest'; Name = 'N'; OldValue = 0; OldType = 'DWord'; Existed = $false } | Out-Null
    $validLine = (Get-Content $script:Journal -TotalCount 1)
    Save-Journal @(Get-Journal)   # genera el .bak del ultimo estado bueno
    [System.IO.File]::WriteAllText($script:Journal, ($validLine + [Environment]::NewLine + 'basura{mitad'))
    if (@(Get-Journal).Count -eq 1) { Ok 'corrupcion parcial: restaurado el estado completo desde .bak' }
    else { Bad "corrupcion parcial: no se recupero (count=$(@(Get-Journal).Count))" }

    # 13) Lock exclusivo entre instancias ---------------------------------------
    $lockPath = "$($script:Journal).lock"
    $held = [System.IO.File]::Open($lockPath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
    $script:JournalLockTimeoutMs = 300
    $blocked = $false
    try { [void](Get-Journal) } catch { $blocked = $true }
    $held.Dispose()
    $script:JournalLockTimeoutMs = 10000
    $open = $false
    try {
        $probe = [System.IO.File]::Open($lockPath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
        $probe.Dispose()
        $open = $true
    } catch {}
    if ($blocked -and $open) { Ok 'lock exclusivo: bloquea a otra instancia y se libera al terminar' }
    else { Bad "lock: blocked=$blocked openAfter=$open" }

    Write-Host ""
    if ($script:fail -eq 0) { Write-Host "==> PASS  [OK]  Journal seguro: $($script:pass) comprobaciones." -ForegroundColor Green }
    else { Write-Host "==> FAIL  [X]  $($script:fail) fallo(s) de seguridad." -ForegroundColor Red }
} finally {
    foreach ($f in @("$($script:Journal)", "$($script:Journal).bak", "$($script:Journal).old", "$($script:Journal).head", "$($script:Journal).head.bak", "$($script:Journal).lock", "$($script:Journal).tmp")) {
        Remove-Item $f -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path $canary) { Remove-Item $canary -Force -ErrorAction SilentlyContinue }
    if ($importPath -and (Test-Path $importPath)) { Remove-Item $importPath -Force -ErrorAction SilentlyContinue }
    if (Test-Path $script:LogFile) { Remove-Item $script:LogFile -Force -ErrorAction SilentlyContinue }
    reg delete 'HKCU\Control Panel\IsoSecTest' /f *> $null
    Remove-TestEnvironment
}

if ($script:fail -gt 0) { exit 1 }
exit 0
