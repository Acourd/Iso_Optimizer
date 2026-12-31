# ISOMETRY AETHER — Startup Manager Module (fail-closed atomic backup store)

function Get-StartupBackupFile {
    param([string]$BackupFile = '')
    if (-not [string]::IsNullOrWhiteSpace($BackupFile)) { return $BackupFile }
    $base = if ($script:ProfDir) { $script:ProfDir } else { Join-Path $PSScriptRoot '..\Profiles' }
    return (Join-Path $base 'StartupBackups\disabled_items.json')
}

function Read-StartupBackupList {
    param([string]$BackupFile = '')
    $file = Get-StartupBackupFile $BackupFile
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return @() }
    $raw = Get-Content -LiteralPath $file -Raw -Encoding UTF8 -ErrorAction Stop
    if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
    # Fail closed on corrupt JSON instead of silently wiping prior disabled backups
    $parsed = $raw | ConvertFrom-Json -ErrorAction Stop
    return @($parsed)
}

function Write-StartupBackupList {
    param([array]$Items, [string]$BackupFile = '')
    $file = Get-StartupBackupFile $BackupFile
    $dir = [IO.Path]::GetDirectoryName($file)
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $json = ConvertTo-Json -InputObject @($Items) -Depth 5
    $tmp = $file + '.' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.tmp'
    [IO.File]::WriteAllText($tmp, $json, [System.Text.UTF8Encoding]::new($false))
    if (Test-Path -LiteralPath $file -PathType Leaf) {
        [IO.File]::Replace($tmp, $file, [NullString]::Value)
    } else {
        Move-Item -LiteralPath $tmp -Destination $file -Force -ErrorAction Stop
    }
}

function Get-StartupRawRegValue {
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
        return [pscustomobject]@{ Kind = $kind; Value = [string]$val }
    } finally {
        $sub.Dispose()
    }
}

function Test-AllowedStartupRestoreLocation {
    param([Parameter(Mandatory)][string]$Kind, [Parameter(Mandatory)][string]$Location, [string[]]$ExtraAllowed = @())
    $allowedReg = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
    )
    $allowedFolders = @(
        (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'),
        (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Startup')
    )
    $pool = if ($Kind -eq 'registry') { $allowedReg } else { $allowedFolders }
    foreach ($p in ($pool + @($ExtraAllowed))) {
        if (-not [string]::IsNullOrWhiteSpace($p) -and $Location.Equals($p, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}

function Get-StartupImpactEstimate {
    param([string]$Name, [string]$Command)
    $blob = ("$Name $Command").ToLowerInvariant()
    if ($blob -match 'steam|epic|discord|teams|slack|spotify|adobe|creative cloud|onedrive|origin|ubisoft|battle\.net|riot') { return 'High' }
    if ($blob -match 'chrome|edge|brave|firefox|update|updater|helper|launcher|nvidia|geforce|razer|logitech|icue') { return 'Medium' }
    return 'Low'
}

function Test-StartupCritical {
    param([string]$Name, [string]$Command)
    $blob = ("$Name $Command").ToLowerInvariant()
    return ($blob -match 'securityhealth|windowsdefender|msmpeng|windefend|rtkaudio|realtek|igfx|nvbackend|amd.*driver|ctfmon')
}

function New-StartupItemId {
    param([string]$Source, [string]$Location, [string]$Name)
    $raw = "$Source|$Location|$Name".ToLowerInvariant()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($raw)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($bytes)
        return ([BitConverter]::ToString($hash).Replace('-', '').Substring(0, 16).ToLowerInvariant())
    } finally { $sha.Dispose() }
}

function Get-DefaultStartupLocations {
    param([hashtable]$RegistryOverrides = @{}, [hashtable]$FolderOverrides = @{})
    $regList = @(
        @{ Source = 'HKCU_RUN'; Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Scope = 'User' },
        @{ Source = 'HKLM_RUN'; Path = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'; Scope = 'System' },
        @{ Source = 'HKLM_RUN32'; Path = 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Scope = 'System' }
    )
    if ($RegistryOverrides.Count -gt 0) {
        $regList = @()
        foreach ($k in @($RegistryOverrides.Keys)) {
            $regList += @{ Source = [string]$k; Path = [string]$RegistryOverrides[$k]; Scope = 'User' }
        }
    }
    $folders = @(
        @{ Source = 'FOLDER_USER'; Path = (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'); Scope = 'User' },
        @{ Source = 'FOLDER_COMMON'; Path = (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Startup'); Scope = 'System' }
    )
    if ($FolderOverrides.Count -gt 0) {
        $folders = @()
        foreach ($k in @($FolderOverrides.Keys)) {
            $folders += @{ Source = [string]$k; Path = [string]$FolderOverrides[$k]; Scope = 'User' }
        }
    }
    return @{ Registry = $regList; Folders = $folders }
}

function Get-StartupItems {
    param(
        [string]$BackupFile = '',
        [hashtable]$RegistryOverrides = @{},
        [hashtable]$FolderOverrides = @{}
    )
    $locs = Get-DefaultStartupLocations -RegistryOverrides $RegistryOverrides -FolderOverrides $FolderOverrides
    $items = New-Object System.Collections.ArrayList

    foreach ($reg in $locs.Registry) {
        if (-not (Test-Path -LiteralPath $reg.Path)) { continue }
        try {
            $props = Get-ItemProperty -LiteralPath $reg.Path -ErrorAction Stop
            foreach ($p in $props.PSObject.Properties) {
                if ($p.Name -like 'PS*') { continue }
                $cmd = [string]$p.Value
                $id = New-StartupItemId -Source $reg.Source -Location $reg.Path -Name $p.Name
                [void]$items.Add([pscustomobject]@{
                    Id = $id; Name = $p.Name; Command = $cmd; Source = $reg.Source; Location = $reg.Path
                    Scope = $reg.Scope; Kind = 'registry'; Enabled = $true
                    Impact = (Get-StartupImpactEstimate -Name $p.Name -Command $cmd)
                    IsCritical = (Test-StartupCritical -Name $p.Name -Command $cmd)
                })
            }
        } catch {}
    }

    foreach ($fld in $locs.Folders) {
        if (-not (Test-Path -LiteralPath $fld.Path -PathType Container)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $fld.Path -File -ErrorAction SilentlyContinue)) {
            if ($f.Name -eq 'desktop.ini') { continue }
            $id = New-StartupItemId -Source $fld.Source -Location $fld.Path -Name $f.Name
            [void]$items.Add([pscustomobject]@{
                Id = $id; Name = $f.Name; Command = $f.FullName; Source = $fld.Source; Location = $fld.Path
                Scope = $fld.Scope; Kind = 'folder'; Enabled = $true
                Impact = (Get-StartupImpactEstimate -Name $f.Name -Command $f.FullName)
                IsCritical = (Test-StartupCritical -Name $f.Name -Command $f.FullName)
            })
        }
    }

    $backups = @()
    try {
        $backups = @(Read-StartupBackupList -BackupFile $BackupFile)
    } catch {
        Write-Warning "Startup backup store unreadable: $($_.Exception.Message)"
    }
    foreach ($b in $backups) {
        if (-not $b -or -not $b.Id) { continue }
        if (@($items | Where-Object { $_.Id -eq $b.Id }).Count -gt 0) { continue }
        [void]$items.Add([pscustomobject]@{
            Id = [string]$b.Id; Name = [string]$b.Name; Command = [string]$b.Command; Source = [string]$b.Source
            Location = [string]$b.Location; Scope = [string]$b.Scope; Kind = [string]$b.Kind; Enabled = $false
            Impact = [string]$b.Impact; IsCritical = [bool]$b.IsCritical
        })
    }

    return @($items.ToArray() | Sort-Object @{ Expression = { -not $_.Enabled } }, @{ Expression = { switch ($_.Impact) { 'High' { 0 } 'Medium' { 1 } default { 2 } } } }, Name)
}

function Invoke-WithStartupLock {
    param([Parameter(Mandatory)][scriptblock]$Action)
    $mutexName = 'Local\ISOMETRY_StartupBackup_Lock'
    $mtx = New-Object System.Threading.Mutex($false, $mutexName)
    $acquired = $false
    try {
        try {
            $acquired = $mtx.WaitOne(10000)
        } catch [System.Threading.AbandonedMutexException] {
            $acquired = $true
        }
        if (-not $acquired) { throw 'Timed out acquiring startup backup lock' }
        & $Action
    } finally {
        if ($acquired) { try { $mtx.ReleaseMutex() } catch {} }
        $mtx.Dispose()
    }
}

function Disable-StartupItem {
    param(
        [Parameter(Mandatory)][string]$Id,
        [string]$BackupFile = '',
        [hashtable]$RegistryOverrides = @{},
        [hashtable]$FolderOverrides = @{}
    )
    return (Invoke-WithStartupLock -Action {
    # Fail closed if existing backup store is corrupt/unreadable
    $existingBackups = @()
    try {
        $existingBackups = @(Read-StartupBackupList -BackupFile $BackupFile)
    } catch {
        return [pscustomobject]@{ Ok = $false; Error = "Backup store unreadable (refusing to overwrite): $($_.Exception.Message)" }
    }

    $all = @(Get-StartupItems -BackupFile $BackupFile -RegistryOverrides $RegistryOverrides -FolderOverrides $FolderOverrides)
    $target = $all | Where-Object { $_.Id -eq $Id } | Select-Object -First 1
    if (-not $target) { return [pscustomobject]@{ Ok = $false; Error = "Startup item not found: $Id" } }
    if (-not $target.Enabled) { return [pscustomobject]@{ Ok = $true; AlreadyDisabled = $true; Item = $target } }
    if ($target.IsCritical) { return [pscustomobject]@{ Ok = $false; Error = "Protected critical startup item: $($target.Name)" } }

    $backups = New-Object System.Collections.ArrayList
    foreach ($b in $existingBackups) {
        if ($b -and $b.Id -ne $Id) { [void]$backups.Add($b) }
    }

    $backupDir = [IO.Path]::GetDirectoryName((Get-StartupBackupFile $BackupFile))
    if ($target.Kind -eq 'registry') {
        $raw = Get-StartupRawRegValue -PsPath $target.Location -Name $target.Name
        if (-not $raw) { return [pscustomobject]@{ Ok = $false; Error = "Unable to read registry value: $($target.Name)" } }
        [void]$backups.Add([pscustomobject]@{
            Id = $target.Id; Name = $target.Name; Command = $raw.Value; Source = $target.Source
            Location = $target.Location; Scope = $target.Scope; Kind = 'registry'; ValueKind = $raw.Kind
            Impact = $target.Impact; IsCritical = $false; DisabledAt = (Get-Date).ToString('o')
        })
        Write-StartupBackupList -Items @($backups.ToArray()) -BackupFile $BackupFile
        try {
            Remove-ItemProperty -LiteralPath $target.Location -Name $target.Name -ErrorAction Stop
        } catch {
            Write-StartupBackupList -Items @($existingBackups) -BackupFile $BackupFile
            return [pscustomobject]@{ Ok = $false; Error = $_.Exception.Message }
        }
        return [pscustomobject]@{ Ok = $true; Id = $target.Id; Name = $target.Name; Enabled = $false }
    }

    $itemMeta = Get-Item -LiteralPath $target.Command -Force -ErrorAction Stop
    if ($itemMeta.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        return [pscustomobject]@{ Ok = $false; Error = "Blocked symlink/reparse startup file: $($target.Name)" }
    }
    $disabledDir = Join-Path $backupDir 'DisabledFiles'
    if (-not (Test-Path -LiteralPath $disabledDir)) { New-Item -ItemType Directory -Path $disabledDir -Force | Out-Null }
    $destPath = Join-Path $disabledDir ($target.Id + '_' + [IO.Path]::GetFileName($target.Command))

    # Write backup record BEFORE moving file
    [void]$backups.Add([pscustomobject]@{
        Id = $target.Id; Name = $target.Name; Command = $target.Command; BackupPath = $destPath
        Source = $target.Source; Location = $target.Location; Scope = $target.Scope; Kind = 'folder'
        Impact = $target.Impact; IsCritical = $false; DisabledAt = (Get-Date).ToString('o')
    })
    Write-StartupBackupList -Items @($backups.ToArray()) -BackupFile $BackupFile
    try {
        Move-Item -LiteralPath $target.Command -Destination $destPath -Force -ErrorAction Stop
    } catch {
        Write-StartupBackupList -Items @($existingBackups) -BackupFile $BackupFile
        return [pscustomobject]@{ Ok = $false; Error = $_.Exception.Message }
    }
    return [pscustomobject]@{ Ok = $true; Id = $target.Id; Name = $target.Name; Enabled = $false }
    })
}

function Enable-StartupItem {
    param(
        [Parameter(Mandatory)][string]$Id,
        [string]$BackupFile = '',
        [string[]]$ExtraAllowedLocations = @()
    )
    return (Invoke-WithStartupLock -Action {
    $current = @()
    try { $current = @(Read-StartupBackupList -BackupFile $BackupFile) }
    catch { return [pscustomobject]@{ Ok = $false; Error = "Backup store unreadable: $($_.Exception.Message)" } }

    $target = $current | Where-Object { $_.Id -eq $Id } | Select-Object -First 1
    if (-not $target) { return [pscustomobject]@{ Ok = $false; Error = "Disabled backup not found: $Id" } }

    if (-not (Test-AllowedStartupRestoreLocation -Kind ([string]$target.Kind) -Location ([string]$target.Location) -ExtraAllowed $ExtraAllowedLocations)) {
        return [pscustomobject]@{ Ok = $false; Error = "Blocked disallowed startup restore location: $($target.Location)" }
    }

    if ($target.Kind -eq 'registry') {
        if (-not (Test-Path -LiteralPath $target.Location)) { New-Item -Path $target.Location -Force | Out-Null }
        $allowedKinds = @('String', 'ExpandString')
        $vKind = if ($target.ValueKind -and ([string]$target.ValueKind -in $allowedKinds)) { [string]$target.ValueKind } else { 'String' }
        New-ItemProperty -LiteralPath $target.Location -Name $target.Name -Value ([string]$target.Command) -PropertyType $vKind -Force | Out-Null
    } elseif ($target.Kind -eq 'folder') {
        $backupDir = [IO.Path]::GetDirectoryName((Get-StartupBackupFile $BackupFile))
        $disabledDir = [IO.Path]::GetFullPath((Join-Path $backupDir 'DisabledFiles')).TrimEnd('\') + '\'
        $resolvedSrc = [IO.Path]::GetFullPath([string]$target.BackupPath)
        if (-not $resolvedSrc.StartsWith($disabledDir, [StringComparison]::OrdinalIgnoreCase)) {
            return [pscustomobject]@{ Ok = $false; Error = 'Backup file outside DisabledFiles containment' }
        }
        if (-not (Test-Path -LiteralPath $resolvedSrc -PathType Leaf)) {
            return [pscustomobject]@{ Ok = $false; Error = "Backup file missing: $resolvedSrc" }
        }
        $approvedDir = [IO.Path]::GetFullPath([string]$target.Location).TrimEnd('\') + '\'
        $safeLeaf = [IO.Path]::GetFileName([string]$target.Command)
        if ([string]::IsNullOrWhiteSpace($safeLeaf)) {
            return [pscustomobject]@{ Ok = $false; Error = 'Invalid startup destination filename' }
        }
        $destPath = [IO.Path]::GetFullPath((Join-Path $approvedDir $safeLeaf))
        if (-not $destPath.StartsWith($approvedDir, [StringComparison]::OrdinalIgnoreCase)) {
            return [pscustomobject]@{ Ok = $false; Error = 'Restore destination escapes approved Startup folder' }
        }
        if (Test-Path -LiteralPath $destPath) {
            return [pscustomobject]@{ Ok = $false; Error = "Destination already exists (refusing to overwrite): $destPath" }
        }
        Move-Item -LiteralPath $resolvedSrc -Destination $destPath -ErrorAction Stop
    }

    $remaining = @($current | Where-Object { $_.Id -ne $Id })
    Write-StartupBackupList -Items $remaining -BackupFile $BackupFile
    return [pscustomobject]@{ Ok = $true; Id = $Id; Name = [string]$target.Name; Enabled = $true }
    })
}
