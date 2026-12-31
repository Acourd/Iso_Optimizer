# ISOMETRY AETHER — Privacy & Conservative Registry Hygiene Module
# Always writes atomic backup JSON with exact ValueKind BEFORE removing any registry value.

function Get-PrivacyBackupDir {
    param([string]$BackupDir = '')
    if (-not [string]::IsNullOrWhiteSpace($BackupDir)) { return $BackupDir }
    $base = if ($script:Root) { $script:Root } else { Split-Path $PSScriptRoot -Parent }
    return (Join-Path $base 'Backups\Registry')
}

function Test-PrivacyReparsePath {
    param([Parameter(Mandatory)][string]$Path)
    if (Get-Command Test-CleanerReparsePath -ErrorAction SilentlyContinue) {
        return (Test-CleanerReparsePath $Path)
    }
    try {
        $current = [IO.Path]::GetFullPath($Path)
        while ($current) {
            if (Test-Path -LiteralPath $current) {
                if ((Get-Item -LiteralPath $current -Force -ErrorAction Stop).Attributes -band [IO.FileAttributes]::ReparsePoint) { return $true }
            }
            $parent = [IO.Path]::GetDirectoryName($current)
            if ($parent -eq $current) { break }
            $current = $parent
        }
    } catch { return $true }
    return $false
}

function Get-RawRegistryValueAndKind {
    param([Parameter(Mandatory)][string]$PsPath, [Parameter(Mandatory)][string]$Name)
    $rel = $PsPath -replace '^HKCU:\\', ''
    $rootKey = [Microsoft.Win32.Registry]::CurrentUser
    if ($PsPath -match '^HKLM:\\') {
        $rel = $PsPath -replace '^HKLM:\\', ''
        $rootKey = [Microsoft.Win32.Registry]::LocalMachine
    }
    $sub = $rootKey.OpenSubKey($rel, $false)
    if (-not $sub) { return $null }
    try {
        $kind = $sub.GetValueKind($Name).ToString()
        $val = $sub.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        return [pscustomobject]@{ Kind = $kind; Value = $val }
    } finally {
        $sub.Dispose()
    }
}

function Write-PrivacyJsonAtomic {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Content)
    $dir = [IO.Path]::GetDirectoryName($Path)
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $tmp = $Path + '.' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.tmp'
    [IO.File]::WriteAllText($tmp, $Content, [System.Text.UTF8Encoding]::new($false))
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        [IO.File]::Replace($tmp, $Path, [NullString]::Value)
    } else {
        Move-Item -LiteralPath $tmp -Destination $Path -Force -ErrorAction Stop
    }
}

function Test-AllowedPrivacyRestorePath {
    param([Parameter(Mandatory)][string]$Path, [string[]]$AllowedExtraPrefixes = @())
    $allowed = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RunMRU',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\TypedPaths'
    )
    foreach ($a in $allowed) {
        if ($Path.Equals($a, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    foreach ($p in @($AllowedExtraPrefixes)) {
        if (-not [string]::IsNullOrWhiteSpace($p) -and $Path.Equals($p, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Get-PrivacyTargets {
    return @(
        [pscustomobject]@{ Id = 'recent-docs'; Name = 'Archivos recientes de Windows'; NameEn = 'Recent Windows files'; Kind = 'folder'; DefaultChecked = $true },
        [pscustomobject]@{ Id = 'run-mru'; Name = 'Historial del cuadro Ejecutar'; NameEn = 'Run dialog history'; Kind = 'registry'; DefaultChecked = $true },
        [pscustomobject]@{ Id = 'typed-paths'; Name = 'Rutas escritas en el Explorador'; NameEn = 'Explorer typed paths'; Kind = 'registry'; DefaultChecked = $true },
        [pscustomobject]@{ Id = 'dns-cache'; Name = 'Cache de resolucion DNS'; NameEn = 'DNS resolver cache'; Kind = 'command'; DefaultChecked = $true },
        [pscustomobject]@{ Id = 'jump-lists'; Name = 'Listas rapidas (Jump Lists)'; NameEn = 'Explorer Jump Lists'; Kind = 'folder'; DefaultChecked = $false }
    )
}

function Get-PrivacyAnalysis {
    param(
        [hashtable]$PathOverrides = @{},
        [hashtable]$RegistryOverrides = @{}
    )
    $recentDir = if ($PathOverrides.ContainsKey('recent-docs')) { $PathOverrides['recent-docs'] } else { Join-Path $env:APPDATA 'Microsoft\Windows\Recent' }
    $jumpDir = if ($PathOverrides.ContainsKey('jump-lists')) { $PathOverrides['jump-lists'] } else { Join-Path $env:APPDATA 'Microsoft\Windows\Recent\AutomaticDestinations' }
    $runMruPath = if ($RegistryOverrides.ContainsKey('run-mru')) { $RegistryOverrides['run-mru'] } else { 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RunMRU' }
    $typedPath = if ($RegistryOverrides.ContainsKey('typed-paths')) { $RegistryOverrides['typed-paths'] } else { 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\TypedPaths' }

    $recentCount = if (Test-Path -LiteralPath $recentDir -PathType Container) { @(Get-ChildItem -LiteralPath $recentDir -File -ErrorAction SilentlyContinue).Count } else { 0 }
    $jumpCount = if (Test-Path -LiteralPath $jumpDir -PathType Container) { @(Get-ChildItem -LiteralPath $jumpDir -File -ErrorAction SilentlyContinue).Count } else { 0 }
    $mruCount = 0
    if (Test-Path -LiteralPath $runMruPath) {
        $props = Get-ItemProperty -LiteralPath $runMruPath -ErrorAction SilentlyContinue
        if ($props) { $mruCount = @($props.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' }).Count }
    }
    $typedCount = 0
    if (Test-Path -LiteralPath $typedPath) {
        $props = Get-ItemProperty -LiteralPath $typedPath -ErrorAction SilentlyContinue
        if ($props) { $typedCount = @($props.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' }).Count }
    }

    $items = @(
        [pscustomobject]@{ Id = 'recent-docs'; Name = 'Archivos recientes de Windows'; NameEn = 'Recent Windows files'; Count = $recentCount; DefaultChecked = $true },
        [pscustomobject]@{ Id = 'run-mru'; Name = 'Historial del cuadro Ejecutar'; NameEn = 'Run dialog history'; Count = $mruCount; DefaultChecked = $true },
        [pscustomobject]@{ Id = 'typed-paths'; Name = 'Rutas escritas en el Explorador'; NameEn = 'Explorer typed paths'; Count = $typedCount; DefaultChecked = $true },
        [pscustomobject]@{ Id = 'dns-cache'; Name = 'Cache de resolucion DNS'; NameEn = 'DNS resolver cache'; Count = 1; DefaultChecked = $true },
        [pscustomobject]@{ Id = 'jump-lists'; Name = 'Listas rapidas (Jump Lists)'; NameEn = 'Explorer Jump Lists'; Count = $jumpCount; DefaultChecked = $false }
    )
    $total = $recentCount + $mruCount + $typedCount + $jumpCount
    return [pscustomobject]@{ Ok = $true; TotalItems = $total; Targets = $items }
}

function Invoke-PrivacyClean {
    param(
        [Parameter(Mandatory)][string[]]$Targets,
        [string]$BackupDir = '',
        [hashtable]$PathOverrides = @{},
        [hashtable]$RegistryOverrides = @{}
    )
    $recentDir = if ($PathOverrides.ContainsKey('recent-docs')) { $PathOverrides['recent-docs'] } else { Join-Path $env:APPDATA 'Microsoft\Windows\Recent' }
    $jumpDir = if ($PathOverrides.ContainsKey('jump-lists')) { $PathOverrides['jump-lists'] } else { Join-Path $env:APPDATA 'Microsoft\Windows\Recent\AutomaticDestinations' }
    $runMruPath = if ($RegistryOverrides.ContainsKey('run-mru')) { $RegistryOverrides['run-mru'] } else { 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RunMRU' }
    $typedPath = if ($RegistryOverrides.ContainsKey('typed-paths')) { $RegistryOverrides['typed-paths'] } else { 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\TypedPaths' }

    $validTargets = @('recent-docs', 'run-mru', 'typed-paths', 'dns-cache', 'jump-lists')
    $selected = @($Targets | Select-Object -Unique)
    foreach ($t in $selected) {
        if ($t -notin $validTargets) {
            return [pscustomobject]@{ Ok = $false; Cleaned = 0; Failed = 1; BackupId = ''; Error = "Unknown privacy target: $t" }
        }
    }

    # Phase 1: Collect registry backup records BEFORE any deletion
    $backupRecords = New-Object System.Collections.ArrayList
    $regToDelete = New-Object System.Collections.ArrayList
    foreach ($t in $selected) {
        if ($t -ne 'run-mru' -and $t -ne 'typed-paths') { continue }
        $regPath = if ($t -eq 'run-mru') { $runMruPath } else { $typedPath }
        if (-not (Test-Path -LiteralPath $regPath)) { continue }
        $props = Get-ItemProperty -LiteralPath $regPath -ErrorAction Stop
        foreach ($p in @($props.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' })) {
            $raw = Get-RawRegistryValueAndKind -PsPath $regPath -Name $p.Name
            $kind = if ($raw) { $raw.Kind } else { 'String' }
            $val = if ($raw) { [string]$raw.Value } else { [string]$p.Value }
            [void]$backupRecords.Add([pscustomobject]@{ Path = $regPath; Name = $p.Name; Value = $val; Type = $kind })
            [void]$regToDelete.Add([pscustomobject]@{ Path = $regPath; Name = $p.Name })
        }
    }

    # Phase 2: Persist backup JSON atomically BEFORE deleting any registry values
    $backupId = ''
    if ($backupRecords.Count -gt 0) {
        $dir = Get-PrivacyBackupDir $BackupDir
        $backupId = 'priv_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + ([guid]::NewGuid().ToString('N').Substring(0, 6))
        $bFile = Join-Path $dir ($backupId + '.json')
        Write-PrivacyJsonAtomic -Path $bFile -Content (ConvertTo-Json -InputObject @($backupRecords.ToArray()) -Depth 4)
    }

    # Phase 3: Apply deletions safely
    $cleaned = 0
    $failed = 0
    foreach ($rd in $regToDelete) {
        try {
            Remove-ItemProperty -LiteralPath $rd.Path -Name $rd.Name -ErrorAction Stop
            $cleaned++
        } catch { $failed++ }
    }
    foreach ($t in $selected) {
        try {
            switch ($t) {
                'recent-docs' {
                    if ((Test-Path -LiteralPath $recentDir -PathType Container) -and -not (Test-PrivacyReparsePath $recentDir)) {
                        foreach ($f in @(Get-ChildItem -LiteralPath $recentDir -File -ErrorAction SilentlyContinue)) {
                            if ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                            if (Test-PrivacyReparsePath $f.FullName) { continue }
                            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
                            $cleaned++
                        }
                    }
                }
                'jump-lists' {
                    if ((Test-Path -LiteralPath $jumpDir -PathType Container) -and -not (Test-PrivacyReparsePath $jumpDir)) {
                        foreach ($f in @(Get-ChildItem -LiteralPath $jumpDir -File -ErrorAction SilentlyContinue)) {
                            if ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                            if (Test-PrivacyReparsePath $f.FullName) { continue }
                            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
                            $cleaned++
                        }
                    }
                }
                'dns-cache' {
                    Clear-DnsClientCache -ErrorAction Stop
                    $cleaned++
                }
            }
        } catch { $failed++ }
    }

    return [pscustomobject]@{
        Ok = ($failed -eq 0)
        Cleaned = $cleaned
        Failed = $failed
        BackupId = $backupId
    }
}

function Get-RegistryIssues {
    param(
        [string[]]$UninstallPaths = @(
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
            'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
        )
    )
    $issues = New-Object System.Collections.ArrayList
    foreach ($rootKey in @($UninstallPaths)) {
        if (-not (Test-Path -LiteralPath $rootKey)) { continue }
        foreach ($sub in @(Get-ChildItem -LiteralPath $rootKey -ErrorAction SilentlyContinue)) {
            try {
                $props = Get-ItemProperty -LiteralPath $sub.PSPath -ErrorAction Stop
                $display = [string]$props.DisplayName
                if ([string]::IsNullOrWhiteSpace($display)) { continue }
                $uninst = [string]$props.UninstallString
                $loc = [string]$props.InstallLocation
                if ($uninst -match 'msiexec' -or $props.SystemComponent -eq 1 -or $display -match '^Microsoft Visual C\+\+|^Windows ') { continue }
                if (-not [string]::IsNullOrWhiteSpace($loc) -and $loc -match '^[A-Za-z]:\\') {
                    $driveRoot = $loc.Substring(0, 3)
                    # Skip apps installed on disconnected/unmounted drives instead of raising false positives
                    if ([IO.Directory]::Exists($driveRoot) -and -not ([IO.Directory]::Exists($loc) -or [IO.File]::Exists($loc))) {
                        $sha = [System.Security.Cryptography.SHA256]::Create()
                        try {
                            $hBytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes(([string]$sub.PSPath).ToLowerInvariant()))
                            $stableId = [BitConverter]::ToString($hBytes).Replace('-', '').Substring(0, 12).ToLowerInvariant()
                        } finally { $sha.Dispose() }
                        [void]$issues.Add([pscustomobject]@{
                            Id = $stableId
                            Kind = 'orphan-uninstall'
                            Severity = 'Low'
                            Path = $sub.PSPath
                            DisplayName = $display
                            Reason = "Install folder missing: $loc"
                        })
                    }
                }
            } catch {}
        }
    }
    return [pscustomobject]@{ Ok = $true; Count = $issues.Count; Issues = @($issues.ToArray()) }
}

function Restore-RegistryBackup {
    param(
        [Parameter(Mandatory)][string]$BackupId,
        [string]$BackupDir = '',
        [string[]]$AllowedExtraPaths = @()
    )
    if ($BackupId -notmatch '^[A-Za-z0-9_\-]{6,64}$') {
        return [pscustomobject]@{ Ok = $false; Error = 'Invalid BackupId' }
    }
    $dir = Get-PrivacyBackupDir $BackupDir
    $file = Join-Path $dir ($BackupId + '.json')
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        return [pscustomobject]@{ Ok = $false; Error = "Backup not found: $BackupId" }
    }
    $records = @(Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json)
    $restored = 0
    $failed = 0
    $allowedKinds = @('String', 'ExpandString', 'DWord', 'QWord', 'Binary', 'MultiString')
    foreach ($r in $records) {
        try {
            if (-not $r.Path -or -not (Test-AllowedPrivacyRestorePath -Path ([string]$r.Path) -AllowedExtraPrefixes $AllowedExtraPaths)) {
                throw "Blocked disallowed restore registry path: $($r.Path)"
            }
            if (-not (Test-Path -LiteralPath $r.Path)) {
                New-Item -Path $r.Path -Force | Out-Null
            }
            $ptype = if ($r.Type -and ([string]$r.Type -in $allowedKinds)) { [string]$r.Type } else { 'String' }
            New-ItemProperty -LiteralPath $r.Path -Name $r.Name -Value $r.Value -PropertyType $ptype -Force | Out-Null
            $restored++
        } catch {
            $failed++
        }
    }
    return [pscustomobject]@{ Ok = ($failed -eq 0); BackupId = $BackupId; Restored = $restored; Failed = $failed }
}
