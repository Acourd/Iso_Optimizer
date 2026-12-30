# ISOMETRY AETHER — Software Health, Updates (winget), Leftovers & Windows Update Repair
# 100% original clean-room implementation (no GPL/third-party code copied).

function Get-ConsoleCharWidth {
    param([char]$Ch)
    $cp = [int]$Ch
    if (
        ($cp -ge 0x1100 -and $cp -le 0x115F) -or
        ($cp -ge 0x2E80 -and $cp -le 0xA4CF) -or
        ($cp -ge 0xAC00 -and $cp -le 0xD7A3) -or
        ($cp -ge 0xF900 -and $cp -le 0xFAFF) -or
        ($cp -ge 0xFE10 -and $cp -le 0xFE6F) -or
        ($cp -ge 0xFF00 -and $cp -le 0xFF60) -or
        ($cp -ge 0xFFE0 -and $cp -le 0xFFE6)
    ) { return 2 }
    return 1
}

function Get-ConsoleDisplayWidth {
    param([string]$Text = '')
    $w = 0
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $w += (Get-ConsoleCharWidth $Text[$i])
    }
    return $w
}

function Get-IndexAtDisplayColumn {
    param([string]$Text, [int]$TargetCol)
    $w = 0
    for ($i = 0; $i -lt $Text.Length; $i++) {
        if ($w -ge $TargetCol) { return $i }
        $w += (Get-ConsoleCharWidth $Text[$i])
    }
    return $Text.Length
}

function ConvertFrom-WingetUpgradeOutput {
    param([string]$RawOutput = '')
    $apps = New-Object System.Collections.ArrayList
    if ([string]::IsNullOrWhiteSpace($RawOutput)) { return @() }
    $lines = @($RawOutput -split "`r?`n")
    $sepSeen = $false
    $prevRaw = ''
    $idDisplayCol = -1
    foreach ($line in $lines) {
        # Strip spinner frames written before carriage returns while preserving column offsets
        $clean = if ($line -match "`r") { ($line -split "`r")[-1] } else { $line }
        $trimmed = $clean.Trim()
        if (-not $sepSeen) {
            if ($trimmed -match '^-{10,}$') {
                $idMatch = [regex]::Match($prevRaw, '(?:^|\s)(Id)(?=\s|$)', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
                if ($idMatch.Success) {
                    $idDisplayCol = Get-ConsoleDisplayWidth ($prevRaw.Substring(0, $idMatch.Groups[1].Index))
                    $sepSeen = $true
                }
            }
            if (-not [string]::IsNullOrWhiteSpace($trimmed)) { $prevRaw = $clean }
            continue
        }
        if ([string]::IsNullOrWhiteSpace($trimmed)) { continue }
        if ($trimmed -match '^\d+\s+(upgrades?|actualizaciones?|paquete)|The following packages|Los siguientes paquetes|explicit targeting') { break }
        if ($idDisplayCol -lt 1) { continue }
        $splitAt = Get-IndexAtDisplayColumn -Text $clean -TargetCol $idDisplayCol
        if ($splitAt -lt 1 -or $splitAt -ge $clean.Length) { continue }

        # Preserve header Id display-column boundary so compound/wide-char names with empty Source never shift into Id
        if ($clean[$splitAt - 1] -ne ' ' -and $clean[$splitAt] -ne ' ') {
            $leftStart = $splitAt
            while ($leftStart -gt 0 -and $clean[$leftStart - 1] -ne ' ') { $leftStart-- }
            $leftTail = $clean.Substring($leftStart).Trim()
            if ($leftTail -match '^[A-Za-z0-9][A-Za-z0-9\._\+\-]{1,120}\s+(?:<\s*)?\S+\s+\S+(?:\s+\S+)?$') {
                $splitAt = $leftStart
            } else {
                while ($splitAt -lt $clean.Length -and $clean[$splitAt] -ne ' ') { $splitAt++ }
            }
        }
        $namePart = $clean.Substring(0, $splitAt).Trim()
        $tailPart = $clean.Substring($splitAt).Trim()
        if ([string]::IsNullOrWhiteSpace($namePart) -or [string]::IsNullOrWhiteSpace($tailPart)) { continue }
        if ($tailPart -match '^([A-Za-z0-9][A-Za-z0-9\._\+\-]{1,120})\s+((?:<\s*)?\S+)\s+(\S+)(?:\s+(\S+))?$') {
            $pkgId = $matches[1].Trim()
            if (-not (Test-ValidWingetPackageId -Id $pkgId)) { continue }
            [void]$apps.Add([pscustomobject]@{
                Name = $namePart
                Id = $pkgId
                CurrentVersion = ($matches[2].Trim() -replace '\s+', ' ')
                AvailableVersion = $matches[3].Trim()
                Source = if ($matches[4]) { $matches[4].Trim() } else { '' }
            })
        }
    }
    return @($apps.ToArray())
}

function Get-WingetOutdatedApps {
    $wg = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (-not $wg) {
        return [pscustomobject]@{ Ok = $false; Available = $false; Error = 'winget not installed'; Apps = @() }
    }
    $prevEnc = [Console]::OutputEncoding
    try {
        try { [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false) } catch {}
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
        $parsed = @(ConvertFrom-WingetUpgradeOutput -RawOutput $raw)
        return [pscustomobject]@{
            Ok = $true
            Available = $true
            Count = $parsed.Count
            Apps = $parsed
        }
    } catch {
        return [pscustomobject]@{ Ok = $false; Available = $true; Error = $_.Exception.Message; Apps = @() }
    } finally {
        try { [Console]::OutputEncoding = $prevEnc } catch {}
    }
}

function Test-ValidWingetPackageId {
    param([string]$Id = '')
    return ($Id -match '^[A-Za-z0-9][A-Za-z0-9\._\+\-]{1,120}$')
}

function Update-WingetApp {
    param([Parameter(Mandatory)][string]$Id)
    if (-not (Test-ValidWingetPackageId -Id $Id)) {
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
                    $driveRoot = $loc.Substring(0, 3)
                    # Only flag missing install paths when the drive itself is mounted (skip unplugged external drives)
                    if ([IO.Directory]::Exists($driveRoot) -and -not ([IO.Directory]::Exists($loc) -or [IO.File]::Exists($loc))) {
                        $orphan = $true
                    }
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
