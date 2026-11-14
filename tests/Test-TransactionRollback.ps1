<#
  Test-TransactionRollback.ps1
  ----------------------------
  Pruebas Windows de journaling transaccional y rollback compensatorio:
    - El contrato del tweak se exige ANTES de toda mutacion (registro,
      servicio y accion).
    - Si una escritura falla, se compensa y solo entonces se retira la
      entrada del journal; si la compensacion falla, la entrada se conserva.
    - La clave de registro se journaliza antes de crearla (no queda basura).
    - Acciones multi-paso: fallo con compensacion OK -> sin entrada;
      fallo con compensacion KO -> entrada retenida.

  Los fallos se inyectan sombreando cmdlets (funciones que lanzan) para no
  tocar el sistema real. No requiere admin.
#>
$root = Split-Path $PSScriptRoot -Parent
$script:fail = 0
$script:pass = 0
function Ok ($m){ Write-Host "  [OK ] $m" -ForegroundColor Green; $script:pass++ }
function Bad($m){ Write-Host "  [FAIL] $m" -ForegroundColor Red; $script:fail++ }

. "$PSScriptRoot\Test-Environment.ps1"
Initialize-TestEnvironment
. "$root\Engine\Core.ps1"
. "$root\Engine\Catalog.ps1"
$script:KnownTweakIds = $null
$script:JournalValidationWarned = $true
$script:Journal = Join-Path $script:TestSandbox ("iso_tx_journal_{0}.jsonl" -f ([guid]::NewGuid().ToString('N')))
$script:LogFile = Join-Path $script:TestSandbox ("iso_tx_log_{0}.log" -f ([guid]::NewGuid().ToString('N')))
$script:LogDir = $script:TestSandbox
$txKey = 'HKCU:\Control Panel\IsoTxTest'
$txKey2 = 'HKCU:\Control Panel\IsoTxTest2'

# Contrato sintetico + acciones de prueba.
$script:ExtraTweakIds += 'V_TX'
$script:TestContracts = @{
    'V_TX' = [pscustomobject]@{
        Reg = @(
            [pscustomobject]@{ Path = $txKey;  Name = 'A'; Type = 'DWord' },
            [pscustomobject]@{ Path = $txKey;  Name = 'B'; Type = 'DWord' },
            [pscustomobject]@{ Path = $txKey2; Name = 'C'; Type = 'DWord' }
        )
        Service = @('SysMain')
        Action  = @('test.ok','test.fail','test.snap')
    }
}
$script:CmdActions['test.ok'] = [pscustomobject]@{
    Build = { param($p) 'cmd /c exit 3' }
    BuildRevert = { param($p) 'cmd /c exit 0' }
    Validate = { param($p) $true }
    PreSnapshot = $null; PostSnapshot = $null
}
$script:CmdActions['test.fail'] = [pscustomobject]@{
    Build = { param($p) 'cmd /c exit 3' }
    BuildRevert = { param($p) 'cmd /c exit 4' }
    Validate = { param($p) $true }
    PreSnapshot = $null; PostSnapshot = $null; Recover = $null
}
# Accion con snapshot (simula cert.rootsync) para probar pending/recuperacion.
$script:txSnapBefore = @('a')
$script:txSnapAfter = @('a','b')
$script:txSnapExpected = @('a','b')
$script:txSnapCurrent = @('a')
$script:txMarker = Join-Path $script:TestSandbox ("iso_tx_marker_{0}.txt" -f ([guid]::NewGuid().ToString('N')))
$script:CmdActions['test.snap'] = [pscustomobject]@{
    Build = { param($p, $snap) 'cmd /c exit 0' }
    BuildRevert = { param($p) "Set-Content -LiteralPath '$script:txMarker' -Value 'reverted'" }
    Validate = { param($p) return $p.ContainsKey('Thumbs') }
    PreSnapshot = { param($ap) return @{ Before = @($script:txSnapBefore); Expected = @($script:txSnapExpected) } }
    PostSnapshot = { param($snap, $ap)
        $added = @($script:txSnapAfter | Where-Object { @($snap.Before) -notcontains $_ -and @($snap.Expected) -contains $_ })
        return @{ Thumbs = $added }
    }
    Recover = { param($snap)
        # Igual que cert.rootsync: solo candidatos del snapshot esperado.
        $cand = @($script:txSnapCurrent | Where-Object { @($snap.Before) -notcontains $_ -and @($snap.Expected) -contains $_ })
        return @{ Thumbs = $cand }
    }
}

function Remove-TestKey {
    reg delete 'HKCU\Control Panel\IsoTxTest' /f *> $null
    reg delete 'HKCU\Control Panel\IsoTxTest2' /f *> $null
}
function Reset-Journal {
    foreach ($f in @("$($script:Journal)", "$($script:Journal).bak", "$($script:Journal).old", "$($script:Journal).head", "$($script:Journal).head.bak", "$($script:Journal).tmp", "$($script:Journal).lock")) {
        Remove-Item $f -Force -ErrorAction SilentlyContinue
    }
    $script:ConsumedIds = $null
    $script:ConsumedIdsStamp = $null
    $script:JournalIntegrityFailed = $false
}

try {
    Write-Host "`n=== ISOMETRY :: test de transacciones y rollback ===`n" -ForegroundColor Cyan
    Remove-TestKey; Reset-Journal

    # 1) Contrato exigido ANTES de mutar --------------------------------------
    $threw = $false
    try { Set-RegValue -TweakId 'V_TX' -Path 'HKCU:\Control Panel\IsoTxForeign' -Name 'X' -Value 1 -Type DWord } catch { $threw = $true }
    if ($threw -and -not (Test-Path 'HKCU:\Control Panel\IsoTxForeign') -and @(Get-Journal).Count -eq 0) { Ok 'Set-RegValue rechaza ruta no declarada antes de crear nada' }
    else { Bad 'Set-RegValue permitio una ruta fuera del contrato' }

    $threw = $false
    try { Set-RegValue -TweakId 'game-mode-on' -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Evil' -Name 'ImagePath' -Value 'x' -Type String } catch { $threw = $true }
    if ($threw) { Ok 'Set-RegValue rechaza rutas de persistencia (Services\Evil) en mutacion' } else { Bad 'Set-RegValue acepto Services\Evil' }

    $threw = $false
    try { Set-ServiceStartup -TweakId 'game-mode-on' -ServiceName 'SysMain' -StartType Disabled } catch { $threw = $true }
    if ($threw) { Ok 'Set-ServiceStartup rechaza servicios no declarados en mutacion' } else { Bad 'Set-ServiceStartup acepto un servicio ajeno al tweak' }

    $threw = $false
    try { Invoke-TweakCmd -TweakId 'game-mode-on' -Action 'power.setactive' -ApplyParams @{} -RevertParams @{ Scheme='SCHEME_MIN' } } catch { $threw = $true }
    if ($threw) { Ok 'Invoke-TweakCmd rechaza acciones cruzadas en mutacion' } else { Bad 'Invoke-TweakCmd acepto una accion cruzada' }

    # 2) Fallo de escritura con compensacion OK: sin journal y sin basura ------
    $script:txFailOnce = $true
    function New-ItemProperty {
        param([string]$Path, [string]$Name, $Value, [string]$PropertyType, [switch]$Force, [System.Management.Automation.ActionPreference]$ErrorAction)
        if ($script:txFailOnce) { $script:txFailOnce = $false; throw 'fallo forzado de escritura' }
        Microsoft.PowerShell.Management\New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $PropertyType -Force:$Force -ErrorAction $ErrorAction
    }
    $threw = $false
    try { Set-RegValue -TweakId 'V_TX' -Path $txKey -Name 'A' -Value 7 -Type DWord } catch { $threw = $true }
    Remove-Item Function:\New-ItemProperty
    if ($threw -and @(Get-Journal).Count -eq 0 -and -not (Test-Path $txKey)) { Ok 'fallo de escritura: compensado, sin entrada de journal y sin clave creada' }
    else { Bad "fallo de escritura: threw=$threw journal=$(@(Get-Journal).Count) key=$(Test-Path $txKey)" }

    # 3) Fallo de escritura con compensacion KO: entrada retenida --------------
    # El valor B existe: la compensacion debe reescribirlo y, al fallar la
    # escritura, no puede dejar el sistema verificado -> entrada retenida.
    New-Item -Path $txKey -Force | Out-Null
    New-ItemProperty -Path $txKey -Name 'B' -Value 1 -PropertyType DWord -Force | Out-Null
    function New-ItemProperty {
        param([string]$Path, [string]$Name, $Value, [string]$PropertyType, [switch]$Force, [System.Management.Automation.ActionPreference]$ErrorAction)
        throw 'fallo forzado de escritura persistente'
    }
    $threw = $false
    try { Set-RegValue -TweakId 'V_TX' -Path $txKey -Name 'B' -Value 9 -Type DWord } catch { $threw = $true }
    Remove-Item Function:\New-ItemProperty
    if ($threw -and @(Get-Journal).Count -eq 1) { Ok 'compensacion fallida: la entrada del journal se conserva' }
    else { Bad "compensacion fallida: threw=$threw journal=$(@(Get-Journal).Count) (esperado 1)" }
    Reset-Journal; Remove-TestKey

    # 4) Servicio: fallo en el apply con compensacion OK -> sin journal ---------
    # El mock lanza en el apply y, en la compensacion, no muta (el sistema
    # jamas cambio); la verificacion real del StartMode confirma "restaurado".
    function Get-Service { param($Name,$ErrorAction) [pscustomobject]@{Status='Stopped';StartType='Automatic'} }
    function Get-CimInstance { param($ClassName,$Filter,$ErrorAction) [pscustomobject]@{StartMode='Auto'} }
    $script:txSvcCalls = 0
    function Set-Service {
        param([string]$Name, [string]$StartupType, [System.Management.Automation.ActionPreference]$ErrorAction)
        $script:txSvcCalls++
        if ($script:txSvcCalls -eq 1) { throw 'fallo forzado de servicio' }
    }
    $threw = $false
    try { Set-ServiceStartup -TweakId 'V_TX' -ServiceName 'SysMain' -StartType Manual } catch { $threw = $true }
    Remove-Item Function:\Set-Service
    if ($threw -and @(Get-Journal).Count -eq 0) { Ok 'servicio: fallo compensado (tipo original restaurado) y entrada retirada' }
    else { Bad "servicio: threw=$threw journal=$(@(Get-Journal).Count) (esperado 0)" }

    # 5) Servicio: fallo persistente -> entrada retenida ------------------------
    function Set-Service {
        param([string]$Name, [string]$StartupType, [System.Management.Automation.ActionPreference]$ErrorAction)
        throw 'fallo forzado de servicio persistente'
    }
    $threw = $false
    try { Set-ServiceStartup -TweakId 'V_TX' -ServiceName 'SysMain' -StartType Manual } catch { $threw = $true }
    Remove-Item Function:\Set-Service
    if ($threw -and @(Get-Journal).Count -eq 1) { Ok 'servicio: compensacion fallida, entrada conservada' }
    else { Bad "servicio: threw=$threw journal=$(@(Get-Journal).Count) (esperado 1)" }
    Reset-Journal

    Remove-Item Function:\Get-Service,Function:\Get-CimInstance -ErrorAction SilentlyContinue

    # 6) Accion multi-paso: fallo + reversion OK -> sin journal -----------------
    $threw = $false
    try { Invoke-TweakCmd -TweakId 'V_TX' -Action 'test.ok' -ApplyParams @{} -RevertParams @{} } catch { $threw = $true }
    if ($threw -and @(Get-Journal).Count -eq 0) { Ok 'accion multi-paso: fallo compensado, sin entrada' }
    else { Bad "accion multi-paso: threw=$threw journal=$(@(Get-Journal).Count) (esperado 0)" }

    # 7) Accion multi-paso: fallo + reversion KO -> entrada retenida -----------
    $threw = $false
    try { Invoke-TweakCmd -TweakId 'V_TX' -Action 'test.fail' -ApplyParams @{} -RevertParams @{} } catch { $threw = $true }
    if ($threw -and @(Get-Journal).Count -eq 1) { Ok 'accion multi-paso: reversion KO, entrada retenida para reintento' }
    else { Bad "accion multi-paso KO: threw=$threw journal=$(@(Get-Journal).Count) (esperado 1)" }
    Reset-Journal

    # 8) NTP restaura el estado de ejecucion -----------------------------------
    $def = $script:CmdActions['time.ntp']
    $cmdNoRun = & $def.BuildRevert @{ StartType='Automatic'; Type='NT5DS'; NtpServer=''; HadNtpServer=$false; WasRunning=$false }
    $cmdRun = & $def.BuildRevert @{ StartType='Automatic'; Type='NT5DS'; NtpServer=''; HadNtpServer=$false; WasRunning=$true }
    if (("$cmdNoRun" -notmatch 'Start-Service') -and ("$cmdNoRun" -notmatch 'Restart-Service') -and ("$cmdNoRun" -match 'Stop-Service') -and ("$cmdRun" -match 'Restart-Service')) {
        Ok 'NTP: si estaba detenido no lo arranca (ni reinicia); si estaba activo lo relanza'
    } else { Bad 'NTP: el revert no respeta el estado de ejecucion original' }

    # 9) Transaccion POR TWEAK: fallo intermedio revierte lo ya aplicado --------
    Remove-TestKey; Reset-Journal
    $applyFail = {
        Set-RegValue -TweakId 'V_TX' -Path $txKey -Name 'A' -Value 7 -Type DWord
        Set-RegValue -TweakId 'V_TX' -Path $txKey -Name 'B' -Value 8 -Type DWord
        throw 'fallo intermedio simulado'
    }
    $res = Invoke-TweakTransaction -TweakId 'V_TX' -Apply $applyFail
    if ((-not $res.Ok) -and $res.Compensated -and -not (Test-Path $txKey) -and @(Get-Journal).Count -eq 0) {
        Ok 'fallo entre dos mutaciones reales: ambas se revierten (transaccion por tweak)'
    } else {
        Bad "transaccion por tweak: ok=$($res.Ok) comp=$($res.Compensated) key=$(Test-Path $txKey) journal=$(@(Get-Journal).Count)"
    }

    # 9b) El rollback NO toca entradas de ejecuciones anteriores ----------------
    Remove-TestKey; Reset-Journal
    Set-RegValue -TweakId 'V_TX' -Path $txKey -Name 'A' -Value 11 -Type DWord | Out-Null  # sesion previa
    $oldEntryId = (@(Get-Journal)[0].Id)
    $applyFail2 = {
        Set-RegValue -TweakId 'V_TX' -Path $txKey -Name 'B' -Value 22 -Type DWord
        throw 'fallo de la segunda sesion'
    }
    $res2 = Invoke-TweakTransaction -TweakId 'V_TX' -Apply $applyFail2
    $j = @(Get-Journal)
    $oldKept = @($j | Where-Object { "$($_.Id)" -eq "$oldEntryId" -and "$($_.Name)" -eq 'A' }).Count -eq 1
    if ((-not $res2.Ok) -and $res2.Compensated -and $oldKept -and $j.Count -eq 1 -and (Get-RegValue $txKey 'A') -eq 11) {
        Ok 'rollback acotado: conserva entradas previas del mismo tweak y revierte solo lo nuevo'
    } else {
        Bad "rollback acotado: ok=$($res2.Ok) comp=$($res2.Compensated) oldKept=$oldKept journal=$($j.Count) A=$(Get-RegValue $txKey 'A')"
    }
    Reset-Journal; Remove-TestKey

    # 9c) Reapply del MISMO recurso: el rollback repone el valor de esta llamada
    Remove-TestKey; Reset-Journal
    Set-RegValue -TweakId 'V_TX' -Path $txKey -Name 'A' -Value 11 -Type DWord | Out-Null  # sesion previa
    $applyFail3 = {
        Set-RegValue -TweakId 'V_TX' -Path $txKey -Name 'A' -Value 33 -Type DWord
        throw 'fallo tras reapply'
    }
    $res3 = Invoke-TweakTransaction -TweakId 'V_TX' -Apply $applyFail3
    $aNow = Get-RegValue $txKey 'A'
    $j3 = @(Get-Journal)
    if ((-not $res3.Ok) -and $res3.Compensated -and $aNow -eq 11 -and $j3.Count -eq 1) {
        Ok 'reapply transaccional: cada operacion journaliza su estado y el rollback repone el valor previo'
    } else {
        Bad "reapply: ok=$($res3.Ok) comp=$($res3.Compensated) A=$aNow journal=$($j3.Count)"
    }
    Reset-Journal; Remove-TestKey

    # 10) PostSnapshot: entrada PENDING antes de mutar y final al terminar ------
    Reset-Journal; Remove-TestKey
    Invoke-TweakCmd -TweakId 'V_TX' -Action 'test.snap' -ApplyParams @{} -RevertParams $null
    $j = @(Get-Journal)
    if ($j.Count -eq 1 -and -not [bool]$j[0].Pending -and @($j[0].Params.Thumbs).Count -eq 1 -and @($j[0].Params.Thumbs)[0] -eq 'b') {
        Ok 'accion con snapshot: journal final firmado con el delta real (acotado al SST)'
    } else { Bad "snapshot: journal=$($j.Count) pending=$([bool]$j[0].Pending) thumbs=$(@($j[0].Params.Thumbs) -join ',')" }
    Reset-Journal

    # 11) Crash simulado: la recuperacion solo toca certificados del SST -------
    Add-JournalEntry @{ TweakId='V_TX'; Kind='cmd'; Action='test.snap'; Pending=$true; Before=@{ Before=@('a'); Expected=@('a','b') } } | Out-Null
    $script:txSnapCurrent = @('a','zzz')   # cambio ajeno al SST: NO debe tocarse
    Remove-Item $script:txMarker -Force -ErrorAction SilentlyContinue
    $rr = Restore-Tweak -TweakId 'V_TX'
    if ($rr.Failed -eq 0 -and -not (Test-Path $script:txMarker) -and @(Get-Journal).Count -eq 0) {
        Ok 'crash pending: no elimina certificados ajenos al snapshot esperado'
    } else { Bad "crash ajeno: failed=$($rr.Failed) marker=$(Test-Path $script:txMarker) journal=$(@(Get-Journal).Count)" }

    Add-JournalEntry @{ TweakId='V_TX'; Kind='cmd'; Action='test.snap'; Pending=$true; Before=@{ Before=@('a'); Expected=@('a','b') } } | Out-Null
    $script:txSnapCurrent = @('a','b')     # certificado del SST agregado antes del crash
    Remove-Item $script:txMarker -Force -ErrorAction SilentlyContinue
    $rr2 = Restore-Tweak -TweakId 'V_TX'
    $markerOk = (Test-Path $script:txMarker) -and ((Get-Content $script:txMarker -Raw).Trim() -eq 'reverted')
    if ($rr2.Failed -eq 0 -and $markerOk -and @(Get-Journal).Count -eq 0) {
        Ok 'crash pending: recupera el certificado del SST agregado por la ejecucion'
    } else { Bad "crash propio: failed=$($rr2.Failed) marker=$markerOk journal=$(@(Get-Journal).Count)" }

    # 12) No reversible: se journaliza ANTES de ejecutar ------------------------
    Reset-Journal
    $threw = $false
    try { Invoke-TweakCmd -TweakId 'V_TX' -Action 'test.fail' -ApplyParams @{} -NoRevert } catch { $threw = $true }
    $jnr = @(Get-Journal)
    if ($threw -and $jnr.Count -eq 1 -and "$($jnr[0].Reversible)" -eq 'False') {
        Ok 'accion no reversible: el intento queda journalizado antes de mutar'
    } else { Bad "no reversible: threw=$threw journal=$($jnr.Count) reversible=$($jnr[0].Reversible)" }
    Reset-Journal

    # 13) Pending con snapshot incompleto: recuperacion bloqueada, entrada retenida
    Add-JournalEntry @{ TweakId='V_TX'; Kind='cmd'; Action='test.snap'; Pending=$true; Before=@{ Before=@('a') } } | Out-Null
    $rri = Restore-Tweak -TweakId 'V_TX'
    if ($rri.Failed -eq 1 -and @(Get-Journal).Count -eq 1) {
        Ok 'snapshot incompleto: la recuperacion se bloquea y la entrada se conserva'
    } else { Bad "snapshot incompleto: failed=$($rri.Failed) journal=$(@(Get-Journal).Count)" }
    Reset-Journal

    Write-Host ""
    if ($script:fail -eq 0) { Write-Host "==> PASS  [OK]  Transacciones: $($script:pass) comprobaciones." -ForegroundColor Green }
    else { Write-Host "==> FAIL  [X]  $($script:fail) fallo(s) de transaccion." -ForegroundColor Red }
} finally {
    Remove-Item Function:\New-ItemProperty -ErrorAction SilentlyContinue
    Remove-Item Function:\Set-Service -ErrorAction SilentlyContinue
    if (Test-Path $script:Journal) { Remove-Item $script:Journal -Force -ErrorAction SilentlyContinue }
    if (Test-Path $script:LogFile) { Remove-Item $script:LogFile -Force -ErrorAction SilentlyContinue }
    if ($script:txMarker -and (Test-Path $script:txMarker)) { Remove-Item $script:txMarker -Force -ErrorAction SilentlyContinue }
    Remove-TestKey
    Remove-TestEnvironment
}

if ($script:fail -gt 0) { exit 1 }
exit 0
