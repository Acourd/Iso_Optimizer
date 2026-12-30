# ISOMETRY AETHER — Startup Manager Module (reversible backup store)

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
    try {
        $raw = Get-Content -LiteralPath $file -Raw -Encoding UTF8
        if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
        $parsed = $raw | ConvertFrom-Json
        return @($parsed)
    } catch {
        return @()
    }
}

function Write-StartupBackupList {
    param([array]$Items, [string]$BackupFile = '')
    $file = Get-StartupBackupFile $BackupFile
    $dir = [IO.Path]::GetDirectoryName($file)
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $json = ConvertTo-Json -InputObject @($Items) -Depth 5
    [IO.File]::WriteAllText($file, $json, [System.Text.UTF8Encoding]::new($false))
}

function Get-StartupImpactEstimate {
    param([string]$Name, [string]$Command)
    $blob = ("$Name $Command").ToLowerInvariant()
    if ($blob -match 'steam|epic|discord|teams|slack|spotify|adobe|creative cloud|onedrive|origin|ubisoft|battle\.net|riot') {
        return 'High'
    }
    if ($blob -match 'chrome|edge|brave|firefox|update|updater|helper|launcher|nvidia|geforce|razer|logitech|icue') {
        return 'Medium'
    }
    return 'Low'
}

function Test-StartupCritical {
    param([string]$Name, [string]$Command)
    $blob = ("$Name $Command").ToLowerInvariant()
    if ($blob -match 'securityhealth|windowsdefender|msmpeng|windefend|rtkaudio|realtek|igfx|nvbackend|amd.*driver|ctfmon') {
        return $true
    }
    return $false
}

function New-StartupItemId {
    param([string]$Source, [string]$Location, [string]$Name)
    $raw = "$Source|$Location|$Name".ToLowerInvariant()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($raw)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($bytes)
        return ([BitConverter]::ToString($hash).Replace('-', '').Substring(0, 16).ToLowerInvariant())
    } finally {
        $sha.Dispose()
    }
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
                    Id = $id
                    Name = $p.Name
                    Command = $cmd
                    Source = $reg.Source
                    Location = $reg.Path
                    Scope = $reg.Scope
                    Kind = 'registry'
                    Enabled = $true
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
                Id = $id
                Name = $f.Name
                Command = $f.FullName
                Source = $fld.Source
                Location = $fld.Path
                Scope = $fld.Scope
                Kind = 'folder'
                Enabled = $true
                Impact = (Get-StartupImpactEstimate -Name $f.Name -Command $f.FullName)
                IsCritical = (Test-StartupCritical -Name $f.Name -Command $f.FullName)
            })
        }
    }

    foreach ($b in @(Read-StartupBackupList -BackupFile $BackupFile)) {
        if (-not $b -or -not $b.Id) { continue }
        if (@($items | Where-Object { $_.Id -eq $b.Id }).Count -gt 0) { continue }
        [void]$items.Add([pscustomobject]@{
            Id = [string]$b.Id
            Name = [string]$b.Name
            Command = [string]$b.Command
            Source = [string]$b.Source
            Location = [string]$b.Location
            Scope = [string]$b.Scope
            Kind = [string]$b.Kind
            Enabled = $false
            Impact = [string]$b.Impact
            IsCritical = [bool]$b.IsCritical
        })
    }

    return @($items | Sort-Object @{ Expression = { -not $_.Enabled } }, @{ Expression = { switch ($_.Impact) { 'High' { 0 } 'Medium' { 1 } default { 2 } } } }, Name)
}

function Disable-StartupItem {
    param(
        [Parameter(Mandatory)][string]$Id,
        [string]$BackupFile = '',
        [hashtable]$RegistryOverrides = @{},
        [hashtable]$FolderOverrides = @{}
    )
    $all = @(Get-StartupItems -BackupFile $BackupFile -RegistryOverrides $RegistryOverrides -FolderOverrides $FolderOverrides)
    $target = $all | Where-Object { $_.Id -eq $Id } | Select-Object -First 1
    if (-not $target) { return [pscustomobject]@{ Ok = $false; Error = "Startup item not found: $Id" } }
    if (-not $target.Enabled) { return [pscustomobject]@{ Ok = $true; AlreadyDisabled = $true; Item = $target } }
    if ($target.IsCritical) { return [pscustomobject]@{ Ok = $false; Error = "Protected critical startup item: $($target.Name)" } }

    $backups = New-Object System.Collections.ArrayList
    foreach ($b in @(Read-StartupBackupList -BackupFile $BackupFile)) {
        if ($b -and $b.Id -ne $Id) { [void]$backups.Add($b) }
    }

    $backupDir = [IO.Path]::GetDirectoryName((Get-StartupBackupFile $BackupFile))
    if ($target.Kind -eq 'registry') {
        $regVal = Get-ItemProperty -LiteralPath $target.Location -Name $target.Name -ErrorAction Stop
        $rawVal = [string]($regVal.($target.Name))
        [void]$backups.Add([pscustomobject]@{
            Id = $target.Id
            Name = $target.Name
            Command = $rawVal
            Source = $target.Source
            Location = $target.Location
            Scope = $target.Scope
            Kind = 'registry'
            ValueKind = 'String'
            Impact = $target.Impact
            IsCritical = $false
            DisabledAt = (Get-Date).ToString('o')
        })
        Write-StartupBackupList -Items @($backups) -BackupFile $BackupFile
        Remove-ItemProperty -LiteralPath $target.Location -Name $target.Name -ErrorAction Stop
        return [pscustomobject]@{ Ok = $true; Id = $target.Id; Name = $target.Name; Enabled = $false }
    }

    $disabledDir = Join-Path $backupDir 'DisabledFiles'
    if (-not (Test-Path -LiteralPath $disabledDir)) { New-Item -ItemType Directory -Path $disabledDir -Force | Out-Null }
    $destPath = Join-Path $disabledDir ($target.Id + '_' + [IO.Path]::GetFileName($target.Command))
    Move-Item -LiteralPath $target.Command -Destination $destPath -Force -ErrorAction Stop
    [void]$backups.Add([pscustomobject]@{
        Id = $target.Id
        Name = $target.Name
        Command = $target.Command
        BackupPath = $destPath
        Source = $target.Source
        Location = $target.Location
        Scope = $target.Scope
        Kind = 'folder'
        Impact = $target.Impact
        IsCritical = $false
        DisabledAt = (Get-Date).ToString('o')
    })
    Write-StartupBackupList -Items @($backups) -BackupFile $BackupFile
    return [pscustomobject]@{ Ok = $true; Id = $target.Id; Name = $target.Name; Enabled = $false }
}

function Enable-StartupItem {
    param(
        [Parameter(Mandatory)][string]$Id,
        [string]$BackupFile = ''
    )
    $current = @(Read-StartupBackupList -BackupFile $BackupFile)
    $target = $current | Where-Object { $_.Id -eq $Id } | Select-Object -First 1
    if (-not $target) { return [pscustomobject]@{ Ok = $false; Error = "Disabled backup not found: $Id" } }

    if ($target.Kind -eq 'registry') {
        if (-not (Test-Path -LiteralPath $target.Location)) {
            New-Item -Path $target.Location -Force | Out-Null
        }
        New-ItemProperty -LiteralPath $target.Location -Name $target.Name -Value ([string]$target.Command) -PropertyType String -Force | Out-Null
    } elseif ($target.Kind -eq 'folder') {
        if (-not (Test-Path -LiteralPath $target.BackupPath -PathType Leaf)) {
            return [pscustomobject]@{ Ok = $false; Error = "Backup file missing: $($target.BackupPath)" }
        }
        Move-Item -LiteralPath $target.BackupPath -Destination $target.Command -Force -ErrorAction Stop
    }

    $remaining = @($current | Where-Object { $_.Id -ne $Id })
    Write-StartupBackupList -Items $remaining -BackupFile $BackupFile
    return [pscustomobject]@{ Ok = $true; Id = $Id; Name = [string]$target.Name; Enabled = $true }
}
