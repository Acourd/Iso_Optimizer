# ISOMETRY AETHER — Software Health, Updates (winget), Leftovers & Windows Update Repair
# 100% original clean-room implementation (no GPL/third-party code copied).

function Get-WingetOutdatedApps {
    $wg = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (-not $wg) {
        return [pscustomobject]@{ Ok = $false; Available = $false; Error = 'winget not installed'; Apps = @() }
    }
    try {
        $raw = & $wg.Source upgrade --accept-source-agreements --disable-interactivity 2>&1 | Out-String
        $code = $LASTEXITCODE
        # 0 = OK; -1978335212 (0x8A150014) = no applicable updates found
        if ($code -ne 0 -and $code -ne -1978335212) {
            return [pscustomobject]@{
                Ok = $false
                Available = $true
                ExitCode = $code
                Error = "winget exited with code $code"
                Apps = @()
            }
        }
        $lines = @($raw -split "`r?`n")
        $apps = New-Object System.Collections.ArrayList
        $headerFound = $false
        $sepSeen = $false
        foreach ($line in $lines) {
            if ($line -match '^-{10,}') {
                if ($headerFound) { $sepSeen = $true }
                continue
            }
            if (-not $headerFound -and $line -match 'Id\s+' -and $line -match 'Version') {
                $headerFound = $true
                continue
            }
            if (-not $sepSeen) { continue }
            $trimmed = $line.Trim()
            if ([string]::IsNullOrWhiteSpace($trimmed)) { continue }
            if ($trimmed -match 'upgrades? available|actualizaciones? disponibles?|The following packages') { break }
            # Match winget tabular columns (Name, Id, Version, Available, Source)
            if ($trimmed -match '^(.+?)\s{2,}([A-Za-z0-9][A-Za-z0-9\._\-]{2,})\s+(\S+)\s+(\S+)\s*(\S*)$') {
                [void]$apps.Add([pscustomobject]@{
                    Name = $matches[1].Trim()
                    Id = $matches[2].Trim()
                    CurrentVersion = $matches[3].Trim()
                    AvailableVersion = $matches[4].Trim()
                    Source = if ($matches[5]) { $matches[5].Trim() } else { 'winget' }
                })
            }
        }
        return [pscustomobject]@{
            Ok = $true
            Available = $true
            Count = $apps.Count
            Apps = @($apps.ToArray())
        }
    } catch {
        return [pscustomobject]@{ Ok = $false; Available = $true; Error = $_.Exception.Message; Apps = @() }
    }
}

function Update-WingetApp {
    param([Parameter(Mandatory)][string]$Id)
    if ($Id -notmatch '^[A-Za-z0-9][A-Za-z0-9\._\-]{1,120}$') {
        return [pscustomobject]@{ Ok = $false; Id = $Id; Error = 'Invalid winget package Id' }
    }
    $wg = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (-not $wg) {
        return [pscustomobject]@{ Ok = $false; Id = $Id; Error = 'winget not installed' }
    }
    try {
        $out = & $wg.Source upgrade --id $Id --exact --accept-source-agreements --accept-package-agreements --disable-interactivity 2>&1 | Out-String
        return [pscustomobject]@{
            Ok = ($LASTEXITCODE -eq 0)
            Id = $Id
            ExitCode = $LASTEXITCODE
            Output = $out.Trim()
        }
    } catch {
        return [pscustomobject]@{ Ok = $false; Id = $Id; ExitCode = -1; Output = $_.Exception.Message }
    }
}

function Get-InstalledAppsHealth {
    param(
        [string[]]$UninstallPaths = @(
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
            'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
            'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
        )
    )
    $apps = New-Object System.Collections.ArrayList
    $seen = @{}
    foreach ($rootKey in @($UninstallPaths)) {
        if (-not (Test-Path -LiteralPath $rootKey)) { continue }
        foreach ($sub in @(Get-ChildItem -LiteralPath $rootKey -ErrorAction SilentlyContinue)) {
            try {
                $props = Get-ItemProperty -LiteralPath $sub.PSPath -ErrorAction Stop
                $name = [string]$props.DisplayName
                if ([string]::IsNullOrWhiteSpace($name)) { continue }
                if ($props.SystemComponent -eq 1) { continue }
                $ver = [string]$props.DisplayVersion
                $pub = [string]$props.Publisher
                $loc = [string]$props.InstallLocation
                $key = ($name + '|' + $ver).ToLowerInvariant()
                if ($seen.ContainsKey($key)) { continue }
                $seen[$key] = $true
                $sizeMB = if ($props.EstimatedSize) { [Math]::Round(([double]$props.EstimatedSize / 1024.0), 1) } else { $null }
                $orphan = $false
                if (-not [string]::IsNullOrWhiteSpace($loc) -and $loc -match '^[A-Za-z]:\\') {
                    if (-not (Test-Path -LiteralPath $loc)) { $orphan = $true }
                }
                [void]$apps.Add([pscustomobject]@{
                    Name = $name
                    Version = $ver
                    Publisher = $pub
                    SizeMB = $sizeMB
                    InstallLocation = $loc
                    PossibleOrphan = $orphan
                })
            } catch {}
        }
    }
    $sorted = @($apps.ToArray() | Sort-Object @{ Expression = { -not $_.PossibleOrphan } }, Name)
    $orphans = @($sorted | Where-Object { $_.PossibleOrphan }).Count
    return [pscustomobject]@{
        Ok = $true
        TotalCount = $sorted.Count
        OrphanCount = $orphans
        Apps = $sorted
    }
}

function Restore-WindowsUpdateServices {
    param([string[]]$ServiceNames = @())
    $failedServices = New-Object System.Collections.ArrayList
    foreach ($svc in @($ServiceNames)) {
        try {
            Start-Service -Name $svc -ErrorAction Stop
            $post = Get-Service -Name $svc -ErrorAction SilentlyContinue
            if (-not $post -or $post.Status -ne 'Running') {
                [void]$failedServices.Add($svc)
            }
        } catch {
            [void]$failedServices.Add($svc)
        }
    }
    return @($failedServices.ToArray())
}

function Repair-WindowsUpdate {
    param([switch]$WhatIf)
    $winDir = if ($env:WINDIR) { $env:WINDIR } else { 'C:\Windows' }
    $sdPath = Join-Path $winDir 'SoftwareDistribution'
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $backupPath = "$sdPath.bak_$stamp"
    if ($WhatIf) {
        return [pscustomobject]@{
            Ok = $true
            WhatIf = $true
            BackupPath = $backupPath
            Message = "WhatIf: would stop wuauserv/bits/cryptsvc, rename $sdPath to $backupPath, and restart services."
        }
    }
    $services = @('wuauserv', 'bits', 'cryptsvc')
    $stopped = New-Object System.Collections.ArrayList
    try {
        foreach ($svc in $services) {
            $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
            if ($s -and $s.Status -eq 'Running') {
                Stop-Service -Name $svc -Force -ErrorAction Stop
                [void]$stopped.Add($svc)
            }
        }
        $renamed = $false
        if (Test-Path -LiteralPath $sdPath -PathType Container) {
            Rename-Item -LiteralPath $sdPath -NewName (Split-Path $backupPath -Leaf) -ErrorAction Stop
            $renamed = $true
        }
        $failedServices = @(Restore-WindowsUpdateServices -ServiceNames @($stopped.ToArray()))
        if ($failedServices.Count -gt 0) {
            return [pscustomobject]@{
                Ok = $false
                WhatIf = $false
                Renamed = $renamed
                BackupPath = if ($renamed) { $backupPath } else { '' }
                FailedServices = $failedServices
                Message = "Cache reset, but failed to restart: $($failedServices -join ', ')"
            }
        }
        return [pscustomobject]@{
            Ok = $true
            WhatIf = $false
            Renamed = $renamed
            BackupPath = if ($renamed) { $backupPath } else { '' }
            FailedServices = @()
            Message = 'Windows Update components reset and services verified running. Previous cache preserved as backup.'
        }
    } catch {
        $failedServices = @(Restore-WindowsUpdateServices -ServiceNames @($stopped.ToArray()))
        $errMsg = $_.Exception.Message
        if ($failedServices.Count -gt 0) {
            $errMsg = "$errMsg | Failed to restart services: $($failedServices -join ', ')"
        }
        return [pscustomobject]@{
            Ok = $false
            WhatIf = $false
            BackupPath = ''
            FailedServices = $failedServices
            Message = $errMsg
        }
    }
}
