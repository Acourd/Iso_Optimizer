# ISOMETRY AETHER — Privacy & Conservative Registry Hygiene Module
# Always exports reversible backup JSON before removing any registry value.

function Get-PrivacyBackupDir {
    param([string]$BackupDir = '')
    if (-not [string]::IsNullOrWhiteSpace($BackupDir)) { return $BackupDir }
    $base = if ($script:Root) { $script:Root } else { Split-Path $PSScriptRoot -Parent }
    return (Join-Path $base 'Backups\Registry')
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
    return [pscustomobject]@{
        Ok = $true
        TotalItems = $total
        Targets = $items
    }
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

    $cleaned = 0
    $failed = 0
    $backupRecords = New-Object System.Collections.ArrayList

    foreach ($t in @($Targets | Select-Object -Unique)) {
        try {
            switch ($t) {
                'recent-docs' {
                    if (Test-Path -LiteralPath $recentDir -PathType Container) {
                        foreach ($f in @(Get-ChildItem -LiteralPath $recentDir -File -ErrorAction SilentlyContinue)) {
                            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
                            $cleaned++
                        }
                    }
                }
                'jump-lists' {
                    if (Test-Path -LiteralPath $jumpDir -PathType Container) {
                        foreach ($f in @(Get-ChildItem -LiteralPath $jumpDir -File -ErrorAction SilentlyContinue)) {
                            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
                            $cleaned++
                        }
                    }
                }
                'run-mru' {
                    if (Test-Path -LiteralPath $runMruPath) {
                        $props = Get-ItemProperty -LiteralPath $runMruPath -ErrorAction Stop
                        foreach ($p in @($props.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' })) {
                            [void]$backupRecords.Add([pscustomobject]@{ Path = $runMruPath; Name = $p.Name; Value = [string]$p.Value; Type = 'String' })
                            Remove-ItemProperty -LiteralPath $runMruPath -Name $p.Name -ErrorAction Stop
                            $cleaned++
                        }
                    }
                }
                'typed-paths' {
                    if (Test-Path -LiteralPath $typedPath) {
                        $props = Get-ItemProperty -LiteralPath $typedPath -ErrorAction Stop
                        foreach ($p in @($props.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' })) {
                            [void]$backupRecords.Add([pscustomobject]@{ Path = $typedPath; Name = $p.Name; Value = [string]$p.Value; Type = 'String' })
                            Remove-ItemProperty -LiteralPath $typedPath -Name $p.Name -ErrorAction Stop
                            $cleaned++
                        }
                    }
                }
                'dns-cache' {
                    Clear-DnsClientCache -ErrorAction Stop
                    $cleaned++
                }
            }
        } catch {
            $failed++
        }
    }

    $backupId = ''
    if ($backupRecords.Count -gt 0) {
        $dir = Get-PrivacyBackupDir $BackupDir
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $backupId = 'priv_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + ([guid]::NewGuid().ToString('N').Substring(0, 6))
        $bFile = Join-Path $dir ($backupId + '.json')
        [IO.File]::WriteAllText($bFile, (ConvertTo-Json -InputObject @($backupRecords) -Depth 4), [System.Text.UTF8Encoding]::new($false))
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
                # Skip MSI/Windows system entries conservatively
                if ($uninst -match 'msiexec' -or $props.SystemComponent -eq 1 -or $display -match '^Microsoft Visual C\+\+|^Windows ') {
                    continue
                }
                if (-not [string]::IsNullOrWhiteSpace($loc) -and $loc -match '^[A-Za-z]:\\') {
                    if (-not (Test-Path -LiteralPath $loc)) {
                        [void]$issues.Add([pscustomobject]@{
                            Id = [guid]::NewGuid().ToString('N').Substring(0, 12)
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
    return [pscustomobject]@{
        Ok = $true
        Count = $issues.Count
        Issues = @($issues)
    }
}

function Restore-RegistryBackup {
    param(
        [Parameter(Mandatory)][string]$BackupId,
        [string]$BackupDir = ''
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
    foreach ($r in $records) {
        try {
            if (-not (Test-Path -LiteralPath $r.Path)) {
                New-Item -Path $r.Path -Force | Out-Null
            }
            $ptype = if ($r.Type) { [string]$r.Type } else { 'String' }
            New-ItemProperty -LiteralPath $r.Path -Name $r.Name -Value $r.Value -PropertyType $ptype -Force | Out-Null
            $restored++
        } catch {
            $failed++
        }
    }
    return [pscustomobject]@{ Ok = ($failed -eq 0); BackupId = $BackupId; Restored = $restored; Failed = $failed }
}
