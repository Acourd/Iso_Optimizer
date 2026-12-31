# ISOMETRY AETHER — Deep Clean Module (declarative JSON rules, safe reparse guards)
# Clean-room design inspired by declarative cleaner definitions (zero GPL code/rules).

function Test-DeepCleanReparsePath {
    param([Parameter(Mandatory)][string]$Path)
    if (Get-Command Test-CleanerReparsePath -ErrorAction SilentlyContinue) {
        return (Test-CleanerReparsePath $Path)
    }
    try {
        $current = [IO.Path]::GetFullPath($Path)
        while ($current) {
            if (Test-Path -LiteralPath $current) {
                $item = Get-Item -LiteralPath $current -Force -ErrorAction Stop
                if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { return $true }
            }
            $parent = [IO.Path]::GetDirectoryName($current)
            if ($parent -eq $current) { break }
            $current = $parent
        }
    } catch { return $true }
    return $false
}

function Get-ChromiumCachePaths {
    param([Parameter(Mandatory)][string]$UserDataDir)
    $results = @()
    try {
        if (-not (Test-Path -LiteralPath $UserDataDir -PathType Container -ErrorAction Stop)) { return $results }
    } catch { return $results }
    if (Test-DeepCleanReparsePath $UserDataDir) { return $results }
    $profiles = @(Get-ChildItem -LiteralPath $UserDataDir -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object {
            -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
            ($_.Name -eq 'Default' -or $_.Name -match '^Profile \d+$' -or $_.Name -eq 'Guest Profile')
        })
    foreach ($p in $profiles) {
        foreach ($sub in @('Cache\Cache_Data', 'Code Cache\js', 'GPUCache')) {
            $cand = Join-Path $p.FullName $sub
            try { if (Test-Path -LiteralPath $cand -PathType Container -ErrorAction Stop) { $results += $cand } } catch {}
        }
    }
    return $results
}

function Get-FirefoxCachePaths {
    param([string]$BaseDir = '')
    $base = if ($BaseDir) { $BaseDir } else { Join-Path $env:LOCALAPPDATA 'Mozilla\Firefox\Profiles' }
    $results = @()
    try {
        if (-not (Test-Path -LiteralPath $base -PathType Container -ErrorAction Stop)) { return $results }
    } catch { return $results }
    if (Test-DeepCleanReparsePath $base) { return $results }
    $profiles = @(Get-ChildItem -LiteralPath $base -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) })
    foreach ($p in $profiles) {
        $cand = Join-Path $p.FullName 'cache2'
        try { if (Test-Path -LiteralPath $cand -PathType Container -ErrorAction Stop) { $results += $cand } } catch {}
    }
    return $results
}

function Expand-CleanerEnvPath {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return '' }
    return [Environment]::ExpandEnvironmentVariables($Raw)
}

function Get-DeepCleanRules {
    $rulesPath = Join-Path $PSScriptRoot 'CleanerRules.json'
    if (Test-Path -LiteralPath $rulesPath -PathType Leaf) {
        try {
            $parsed = Get-Content -LiteralPath $rulesPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($parsed -is [System.Array] -and $parsed.Count -gt 0) { return $parsed }
            if ($null -ne $parsed) { return @($parsed) }
        } catch {}
    }
    return @(
        [pscustomobject]@{ id = 'win-temp'; group = 'system'; name = 'Archivos temporales de Windows'; nameEn = 'Windows temporary files'; risk = 'Safe'; defaultChecked = $true; readOnly = $false; paths = @('%TEMP%', '%WINDIR%\Temp') },
        [pscustomobject]@{ id = 'win-recycle'; group = 'system'; name = 'Papelera de reciclaje'; nameEn = 'Recycle Bin'; risk = 'Low'; defaultChecked = $false; readOnly = $false; special = 'recycle' },
        [pscustomobject]@{ id = 'win-old-detect'; group = 'system'; name = 'Instalación previa (Windows.old)'; nameEn = 'Previous Windows install (Windows.old)'; risk = 'Info'; defaultChecked = $false; readOnly = $true; special = 'win-old' }
    )
}

function Get-DeepCleanCatalog {
    $out = New-Object System.Collections.ArrayList
    foreach ($r in @(Get-DeepCleanRules)) {
        [void]$out.Add([pscustomobject]@{
            Id = [string]$r.id
            Group = [string]$r.group
            Name = [string]$r.name
            NameEn = [string]$r.nameEn
            Risk = [string]$r.risk
            DefaultChecked = [bool]$r.defaultChecked
            ReadOnly = [bool]$r.readOnly
        })
    }
    return $out.ToArray()
}

function Get-DeepCleanPathMap {
    param([hashtable]$PathOverrides = @{})
    $winDir = if ($env:WINDIR) { $env:WINDIR } else { 'C:\Windows' }
    $map = @{}
    foreach ($r in @(Get-DeepCleanRules)) {
        $id = [string]$r.id
        if ($r.PSObject.Properties['special'] -and $r.special -eq 'win-old') {
            $map[$id] = @((Join-Path ([IO.Path]::GetPathRoot($winDir)) 'Windows.old'))
            continue
        }
        if ($r.PSObject.Properties['chromiumRoot'] -and $r.chromiumRoot) {
            $map[$id] = @(Get-ChromiumCachePaths (Expand-CleanerEnvPath ([string]$r.chromiumRoot)))
            continue
        }
        if ($r.PSObject.Properties['firefoxRoot'] -and $r.firefoxRoot) {
            $map[$id] = @(Get-FirefoxCachePaths (Expand-CleanerEnvPath ([string]$r.firefoxRoot)))
            continue
        }
        $expanded = @()
        if ($r.PSObject.Properties['paths'] -and $r.paths) {
            foreach ($p in @($r.paths)) {
                $ep = Expand-CleanerEnvPath ([string]$p)
                if (-not [string]::IsNullOrWhiteSpace($ep)) { $expanded += $ep }
            }
        }
        $map[$id] = $expanded
    }
    foreach ($k in @($PathOverrides.Keys)) {
        $map[$k] = @($PathOverrides[$k])
    }
    return $map
}

function Get-DeepCleanCategoryFiles {
    param(
        [Parameter(Mandatory)][string]$CategoryId,
        [AllowEmptyCollection()][AllowNull()][object[]]$Paths = @(),
        [int]$MinAgeHours = 24,
        $Rule = $null
    )
    $files = New-Object System.Collections.ArrayList
    $seen = @{}
    $cutoff = (Get-Date).AddHours(-1 * [Math]::Max(0, $MinAgeHours))
    $appRoot = if ($script:Root) { [IO.Path]::GetFullPath($script:Root).TrimEnd('\') } else { $null }
    $patterns = if ($Rule -and $Rule.PSObject.Properties['filePatterns'] -and $Rule.filePatterns) { @($Rule.filePatterns) } else { @() }
    $exts = if ($Rule -and $Rule.PSObject.Properties['extensions'] -and $Rule.extensions) { @($Rule.extensions) } else { @() }

    foreach ($rawPath in @($Paths)) {
        if ([string]::IsNullOrWhiteSpace($rawPath)) { continue }
        try {
            if (-not (Test-Path -LiteralPath $rawPath -ErrorAction Stop)) { continue }
        } catch { continue }
        $fullRaw = [IO.Path]::GetFullPath($rawPath).TrimEnd('\')
        $rootDrive = [IO.Path]::GetPathRoot($fullRaw).TrimEnd('\')
        if ($fullRaw.Equals($rootDrive, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Blocked unsafe root cleanup path: $fullRaw"
        }
        if (Test-DeepCleanReparsePath $fullRaw) { continue }

        $item = Get-Item -LiteralPath $fullRaw -Force -ErrorAction SilentlyContinue
        if (-not $item) { continue }
        if (-not $item.PSIsContainer) {
            if ($item.LastWriteTime -le $cutoff -and -not $seen.ContainsKey($item.FullName)) {
                $seen[$item.FullName] = $true
                [void]$files.Add($item)
            }
            continue
        }

        $stack = New-Object 'System.Collections.Generic.Stack[string]'
        $stack.Push($fullRaw)
        while ($stack.Count -gt 0) {
            $dir = $stack.Pop()
            $entries = $null
            try { $entries = ([IO.DirectoryInfo]::new($dir)).EnumerateFileSystemInfos() } catch { continue }
            foreach ($entry in $entries) {
                if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                $full = $entry.FullName
                if ($appRoot -and ($full.Equals($appRoot, [StringComparison]::OrdinalIgnoreCase) -or $full.StartsWith($appRoot + '\', [StringComparison]::OrdinalIgnoreCase))) { continue }
                if ($entry -is [IO.DirectoryInfo]) { $stack.Push($full); continue }
                if ($patterns.Count -gt 0) {
                    $hit = $false
                    foreach ($pat in $patterns) { if ($entry.Name -like $pat) { $hit = $true; break } }
                    if (-not $hit) { continue }
                }
                if ($exts.Count -gt 0 -and $entry.Extension -notin $exts) { continue }
                if ($entry.LastWriteTime -gt $cutoff) { continue }
                if ($seen.ContainsKey($full)) { continue }
                $seen[$full] = $true
                [void]$files.Add($entry)
            }
        }
    }
    return $files.ToArray()
}

function Get-DeepCleanAnalysis {
    param(
        [string[]]$Categories = @(),
        [int]$MinAgeHours = 24,
        [hashtable]$PathOverrides = @{}
    )
    $rules = @(Get-DeepCleanRules)
    $selectedIds = if ($Categories -and $Categories.Count -gt 0) { @($Categories | Select-Object -Unique) } else { @($rules | ForEach-Object { [string]$_.id }) }
    $pathMap = Get-DeepCleanPathMap -PathOverrides $PathOverrides
    $items = New-Object System.Collections.ArrayList
    [long]$totalBytes = 0
    [int]$totalFiles = 0

    foreach ($r in $rules) {
        $catId = [string]$r.id
        if ($catId -notin $selectedIds) { continue }
        if ($catId -eq 'win-recycle') {
            [long]$rbBytes = 0; [int]$rbCount = 0
            try {
                $shell = New-Object -ComObject Shell.Application
                $rb = $shell.Namespace(10)
                if ($rb) {
                    foreach ($it in @($rb.Items())) {
                        $rbCount++
                        try { $rbBytes += [long]$it.Size } catch {}
                    }
                }
            } catch {}
            $totalBytes += $rbBytes; $totalFiles += $rbCount
            [void]$items.Add([pscustomobject]@{
                Id = $catId; Group = [string]$r.group; Name = [string]$r.name; NameEn = [string]$r.nameEn
                Risk = [string]$r.risk; DefaultChecked = [bool]$r.defaultChecked; ReadOnly = [bool]$r.readOnly
                Bytes = $rbBytes; FileCount = $rbCount; Note = 'Nota: ignora filtro de 24 h'
            })
            continue
        }
        $paths = @($pathMap[$catId])
        if ($catId -eq 'win-old-detect') {
            $oldPath = $paths | Select-Object -First 1
            $exists = ($oldPath -and (Test-Path -LiteralPath $oldPath -PathType Container))
            [void]$items.Add([pscustomobject]@{
                Id = $catId; Group = [string]$r.group; Name = [string]$r.name; NameEn = [string]$r.nameEn
                Risk = [string]$r.risk; DefaultChecked = $false; ReadOnly = $true
                Bytes = [long]0; FileCount = $(if ($exists) { 1 } else { 0 })
                Note = $(if ($exists) { 'Detected. Clean safely via Windows Storage Sense.' } else { 'Not present.' })
            })
            continue
        }
        $matched = @(Get-DeepCleanCategoryFiles -CategoryId $catId -Paths $paths -MinAgeHours $MinAgeHours -Rule $r)
        [long]$catBytes = 0
        foreach ($f in $matched) { try { $catBytes += [long]$f.Length } catch {} }
        $totalBytes += $catBytes; $totalFiles += $matched.Count
        [void]$items.Add([pscustomobject]@{
            Id = $catId; Group = [string]$r.group; Name = [string]$r.name; NameEn = [string]$r.nameEn
            Risk = [string]$r.risk; DefaultChecked = [bool]$r.defaultChecked; ReadOnly = [bool]$r.readOnly
            Bytes = $catBytes; FileCount = $matched.Count; Note = ''
        })
    }

    return [pscustomobject]@{
        Ok = $true
        MinAgeHours = $MinAgeHours
        TotalBytes = $totalBytes
        TotalFiles = $totalFiles
        Categories = @($items.ToArray())
    }
}

function Invoke-DeepClean {
    param(
        [Parameter(Mandatory)][string[]]$Categories,
        [int]$MinAgeHours = 24,
        [hashtable]$PathOverrides = @{},
        [switch]$WhatIf
    )
    $rules = @(Get-DeepCleanRules)
    $ruleById = @{}
    foreach ($r in $rules) { $ruleById[[string]$r.id] = $r }
    $validIds = @($rules | Where-Object { -not $_.readOnly } | ForEach-Object { [string]$_.id })
    $pathMap = Get-DeepCleanPathMap -PathOverrides $PathOverrides
    $deleted = 0; $failed = 0; $skipped = 0; $inUse = 0; [long]$freedBytes = 0
    $details = New-Object System.Collections.ArrayList

    foreach ($catId in @($Categories | Select-Object -Unique)) {
        if ($catId -notin $validIds) {
            $skipped++
            [void]$details.Add([pscustomobject]@{ Id = $catId; Deleted = 0; Failed = 0; Bytes = [long]0; Skipped = $true; Note = 'Read-only or unknown category' })
            continue
        }
        if ($catId -eq 'win-recycle') {
            if ($WhatIf) {
                [void]$details.Add([pscustomobject]@{ Id = $catId; Deleted = 0; Failed = 0; Bytes = [long]0; Skipped = $false; Note = 'WhatIf' })
                continue
            }
            try {
                Clear-RecycleBin -Force -ErrorAction Stop
                $deleted++
                [void]$details.Add([pscustomobject]@{ Id = $catId; Deleted = 1; Failed = 0; Bytes = [long]0; Skipped = $false; Note = 'Recycle Bin cleared' })
            } catch {
                $failed++
                [void]$details.Add([pscustomobject]@{ Id = $catId; Deleted = 0; Failed = 1; Bytes = [long]0; Skipped = $false; Note = $_.Exception.Message })
            }
            continue
        }
        $catDel = 0; $catFail = 0; $catInUse = 0; [long]$catBytes = 0
        $safeDirs = @{}
        $files = @(Get-DeepCleanCategoryFiles -CategoryId $catId -Paths @($pathMap[$catId]) -MinAgeHours $MinAgeHours -Rule $ruleById[$catId])
        foreach ($f in $files) {
            if ($WhatIf) {
                $catDel++; $deleted++; $catBytes += [long]$f.Length; $freedBytes += [long]$f.Length
                continue
            }
            try {
                $fullPath = $f.FullName
                $parentDir = [IO.Path]::GetDirectoryName($fullPath)
                if ($parentDir -and -not $safeDirs.ContainsKey($parentDir)) {
                    $safeDirs[$parentDir] = (-not (Test-DeepCleanReparsePath $parentDir))
                }
                if (($parentDir -and -not $safeDirs[$parentDir]) -or (([IO.File]::GetAttributes($fullPath)) -band [IO.FileAttributes]::ReparsePoint)) {
                    $skipped++; continue
                }
                $len = [long]$f.Length
                [IO.File]::Delete($fullPath)
                $catDel++; $deleted++; $catBytes += $len; $freedBytes += $len
            } catch [System.IO.IOException], [System.UnauthorizedAccessException] {
                $catInUse++; $inUse++
            } catch { $catFail++; $failed++ }
        }
        [void]$details.Add([pscustomobject]@{ Id = $catId; Deleted = $catDel; Failed = $catFail; InUse = $catInUse; Bytes = $catBytes; Skipped = $false; Note = $(if ($catInUse -gt 0) { "$catInUse en uso (omitidos)" } else { '' }) })
    }

    return [pscustomobject]@{
        Ok = ($failed -eq 0)
        WhatIf = [bool]$WhatIf
        Deleted = $deleted
        Failed = $failed
        Skipped = $skipped
        InUse = $inUse
        FreedBytes = $freedBytes
        Details = @($details.ToArray())
    }
}
