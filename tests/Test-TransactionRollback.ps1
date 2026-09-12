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

. "$root\Engine\Core.ps1"
. "$root\Engine\Catalog.ps1"
$script:KnownTweakIds = $null
$script:JournalValidationWarned = $true
$script:Journal = Join-Path $env:TEMP ("iso_tx_journal_{0}.jsonl" -f ([guid]::NewGuid().ToString('N')))
$script:LogFile = Join-Path $env:TEMP ("iso_tx_log_{0}.log" -f ([guid]::NewGuid().ToString('N')))
$script:LogDir = $env:TEMP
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
        Action  = @('test.ok','test.fail')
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
    PreSnapshot = $null; PostSnapshot = $null
}

function Remove-TestKey {
    reg delete 'HKCU\Control Panel\IsoTxTest' /f *> $null
    reg delete 'HKCU\Control Panel\IsoTxTest2' /f *> $null
}
function Reset-Journal { if (Test-Path $script:Journal) { Remove-Item $script:Journal -Force -ErrorAction SilentlyContinue } }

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
    if (("$cmdNoRun" -match 'Stop-Service -Name w32time') -and ("$cmdRun" -notmatch 'Stop-Service -Name w32time')) { Ok 'NTP: revert detiene w32time solo si estaba detenido' }
    else { Bad 'NTP: el revert no respeta el estado de ejecucion original' }

    Write-Host ""
    if ($script:fail -eq 0) { Write-Host "==> PASS  [OK]  Transacciones: $($script:pass) comprobaciones." -ForegroundColor Green }
    else { Write-Host "==> FAIL  [X]  $($script:fail) fallo(s) de transaccion." -ForegroundColor Red }
} finally {
    Remove-Item Function:\New-ItemProperty -ErrorAction SilentlyContinue
    Remove-Item Function:\Set-Service -ErrorAction SilentlyContinue
    if (Test-Path $script:Journal) { Remove-Item $script:Journal -Force -ErrorAction SilentlyContinue }
    if (Test-Path $script:LogFile) { Remove-Item $script:LogFile -Force -ErrorAction SilentlyContinue }
    Remove-TestKey
}

if ($script:fail -gt 0) { exit 1 }
exit 0
