# ISOMETRY AETHER — Deep Clean Module (on-demand, safe reparse guards)
# Clean ASCII/UTF-8 compatible with Windows PowerShell 5.1.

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
    } catch {
        return $true
    }
    return $false
}

function Get-ChromiumCachePaths {
    param([Parameter(Mandatory)][string]$UserDataDir)
    $results = @()
    if (-not (Test-Path -LiteralPath $UserDataDir -PathType Container)) { return $results }
    if (Test-DeepCleanReparsePath $UserDataDir) { return $results }
    $profiles = @(Get-ChildItem -LiteralPath $UserDataDir -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object {
            -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
            ($_.Name -eq 'Default' -or $_.Name -match '^Profile \d+$' -or $_.Name -eq 'Guest Profile')
        })
    foreach ($p in $profiles) {
        foreach ($sub in @('Cache\Cache_Data', 'Code Cache\js', 'GPUCache')) {
            $cand = Join-Path $p.FullName $sub
            if (Test-Path -LiteralPath $cand -PathType Container) { $results += $cand }
        }
    }
    return $results
}

function Get-FirefoxCachePaths {
    $base = Join-Path $env:LOCALAPPDATA 'Mozilla\Firefox\Profiles'
    $results = @()
    if (-not (Test-Path -LiteralPath $base -PathType Container)) { return $results }
    if (Test-DeepCleanReparsePath $base) { return $results }
    $profiles = @(Get-ChildItem -LiteralPath $base -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) })
    foreach ($p in $profiles) {
        $cand = Join-Path $p.FullName 'cache2'
        if (Test-Path -LiteralPath $cand -PathType Container) { $results += $cand }
    }
    return $results
}

function Get-DeepCleanCatalog {
    return @(
        [pscustomobject]@{ Id = 'win-temp'; Group = 'system'; Name = 'Archivos temporales de Windows'; NameEn = 'Windows temporary files'; Risk = 'Safe'; DefaultChecked = $true; ReadOnly = $false },
        [pscustomobject]@{ Id = 'win-update-cache'; Group = 'system'; Name = 'Cache de Windows Update'; NameEn = 'Windows Update cache'; Risk = 'Safe'; DefaultChecked = $true; ReadOnly = $false },
        [pscustomobject]@{ Id = 'win-prefetch'; Group = 'system'; Name = 'Cache Prefetch'; NameEn = 'Prefetch cache'; Risk = 'Safe'; DefaultChecked = $false; ReadOnly = $false },
        [pscustomobject]@{ Id = 'win-thumbnails'; Group = 'system'; Name = 'Cache de miniaturas'; NameEn = 'Thumbnail cache'; Risk = 'Safe'; DefaultChecked = $true; ReadOnly = $false },
        [pscustomobject]@{ Id = 'win-dumps'; Group = 'system'; Name = 'Volcados de errores (Crash Dumps)'; NameEn = 'Error crash dumps'; Risk = 'Safe'; DefaultChecked = $true; ReadOnly = $false },
        [pscustomobject]@{ Id = 'win-logs'; Group = 'system'; Name = 'Registros antiguos de Windows'; NameEn = 'Old Windows logs'; Risk = 'Safe'; DefaultChecked = $true; ReadOnly = $false },
        [pscustomobject]@{ Id = 'win-delivery-opt'; Group = 'system'; Name = 'Cache de optimizacion de entrega'; NameEn = 'Delivery Optimization cache'; Risk = 'Safe'; DefaultChecked = $false; ReadOnly = $false },
        [pscustomobject]@{ Id = 'chrome-cache'; Group = 'browser'; Name = 'Cache de Google Chrome'; NameEn = 'Google Chrome cache'; Risk = 'Safe'; DefaultChecked = $true; ReadOnly = $false },
        [pscustomobject]@{ Id = 'edge-cache'; Group = 'browser'; Name = 'Cache de Microsoft Edge'; NameEn = 'Microsoft Edge cache'; Risk = 'Safe'; DefaultChecked = $true; ReadOnly = $false },
        [pscustomobject]@{ Id = 'brave-cache'; Group = 'browser'; Name = 'Cache de Brave'; NameEn = 'Brave cache'; Risk = 'Safe'; DefaultChecked = $true; ReadOnly = $false },
        [pscustomobject]@{ Id = 'firefox-cache'; Group = 'browser'; Name = 'Cache de Mozilla Firefox'; NameEn = 'Mozilla Firefox cache'; Risk = 'Safe'; DefaultChecked = $true; ReadOnly = $false },
        [pscustomobject]@{ Id = 'win-recycle'; Group = 'system'; Name = 'Papelera de reciclaje'; NameEn = 'Recycle Bin'; Risk = 'Low'; DefaultChecked = $false; ReadOnly = $false },
        [pscustomobject]@{ Id = 'win-old-detect'; Group = 'system'; Name = 'Instalacion previa (Windows.old)'; NameEn = 'Previous Windows install (Windows.old)'; Risk = 'Info'; DefaultChecked = $false; ReadOnly = $true }
    )
}

function Get-DeepCleanPathMap {
    param([hashtable]$PathOverrides = @{})
    $winDir = $env:WINDIR
    if (-not $winDir) { $winDir = 'C:\Windows' }
    $localApp = $env:LOCALAPPDATA
    $map = @{
        'win-temp' = @($env:TEMP, (Join-Path $winDir 'Temp'))
        'win-update-cache' = @((Join-Path $winDir 'SoftwareDistribution\Download'))
        'win-prefetch' = @((Join-Path $winDir 'Prefetch'))
        'win-thumbnails' = @(if ($localApp) { Join-Path $localApp 'Microsoft\Windows\Explorer' })
        'win-dumps' = @(
            (Join-Path $winDir 'Minidump'),
            (Join-Path $winDir 'MEMORY.DMP'),
            $(if ($localApp) { Join-Path $localApp 'CrashDumps' })
        )
        'win-logs' = @(
            (Join-Path $winDir 'Logs\CBS'),
            (Join-Path $winDir 'Logs\DISM')
        )
        'win-delivery-opt' = @((Join-Path $winDir 'ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache'))
        'chrome-cache' = @(if ($localApp) { Get-ChromiumCachePaths (Join-Path $localApp 'Google\Chrome\User Data') })
        'edge-cache' = @(if ($localApp) { Get-ChromiumCachePaths (Join-Path $localApp 'Microsoft\Edge\User Data') })
        'brave-cache' = @(if ($localApp) { Get-ChromiumCachePaths (Join-Path $localApp 'BraveSoftware\Brave-Browser\User Data') })
        'firefox-cache' = @(if ($localApp) { Get-FirefoxCachePaths })
        'win-old-detect' = @((Join-Path ([IO.Path]::GetPathRoot($winDir)) 'Windows.old'))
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
        [int]$MinAgeHours = 24
    )
    $files = New-Object System.Collections.ArrayList
    $seen = @{}
    $cutoff = (Get-Date).AddHours(-1 * [Math]::Max(0, $MinAgeHours))
    $appRoot = if ($script:Root) { [IO.Path]::GetFullPath($script:Root).TrimEnd('\') } else { $null }

    foreach ($rawPath in @($Paths)) {
        if ([string]::IsNullOrWhiteSpace($rawPath)) { continue }
        try {
            if (-not (Test-Path -LiteralPath $rawPath -ErrorAction Stop)) { continue }
        } catch {
            continue
        }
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
            foreach ($entry in @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)) {
                if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                $full = $entry.FullName
                if ($appRoot -and ($full.Equals($appRoot, [StringComparison]::OrdinalIgnoreCase) -or $full.StartsWith($appRoot + '\', [StringComparison]::OrdinalIgnoreCase))) {
                    continue
                }
                if ($entry.PSIsContainer) {
                    $stack.Push($full)
                    continue
                }
                if ($CategoryId -eq 'win-thumbnails' -and $entry.Name -notlike 'thumbcache_*.db' -and $entry.Name -notlike 'iconcache_*.db') {
                    continue
                }
                if ($CategoryId -eq 'win-logs' -and $entry.Extension -notin @('.log', '.cab', '.txt')) {
                    continue
                }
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
    $catalog = Get-DeepCleanCatalog
    $selectedIds = if ($Categories -and $Categories.Count -gt 0) { @($Categories | Select-Object -Unique) } else { @($catalog | ForEach-Object { $_.Id }) }
    $pathMap = Get-DeepCleanPathMap -PathOverrides $PathOverrides
    $items = New-Object System.Collections.ArrayList
    [long]$totalBytes = 0
    [int]$totalFiles = 0

    foreach ($cat in $catalog) {
        if ($cat.Id -notin $selectedIds) { continue }
        if ($cat.Id -eq 'win-recycle') {
            [long]$rbBytes = 0
            [int]$rbCount = 0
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
            $totalBytes += $rbBytes
            $totalFiles += $rbCount
            [void]$items.Add([pscustomobject]@{
                Id = $cat.Id
                Group = $cat.Group
                Name = $cat.Name
                NameEn = $cat.NameEn
                Risk = $cat.Risk
                DefaultChecked = $cat.DefaultChecked
                ReadOnly = $cat.ReadOnly
                Bytes = $rbBytes
                FileCount = $rbCount
                Note = ''
            })
            continue
        }
        $paths = @($pathMap[$cat.Id])
        if ($cat.Id -eq 'win-old-detect') {
            $oldPath = $paths | Select-Object -First 1
            $exists = ($oldPath -and (Test-Path -LiteralPath $oldPath -PathType Container))
            [void]$items.Add([pscustomobject]@{
                Id = $cat.Id
                Group = $cat.Group
                Name = $cat.Name
                NameEn = $cat.NameEn
                Risk = $cat.Risk
                DefaultChecked = $false
                ReadOnly = $true
                Bytes = [long]0
                FileCount = $(if ($exists) { 1 } else { 0 })
                Note = $(if ($exists) { 'Detected. Clean safely via Windows Storage Sense.' } else { 'Not present.' })
            })
            continue
        }
        $matched = @(Get-DeepCleanCategoryFiles -CategoryId $cat.Id -Paths $paths -MinAgeHours $MinAgeHours)
        [long]$catBytes = 0
        foreach ($f in $matched) { try { $catBytes += [long]$f.Length } catch {} }
        $totalBytes += $catBytes
        $totalFiles += $matched.Count
        [void]$items.Add([pscustomobject]@{
            Id = $cat.Id
            Group = $cat.Group
            Name = $cat.Name
            NameEn = $cat.NameEn
            Risk = $cat.Risk
            DefaultChecked = $cat.DefaultChecked
            ReadOnly = $cat.ReadOnly
            Bytes = $catBytes
            FileCount = $matched.Count
            Note = ''
        })
    }

    return [pscustomobject]@{
        Ok = $true
        MinAgeHours = $MinAgeHours
        TotalBytes = $totalBytes
        TotalFiles = $totalFiles
        Categories = @($items)
    }
}

function Invoke-DeepClean {
    param(
        [Parameter(Mandatory)][string[]]$Categories,
        [int]$MinAgeHours = 24,
        [hashtable]$PathOverrides = @{},
        [switch]$WhatIf
    )
    $catalog = Get-DeepCleanCatalog
    $validIds = @($catalog | Where-Object { -not $_.ReadOnly } | ForEach-Object { $_.Id })
    $pathMap = Get-DeepCleanPathMap -PathOverrides $PathOverrides
    $deleted = 0
    $failed = 0
    $skipped = 0
    [long]$freedBytes = 0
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
        $catDel = 0; $catFail = 0; [long]$catBytes = 0
        $files = @(Get-DeepCleanCategoryFiles -CategoryId $catId -Paths @($pathMap[$catId]) -MinAgeHours $MinAgeHours)
        foreach ($f in $files) {
            if ($WhatIf) {
                $catDel++; $deleted++; $catBytes += [long]$f.Length; $freedBytes += [long]$f.Length
                continue
            }
            try {
                if (Test-DeepCleanReparsePath $f.FullName) {
                    $skipped++
                    continue
                }
                $len = [long]$f.Length
                Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
                if (Test-Path -LiteralPath $f.FullName) {
                    throw 'File still exists after removal'
                }
                $catDel++; $deleted++; $catBytes += $len; $freedBytes += $len
            } catch {
                $catFail++; $failed++
            }
        }
        [void]$details.Add([pscustomobject]@{ Id = $catId; Deleted = $catDel; Failed = $catFail; Bytes = $catBytes; Skipped = $false; Note = '' })
    }

    return [pscustomobject]@{
        Ok = ($failed -eq 0)
        WhatIf = [bool]$WhatIf
        Deleted = $deleted
        Failed = $failed
        Skipped = $skipped
        FreedBytes = $freedBytes
        Details = @($details)
    }
}
