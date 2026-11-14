# Main-thread lifecycle for a single isolated engine runspace.
function Get-EngineWorkerSource {
    if($script:EmbeddedWorkerSourceBase64){ return [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($script:EmbeddedWorkerSourceBase64)) }
    $parts=@('WorkerBootstrap.ps1','Core.ps1','Catalog.ps1','Planning.ps1','Measurements.ps1','GameSession.ps1','GameConfig.ps1','Gaming.ps1','Capture.ps1','Network.ps1','Worker.ps1')
    return (($parts | ForEach-Object { [IO.File]::ReadAllText((Join-Path (Join-Path $script:Root 'Engine') $_)) }) -join [Environment]::NewLine)
}
function Start-EngineOperation {
    param([Parameter(Mandatory)][ValidateSet('apply','revert-selected','revert-all','backup','clean-analyze','clean','rescue','dns','ram','maintenance','measure-import','product-scan','session-start','session-end','capture-native','network-scan','network-diagnose','network-dns','game-config-apply','game-config-revert')][string]$Kind,[hashtable]$Payload=@{})
    if($script:EngineOperation){ throw 'Ya hay una operacion en curso' }
    $state=[hashtable]::Synchronized(@{ CancelRequested=$false; Complete=$false; CurrentId=''; Completed=0; Total=0; Result=$null; Events=(New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]') })
    $context=@{Root=$script:Root;Lang=$script:Lang;IsConsolidated=[bool]$script:IsConsolidated;Contracts=$script:EmbeddedContractsJson;Locales=$script:EmbeddedLocalesJson}
    $request=@{Kind=$Kind;Payload=$Payload}
    $rs=$null; $ps=$null
    try {
        $source=Get-EngineWorkerSource
        $rs=[runspacefactory]::CreateRunspace(); $rs.ApartmentState='MTA'; $rs.Open()
        $ps=[powershell]::Create(); $ps.Runspace=$rs
        [void]$ps.AddScript($source).AddArgument($context).AddArgument($request).AddArgument($state)
        $handle=$ps.BeginInvoke()
        $script:EngineOperation=@{PS=$ps;Runspace=$rs;Handle=$handle;State=$state;Kind=$Kind}
        return $state
    } catch {
        if($ps){$ps.Dispose()}; if($rs){$rs.Dispose()}; throw
    }
}
function Request-EngineCancellation {
    if($script:EngineOperation){ $script:EngineOperation.State.CancelRequested=$true; return $true }
    return $false
}
function Receive-EngineOperation {
    if(-not $script:EngineOperation){return $null}
    $operation=$script:EngineOperation
    if(-not $operation.Handle.IsCompleted){return $null}
    try {
        $exception=$null
        try { $operation.PS.EndInvoke($operation.Handle) | Out-Null } catch { $exception=$_.Exception.Message }
        $result=$operation.State.Result
        if(-not $result){ throw "El motor termino sin resultado. $exception $($operation.PS.Streams.Error | Out-String)" }
        return $result
    } finally {
        $operation.PS.Dispose(); $operation.Runspace.Dispose(); $script:EngineOperation=$null
    }
}
