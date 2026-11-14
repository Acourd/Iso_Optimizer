<#
  New-JournalContracts.ps1
  ------------------------
  Genera Engine\Contracts.json: el contrato EXACTO de mutaciones de cada
  tweak del catalogo, extrayendolo estaticamente del AST de Catalog.ps1.

  Por cada tweak se registran:
    Reg     -> lista de { Path(pattern); Name; Type } que el tweak escribe
    Service -> nombres de servicio que el tweak modifica
    Action  -> acciones allowlist que el tweak invoca

  El journal solo acepta entradas que encajen con el contrato de su tweak:
  una entrada importada/manipulada que apunte a otra ruta (p.ej. una clave
  Run) o use una accion/servicio que el tweak no declara se rechaza.

  Uso: powershell -File tools\New-JournalContracts.ps1 [-OutPath <ruta>]
#>
param(
    [string]$CatalogPath = (Join-Path (Split-Path $PSScriptRoot -Parent) 'Engine\Catalog.ps1'),
    [string]$OutPath = (Join-Path (Split-Path $PSScriptRoot -Parent) 'Engine\Contracts.json')
)

$ErrorActionPreference = 'Stop'

$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($CatalogPath, [ref]$null, [ref]$parseErrors)
if ($parseErrors) {
    throw ('Catalog.ps1 tiene errores de sintaxis: ' + (($parseErrors | ForEach-Object { $_.Message }) -join '; '))
}

function Get-ValueExpression {
    param($Node)
    if ($null -eq $Node) { return $null }
    if ($Node -is [System.Management.Automation.Language.AssignmentStatementAst]) { return $Node.Right }
    if ($Node -is [System.Management.Automation.Language.PipelineAst]) {
        foreach ($el in $Node.PipelineElements) {
            if ($el -is [System.Management.Automation.Language.CommandExpressionAst]) { return (Get-ValueExpression $el.Expression) }
        }
    }
    if ($Node -is [System.Management.Automation.Language.CommandExpressionAst]) { return (Get-ValueExpression $Node.Expression) }
    return $Node
}

function Get-HashtableValue {
    param($HashtableAst, [string]$Key)
    foreach ($kv in $HashtableAst.KeyValuePairs) {
        if ("$($kv.Item1.Value)" -eq $Key) { return (Get-ValueExpression $kv.Item2) }
    }
    return $null
}

function Get-CommandName {
    param($CommandAst)
    $name = $CommandAst.GetCommandName()
    if ($name) { return $name }
    return ''
}

function Get-CommandParameterValueAst {
    param($CommandAst, [string]$ParameterName)
    $elements = @($CommandAst.CommandElements)
    for ($i = 0; $i -lt $elements.Count; $i++) {
        $el = $elements[$i]
        if ($el -is [System.Management.Automation.Language.CommandParameterAst] -and $el.ParameterName -eq $ParameterName) {
            if ($i + 1 -lt $elements.Count) { return $elements[$i + 1] }
            return $null
        }
    }
    return $null
}

function Resolve-ExprPattern {
    param($Expr, [hashtable]$Scope)
    if ($null -eq $Expr) { return $null }
    if ($Expr -is [System.Management.Automation.Language.CommandExpressionAst]) { return (Resolve-ExprPattern $Expr.Expression $Scope) }
    switch ($Expr.GetType().Name) {
        'StringConstantExpressionAst' { return $Expr.Value }
        'ConstantExpressionAst' { return "$($Expr.Value)" }
        'ExpandableStringExpressionAst' {
            $raw = $Expr.Value
            foreach ($nested in $Expr.NestedExpressions) {
                $pat = Resolve-ExprPattern $nested $Scope
                if (-not $pat) { $pat = '*' }
                $raw = $raw.Replace($nested.Extent.Text, $pat)
            }
            return $raw
        }
        'VariableExpressionAst' {
            $name = $Expr.VariablePath.UserPath
            if ($Scope.ContainsKey($name)) {
                $val = $Scope[$name]
                if ($val -is [hashtable]) {
                    if ($val.Kind -eq 'Children') { return $val.Pattern }
                    if ($val.Kind -eq 'List' -and $val.Items.Count -eq 1) { return $val.Items[0] }
                }
                return $val
            }
            return $null
        }
        'MemberExpressionAst' {
            if ($Expr.Extent.Text -eq '$_.PSPath' -and $Scope.ContainsKey('_:PSPath')) { return $Scope['_:PSPath'] }
            return '*'
        }
        default { return $null }
    }
}

function Get-ArrayItems {
    param($Expr, [hashtable]$Scope)
    # Extrae items de @(...), listas literales y pipelines de valores.
    if ($Expr -is [System.Management.Automation.Language.CommandExpressionAst]) { return (Get-ArrayItems $Expr.Expression $Scope) }
    if ($Expr -is [System.Management.Automation.Language.ParenExpressionAst]) { return (Get-ArrayItems $Expr.Pipeline $Scope) }
    if ($Expr -is [System.Management.Automation.Language.ArrayLiteralAst]) {
        $items = @()
        foreach ($el in $Expr.Elements) {
            $p = Resolve-ExprPattern $el $Scope
            if (-not $p) { return $null }
            $items += $p
        }
        return @{ Kind = 'List'; Items = $items }
    }
    if ($Expr -is [System.Management.Automation.Language.ArrayExpressionAst]) {
        $items = @()
        foreach ($st in $Expr.SubExpression.Statements) {
            $sub = Get-ArrayItems $st $Scope
            if ($sub -is [hashtable] -and $sub.Kind -eq 'List') { $items += $sub.Items }
            elseif ($sub -is [string]) { $items += $sub }
            else { return $null }
        }
        return @{ Kind = 'List'; Items = $items }
    }
    if ($Expr -is [System.Management.Automation.Language.PipelineAst]) {
        $found = $null
        foreach ($el in $Expr.PipelineElements) {
            if ($el -is [System.Management.Automation.Language.CommandExpressionAst]) {
                $found = Get-ArrayItems $el.Expression $Scope
            } elseif ($el -is [System.Management.Automation.Language.CommandAst]) {
                # Commands are not literal arrays and must never be evaluated.
                return $null
            }
        }
        return $found
    }
    return $null
}

function Resolve-Collection {
    param($Expr, [hashtable]$Scope)
    # Devuelve: Children(Pattern) | List(Items) | Pattern | $null
    if ($null -eq $Expr) { return $null }
    if ($Expr -is [System.Management.Automation.Language.CommandExpressionAst]) { return (Resolve-Collection $Expr.Expression $Scope) }
    if ($Expr -is [System.Management.Automation.Language.ParenExpressionAst]) { return (Resolve-Collection $Expr.Pipeline $Scope) }
    if ($Expr -is [System.Management.Automation.Language.ArrayExpressionAst]) { return (Get-ArrayItems $Expr $Scope) }
    if ($Expr -is [System.Management.Automation.Language.ArrayLiteralAst]) { return (Get-ArrayItems $Expr $Scope) }
    if ($Expr -is [System.Management.Automation.Language.PipelineAst]) {
        $cmds = @($Expr.PipelineElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandAst] })
        if ($cmds.Count -eq 0) {
            foreach ($el in $Expr.PipelineElements) {
                if ($el -is [System.Management.Automation.Language.CommandExpressionAst]) { return (Resolve-Collection $el.Expression $Scope) }
            }
            return $null
        }
        if ((Get-CommandName $cmds[0]) -eq 'Get-ChildItem') {
            $base = Get-CommandParameterValueAst $cmds[0] 'Path'
            if (-not $base) {
                $els = @($cmds[0].CommandElements)
                if ($els.Count -gt 1 -and -not ($els[1] -is [System.Management.Automation.Language.CommandParameterAst])) { $base = $els[1] }
            }
            $bp = Resolve-ExprPattern $base $Scope
            if ($bp) { return @{ Kind = 'Children'; Pattern = "$bp\*" } }
        }
        return Resolve-ExprPattern $Expr $Scope
    }
    if ($Expr -is [System.Management.Automation.Language.VariableExpressionAst]) {
        $name = $Expr.VariablePath.UserPath
        if ($Scope.ContainsKey($name) -and $Scope[$name] -is [hashtable]) { return $Scope[$name] }
        $p = Resolve-ExprPattern $Expr $Scope
        if ($p) { return $p }
        return $null
    }
    return Resolve-ExprPattern $Expr $Scope
}

function Add-RegContract {
    param($Contracts, [string]$TweakId, [string]$PathPattern, [string]$Name, [string]$Type)
    if ([string]::IsNullOrWhiteSpace($PathPattern) -or [string]::IsNullOrWhiteSpace($Name)) { return }
    foreach ($existing in $Contracts[$TweakId].Reg) {
        if ($existing.Path -eq $PathPattern -and $existing.Name -eq $Name) { return }
    }
    $Contracts[$TweakId].Reg += [pscustomobject]@{ Path = $PathPattern; Name = $Name; Type = $Type }
}

function Walk-Statements {
    param($Statements, [hashtable]$Scope, $Contracts)
    foreach ($stmt in $Statements) {
        if ($stmt -is [System.Management.Automation.Language.AssignmentStatementAst]) {
            $lhs = $stmt.Left
            if ($lhs -is [System.Management.Automation.Language.VariableExpressionAst]) {
                $name = $lhs.VariablePath.UserPath
                $val = Resolve-Collection $stmt.Right $Scope
                if ($val) {
                    if ("$($stmt.Operator)" -eq 'PlusEquals' -and $Scope[$name] -is [hashtable] -and $Scope[$name].Kind -eq 'List' -and $val -is [string]) {
                        $Scope[$name].Items += $val
                    } else {
                        $Scope[$name] = $val
                    }
                }
            }
            Walk-Statement $stmt.Right $Scope $Contracts
            continue
        }
        Walk-Statement $stmt $Scope $Contracts
    }
}

function Walk-Statement {
    param($Node, [hashtable]$Scope, $Contracts)
    if ($null -eq $Node) { return }
    switch ($Node.GetType().Name) {
        'PipelineAst' {
            $cmds = @($Node.PipelineElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandAst] })
            $base = $null
            if ($cmds.Count -ge 1 -and (Get-CommandName $cmds[0]) -eq 'Get-ChildItem') {
                $baseAst = Get-CommandParameterValueAst $cmds[0] 'Path'
                if (-not $baseAst) {
                    $els = @($cmds[0].CommandElements)
                    if ($els.Count -gt 1 -and -not ($els[1] -is [System.Management.Automation.Language.CommandParameterAst])) { $baseAst = $els[1] }
                }
                $base = Resolve-ExprPattern $baseAst $Scope
            }
            foreach ($cmd in $cmds) {
                $cname = Get-CommandName $cmd
                if ($cname -eq 'ForEach-Object') {
                    foreach ($el in $cmd.CommandElements) {
                        if ($el -is [System.Management.Automation.Language.ScriptBlockExpressionAst]) {
                            $child = Clone-Scope $Scope
                            if ($base) { $child['_:PSPath'] = "$base\*" }
                            Walk-Statements $el.ScriptBlock.EndBlock.Statements $child $Contracts
                        }
                    }
                } else {
                    Process-Command $cmd $Scope $Contracts
                }
            }
        }
        'ForEachStatementAst' {
            $varName = $Node.Variable.VariablePath.UserPath
            $coll = Resolve-Collection $Node.Condition $Scope
            if ($coll -is [hashtable] -and $coll.Kind -eq 'Children') {
                $child = Clone-Scope $Scope
                $child[$varName] = $coll.Pattern
                Walk-Statements $Node.Body.Statements $child $Contracts
            } elseif ($coll -is [hashtable] -and $coll.Kind -eq 'List') {
                foreach ($item in $coll.Items) {
                    $child = Clone-Scope $Scope
                    $child[$varName] = $item
                    Walk-Statements $Node.Body.Statements $child $Contracts
                }
            } elseif ($coll -is [string]) {
                $child = Clone-Scope $Scope
                $child[$varName] = $coll
                Walk-Statements $Node.Body.Statements $child $Contracts
            } else {
                # Coleccion no resoluble (p.ej. Get-PnpDevice): recorrer con comodin.
                $child = Clone-Scope $Scope
                $child[$varName] = '*'
                Walk-Statements $Node.Body.Statements $child $Contracts
            }
        }
        'IfStatementAst' {
            foreach ($clause in $Node.Clauses) {
                Walk-Statements $clause.Item2.Statements (Clone-Scope $Scope) $Contracts
            }
            if ($Node.ElseClause) { Walk-Statements $Node.ElseClause.Statements (Clone-Scope $Scope) $Contracts }
        }
        'TryStatementAst' {
            Walk-Statements $Node.Body.Statements (Clone-Scope $Scope) $Contracts
            foreach ($catch in $Node.CatchClauses) { Walk-Statements $catch.Body.Statements (Clone-Scope $Scope) $Contracts }
            if ($Node.Finally) { Walk-Statements $Node.Finally.Statements (Clone-Scope $Scope) $Contracts }
        }
        'CommandAst' { Process-Command $Node $Scope $Contracts }
        'StatementBlockAst' { Walk-Statements $Node.Statements $Scope $Contracts }
        'ScriptBlockExpressionAst' { Walk-Statements $Node.ScriptBlock.EndBlock.Statements (Clone-Scope $Scope) $Contracts }
        'ParenExpressionAst' { Walk-Statement $Node.Pipeline $Scope $Contracts }
        'CommandExpressionAst' { Walk-Statement $Node.Expression $Scope $Contracts }
    }
}

function Clone-Scope {
    param([hashtable]$Scope)
    $c = @{}
    foreach ($k in $Scope.Keys) { $c[$k] = $Scope[$k] }
    return $c
}

function Process-Command {
    param($CommandAst, [hashtable]$Scope, $Contracts)
    $name = Get-CommandName $CommandAst
    switch ($name) {
        'Set-RegValue' {
            $pathAst = Get-CommandParameterValueAst $CommandAst 'Path'
            $nameAst = Get-CommandParameterValueAst $CommandAst 'Name'
            $typeAst = Get-CommandParameterValueAst $CommandAst 'Type'
            $path = Resolve-ExprPattern $pathAst $Scope
            $regName = Resolve-ExprPattern $nameAst $Scope
            $type = Resolve-ExprPattern $typeAst $Scope
            if (-not $type) { $type = 'DWord' }
            if ($path -and $regName) { Add-RegContract $Contracts $script:CurrentTweakId $path $regName $type }
        }
        'Set-ServiceStartup' {
            $svcAst = Get-CommandParameterValueAst $CommandAst 'ServiceName'
            $svc = Resolve-ExprPattern $svcAst $Scope
            if ($svc -and $Contracts[$script:CurrentTweakId].Service -notcontains $svc) {
                $Contracts[$script:CurrentTweakId].Service += $svc
            }
        }
        'Invoke-TweakCmd' {
            $actAst = Get-CommandParameterValueAst $CommandAst 'Action'
            $act = Resolve-ExprPattern $actAst $Scope
            if ($act -and $Contracts[$script:CurrentTweakId].Action -notcontains $act) {
                $Contracts[$script:CurrentTweakId].Action += $act
            }
        }
    }
    # Scriptblocks anidados en argumentos -Params / -ApplyParams no contienen mutaciones.
}

# ---------------------------------------------------------------------------
#  Recorrer el catalogo: cada hashtable con Id + Apply = un tweak
# ---------------------------------------------------------------------------
$contracts = @{}
$hashtables = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.HashtableAst] }, $true)
foreach ($h in $hashtables) {
    $idAst = Get-HashtableValue $h 'Id'
    $applyAst = Get-HashtableValue $h 'Apply'
    if (-not $idAst -or -not $applyAst) { continue }
    $id = "$($idAst.Value)"
    if ($id -notmatch '^[a-z0-9][a-z0-9\-\.]*$') { continue }
    if (-not ($applyAst -is [System.Management.Automation.Language.ScriptBlockExpressionAst])) { continue }
    if ($contracts.ContainsKey($id)) { continue }
    $contracts[$id] = [pscustomobject]@{ Reg = @(); Service = @(); Action = @() }
    $script:CurrentTweakId = $id
    Walk-Statements $applyAst.ScriptBlock.EndBlock.Statements @{} $contracts
    # Exact legacy targets remain accepted for signed journals from earlier releases.
    $legacy=Get-HashtableValue $h 'LegacyRegistry'
    if($legacy){
        if($legacy -isnot [System.Management.Automation.Language.HashtableAst]){ throw "Invalid legacy registry declaration: $id" }
        $legacyPath=Resolve-ExprPattern (Get-HashtableValue $legacy 'Path') @{}
        $legacyName=Resolve-ExprPattern (Get-HashtableValue $legacy 'Name') @{}
        $legacyType=Resolve-ExprPattern (Get-HashtableValue $legacy 'Type') @{}
        if(-not $legacyPath -or -not $legacyName -or -not $legacyType){ throw "Incomplete legacy registry declaration: $id" }
        Add-RegContract $contracts $id $legacyPath $legacyName $legacyType
    }
}

# Ids de utilidades de la UI que no viven en el catalogo visible.
$contracts['util-dns-benchmark'] = [pscustomobject]@{ Reg = @(); Service = @(); Action = @('dns.set-servers') }
$contracts['util-network-rescue'] = [pscustomobject]@{ Reg = @(); Service = @(); Action = @('net.winsock-reset') }

$contracts['util-game-session'] = [pscustomobject]@{ Reg=@(); Service=@(); Action=@('session.priority','session.power') }

$contracts['util-game-config']=[pscustomobject]@{Reg=@();Service=@();Action=@('game.config')}

# Orden determinista
$ordered = [ordered]@{}
foreach ($id in ($contracts.Keys | Sort-Object)) {
    $c = $contracts[$id]
    $ordered[$id] = [ordered]@{
        Reg     = @($c.Reg | Sort-Object Path, Name)
        Service = @($c.Service | Sort-Object -Unique)
        Action  = @($c.Action | Sort-Object -Unique)
    }
}
$out = [ordered]@{ Version = 1; Tweaks = $ordered }
$json = $out | ConvertTo-Json -Depth 8
[System.IO.File]::WriteAllText($OutPath, $json, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Contracts: $($ordered.Count) tweaks -> $OutPath" -ForegroundColor Green
$empty = @($ordered.Keys | Where-Object { $ordered[$_].Reg.Count -eq 0 -and $ordered[$_].Service.Count -eq 0 -and $ordered[$_].Action.Count -eq 0 })
if ($empty.Count -gt 0) { Write-Host "Tweaks sin contrato de mutacion (solo log): $($empty -join ', ')" -ForegroundColor Yellow }
