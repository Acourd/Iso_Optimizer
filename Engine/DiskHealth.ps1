# ISOMETRY AETHER — Disk Health & System Maintenance Module

function Get-DiskHealthSummary {
    $volumes = New-Object System.Collections.ArrayList
    $physical = @()
    $physErr = ''
    $volErr = ''
    try {
        $physical = @(Get-PhysicalDisk -ErrorAction Stop | ForEach-Object {
            $tempC = $null
            $wear = $null
            $poh = $null
            $readErr = $null
            $writeErr = $null
            try {
                $rc = $_ | Get-StorageReliabilityCounter -ErrorAction Stop
                if ($null -ne $rc.Temperature) { $tempC = [int]$rc.Temperature }
                if ($null -ne $rc.Wear) { $wear = [int]$rc.Wear }
                if ($null -ne $rc.PowerOnHours) { $poh = [int]$rc.PowerOnHours }
                if ($null -ne $rc.ReadErrorsTotal) { $readErr = [long]$rc.ReadErrorsTotal }
                if ($null -ne $rc.WriteErrorsTotal) { $writeErr = [long]$rc.WriteErrorsTotal }
            } catch {}
            [pscustomobject]@{
                FriendlyName = [string]$_.FriendlyName
                MediaType = [string]$_.MediaType
                BusType = [string]$_.BusType
                HealthStatus = [string]$_.HealthStatus
                OperationalStatus = [string]$_.OperationalStatus
                SizeGB = [Math]::Round(([double]$_.Size / 1GB), 1)
                TemperatureC = $tempC
                WearPercent = $wear
                PowerOnHours = $poh
                ReadErrors = $readErr
                WriteErrors = $writeErr
            }
        })
    } catch { $physErr = $_.Exception.Message }

    try {
        $drives = @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop)
        foreach ($d in $drives) {
            $size = [double]$d.Size
            $free = [double]$d.FreeSpace
            $usedPct = if ($size -gt 0) { [Math]::Round((($size - $free) / $size) * 100.0, 1) } else { 0 }
            [void]$volumes.Add([pscustomobject]@{
                Drive = [string]$d.DeviceID
                Label = [string]$d.VolumeName
                FileSystem = [string]$d.FileSystem
                TotalGB = [Math]::Round(($size / 1GB), 1)
                FreeGB = [Math]::Round(($free / 1GB), 1)
                UsedPercent = $usedPct
                LowSpace = ($size -gt 0 -and ($free / $size) -lt 0.15)
            })
        }
    } catch { $volErr = $_.Exception.Message }

    $unhealthyCount = @($physical | Where-Object { $_.HealthStatus -and $_.HealthStatus -ne 'Healthy' }).Count
    $lowSpaceCount = @($volumes | Where-Object { $_.LowSpace }).Count
    $hasData = ($physical.Count -gt 0 -or $volumes.Count -gt 0)
    return [pscustomobject]@{
        Ok = $hasData
        PhysicalDisksError = $physErr
        VolumesError = $volErr
        PhysicalDisks = @($physical)
        Volumes = @($volumes.ToArray())
        UnhealthyCount = $unhealthyCount
        LowSpaceCount = $lowSpaceCount
    }
}

function Find-LargeFiles {
    param(
        [Parameter(Mandatory)][string]$Path,
        [int]$MinSizeMB = 100,
        [int]$Limit = 30,
        [int]$MaxFiles = 15000
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        return [pscustomobject]@{ Ok = $false; Error = "Folder not found: $Path"; Files = @() }
    }
    $rootItem = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        return [pscustomobject]@{ Ok = $false; Error = "Blocked symlink/reparse root path: $Path"; Files = @() }
    }
    $minBytes = [long]$MinSizeMB * 1MB
    $found = New-Object System.Collections.ArrayList
    $stack = New-Object 'System.Collections.Generic.Stack[string]'
    $stack.Push([IO.Path]::GetFullPath($Path))
    $scanned = 0

    while ($stack.Count -gt 0 -and $scanned -lt $MaxFiles) {
        $dir = $stack.Pop()
        $entries = $null
        try { $entries = ([IO.DirectoryInfo]::new($dir)).EnumerateFileSystemInfos() } catch { continue }
        foreach ($e in $entries) {
            if ($scanned -ge $MaxFiles) { break }
            if ($e.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($e -is [IO.DirectoryInfo]) { $stack.Push($e.FullName); continue }
            $scanned++
            if ($e.Length -ge $minBytes) {
                [void]$found.Add([pscustomobject]@{
                    Path = $e.FullName
                    Name = $e.Name
                    SizeBytes = [long]$e.Length
                    SizeMB = [Math]::Round(($e.Length / 1MB), 1)
                    LastModified = $e.LastWriteTime.ToString('yyyy-MM-dd')
                })
            }
        }
    }

    $top = @($found | Sort-Object SizeBytes -Descending | Select-Object -First ([Math]::Max(1, $Limit)))
    return [pscustomobject]@{
        Ok = $true
        ScannedPath = $Path
        MinSizeMB = $MinSizeMB
        Count = $top.Count
        Files = $top
    }
}

function Find-DuplicateFiles {
    param(
        [Parameter(Mandatory)][string]$Path,
        [int]$MinSizeKB = 64,
        [int]$MaxFiles = 5000
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        return [pscustomobject]@{ Ok = $false; Error = "Folder not found: $Path"; Groups = @(); ReclaimableBytes = [long]0 }
    }
    $dupRootItem = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($dupRootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        return [pscustomobject]@{ Ok = $false; Error = "Blocked symlink/reparse root path: $Path"; Groups = @(); ReclaimableBytes = [long]0 }
    }
    $minBytes = [long]$MinSizeKB * 1KB
    $bySize = @{}
    $scanned = 0
    $stack = New-Object 'System.Collections.Generic.Stack[string]'
    $stack.Push([IO.Path]::GetFullPath($Path))

    while ($stack.Count -gt 0 -and $scanned -lt $MaxFiles) {
        $dir = $stack.Pop()
        $entries = $null
        try { $entries = ([IO.DirectoryInfo]::new($dir)).EnumerateFileSystemInfos() } catch { continue }
        foreach ($e in $entries) {
            if ($scanned -ge $MaxFiles) { break }
            if ($e.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($e -is [IO.DirectoryInfo]) { $stack.Push($e.FullName); continue }
            if ($e.Length -lt $minBytes) { continue }
            $scanned++
            $key = [string]$e.Length
            if (-not $bySize.ContainsKey($key)) {
                $bySize[$key] = New-Object System.Collections.ArrayList
            }
            [void]$bySize[$key].Add($e)
        }
    }

    $groups = New-Object System.Collections.ArrayList
    [long]$reclaimable = 0
    $skippedCount = 0
    $partialBuf = New-Object byte[] 65536
    foreach ($szKey in @($bySize.Keys)) {
        $candidates = $bySize[$szKey]
        if ($candidates.Count -lt 2) { continue }
        # Fast 64 KB header hash pre-filter before full SHA-256
        $byPartial = @{}
        foreach ($f in $candidates) {
            try {
                $fs = [IO.File]::OpenRead($f.FullName)
                try {
                    $read = $fs.Read($partialBuf, 0, $partialBuf.Length)
                    $sha = [System.Security.Cryptography.SHA256]::Create()
                    try {
                        $ph = [BitConverter]::ToString($sha.ComputeHash($partialBuf, 0, $read))
                    } finally {
                        $sha.Dispose()
                    }
                } finally {
                    $fs.Dispose()
                }
                if (-not $byPartial.ContainsKey($ph)) {
                    $byPartial[$ph] = New-Object System.Collections.ArrayList
                }
                [void]$byPartial[$ph].Add($f)
            } catch {
                $skippedCount++
            }
        }
        foreach ($pKey in @($byPartial.Keys)) {
            $sub = $byPartial[$pKey]
            if ($sub.Count -lt 2) { continue }
            $byHash = @{}
            foreach ($f in $sub) {
                try {
                    $h = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
                    if (-not $byHash.ContainsKey($h)) {
                        $byHash[$h] = New-Object System.Collections.ArrayList
                    }
                    [void]$byHash[$h].Add($f.FullName)
                } catch {
                    $skippedCount++
                }
            }
            foreach ($hKey in @($byHash.Keys)) {
                $paths = @($byHash[$hKey])
                if ($paths.Count -lt 2) { continue }
                $sz = [long]$szKey
                $wasted = $sz * ($paths.Count - 1)
                $reclaimable += $wasted
                [void]$groups.Add([pscustomobject]@{
                    Hash = $hKey.Substring(0, 12)
                    SizeBytes = $sz
                    SizeKB = [Math]::Round(($sz / 1KB), 1)
                    Count = $paths.Count
                    ReclaimableBytes = $wasted
                    Paths = $paths
                })
            }
        }
    }

    $sorted = @($groups | Sort-Object ReclaimableBytes -Descending)
    return [pscustomobject]@{
        Ok = $true
        ScannedPath = $Path
        FilesScanned = $scanned
        SkippedCount = $skippedCount
        Truncated = ($scanned -ge $MaxFiles)
        GroupCount = $sorted.Count
        ReclaimableBytes = $reclaimable
        Groups = $sorted
    }
}

function Invoke-VolumeTrim {
    param(
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z]$')][string]$DriveLetter,
        [switch]$WhatIf
    )
    if ($WhatIf) {
        return [pscustomobject]@{ Ok = $true; WhatIf = $true; DriveLetter = $DriveLetter.ToUpperInvariant(); Output = 'WhatIf: ReTrim scheduled.' }
    }
    try {
        $out = Optimize-Volume -DriveLetter $DriveLetter.ToUpperInvariant() -ReTrim -Verbose 4>&1 | Out-String
        return [pscustomobject]@{ Ok = $true; WhatIf = $false; DriveLetter = $DriveLetter.ToUpperInvariant(); Output = $out.Trim() }
    } catch {
        return [pscustomobject]@{ Ok = $false; WhatIf = $false; DriveLetter = $DriveLetter.ToUpperInvariant(); Output = $_.Exception.Message }
    }
}

function Invoke-SystemIntegrityCheck {
    param(
        [ValidateSet('CheckHealth', 'ScanHealth', 'RestoreHealth', 'SfcScan')][string]$Mode = 'CheckHealth'
    )
    try {
        if ($Mode -eq 'SfcScan') {
            $out = & sfc.exe /scannow 2>&1 | Out-String
            return [pscustomobject]@{ Ok = ($LASTEXITCODE -eq 0); Mode = $Mode; ExitCode = $LASTEXITCODE; Output = ($out.Trim() -replace "`0", '') }
        }
        $arg = switch ($Mode) {
            'CheckHealth' { '/CheckHealth' }
            'ScanHealth' { '/ScanHealth' }
            'RestoreHealth' { '/RestoreHealth' }
        }
        $out = & dism.exe /Online /Cleanup-Image $arg 2>&1 | Out-String
        return [pscustomobject]@{ Ok = ($LASTEXITCODE -eq 0); Mode = $Mode; ExitCode = $LASTEXITCODE; Output = $out.Trim() }
    } catch {
        return [pscustomobject]@{ Ok = $false; Mode = $Mode; ExitCode = -1; Output = $_.Exception.Message }
    }
}
