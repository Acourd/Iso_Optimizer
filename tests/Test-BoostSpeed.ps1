# Isolated tests for BoostSpeed suite modules (DeepClean, Startup, DiskHealth, PrivacyReg, HealthScan)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. "$root\tests\Test-Environment.ps1"
Initialize-TestEnvironment

$fail = 0
function Ok($msg) { Write-Host "  [OK ] $msg" -ForegroundColor Green }
function Bad($msg) { Write-Host "  [FAIL] $msg" -ForegroundColor Red; $script:fail++ }

try {
    . "$root\Engine\DeepClean.ps1"
    . "$root\Engine\Startup.ps1"
    . "$root\Engine\DiskHealth.ps1"
    . "$root\Engine\PrivacyReg.ps1"
    . "$root\Engine\HealthScan.ps1"
    . "$root\Engine\SoftwareHealth.ps1"
    . "$root\Engine\Diagnostics.ps1"

    # 1. DeepClean: respects MinAgeHours, detects & cleans old files only
    $dcDir = Join-Path $script:TestSandbox 'deepclean_temp'
    New-Item -ItemType Directory -Path $dcDir -Force | Out-Null
    $oldFile = Join-Path $dcDir 'old_cache.tmp'
    $newFile = Join-Path $dcDir 'recent_active.tmp'
    [IO.File]::WriteAllText($oldFile, ('X' * 4096))
    [IO.File]::WriteAllText($newFile, ('Y' * 2048))
    (Get-Item -LiteralPath $oldFile).LastWriteTime = (Get-Date).AddDays(-3)

    $analysis = Get-DeepCleanAnalysis -Categories @('win-temp') -MinAgeHours 24 -PathOverrides @{ 'win-temp' = @($dcDir) }
    if ($analysis.TotalFiles -eq 1 -and $analysis.TotalBytes -eq 4096) { Ok 'DeepClean filters by age accurately' }
    else { Bad "DeepClean analysis unexpected: files=$($analysis.TotalFiles) bytes=$($analysis.TotalBytes)" }

    $cleanRes = Invoke-DeepClean -Categories @('win-temp', 'win-old-detect') -MinAgeHours 24 -PathOverrides @{ 'win-temp' = @($dcDir) }
    if ($cleanRes.Ok -and $cleanRes.Deleted -eq 1 -and $cleanRes.Skipped -eq 1 -and -not (Test-Path $oldFile) -and (Test-Path $newFile)) {
        Ok 'DeepClean deletes only old file, preserves recent file, skips read-only win-old-detect'
    } else {
        Bad "DeepClean result unexpected: del=$($cleanRes.Deleted) skip=$($cleanRes.Skipped) oldExists=$(Test-Path $oldFile) newExists=$(Test-Path $newFile)"
    }

    # 2. Startup Manager: disable + restore in isolated HKCU key
    $testRunKey = 'HKCU:\Software\IsometryTestStartup\Run'
    $backupJson = Join-Path $script:TestSandbox 'startup_backup.json'
    New-Item -Path $testRunKey -Force | Out-Null
    New-ItemProperty -Path $testRunKey -Name 'DiscordTest' -Value '"C:\Fake\Discord.exe" --start-minimized' -PropertyType String -Force | Out-Null
    New-ItemProperty -Path $testRunKey -Name 'SecurityHealthTest' -Value '"C:\Windows\System32\SecurityHealthSystray.exe"' -PropertyType String -Force | Out-Null

    $items = @(Get-StartupItems -BackupFile $backupJson -RegistryOverrides @{ TEST_RUN = $testRunKey } -FolderOverrides @{})
    $discord = $items | Where-Object { $_.Name -eq 'DiscordTest' } | Select-Object -First 1
    $sec = $items | Where-Object { $_.Name -eq 'SecurityHealthTest' } | Select-Object -First 1
    if ($discord -and $discord.Impact -eq 'High' -and $sec -and $sec.IsCritical) {
        Ok 'Startup Manager classifies impact and critical items'
    } else {
        Bad 'Startup Manager classification mismatch'
    }

    $blockedCrit = Disable-StartupItem -Id $sec.Id -BackupFile $backupJson -RegistryOverrides @{ TEST_RUN = $testRunKey } -FolderOverrides @{}
    if (-not $blockedCrit.Ok) { Ok 'Startup Manager blocks disabling critical item' }
    else { Bad 'Startup Manager allowed disabling critical item' }

    $disRes = Disable-StartupItem -Id $discord.Id -BackupFile $backupJson -RegistryOverrides @{ TEST_RUN = $testRunKey } -FolderOverrides @{}
    $stillActive = Get-ItemProperty -LiteralPath $testRunKey -Name 'DiscordTest' -ErrorAction SilentlyContinue
    if ($disRes.Ok -and -not $stillActive) { Ok 'Startup Manager disables non-critical item with backup' }
    else { Bad 'Startup Manager disable failed' }

    $enRes = Enable-StartupItem -Id $discord.Id -BackupFile $backupJson -ExtraAllowedLocations @($testRunKey)
    $restoredVal = (Get-ItemProperty -LiteralPath $testRunKey -Name 'DiscordTest' -ErrorAction Stop).DiscordTest
    if ($enRes.Ok -and $restoredVal -eq '"C:\Fake\Discord.exe" --start-minimized') {
        Ok 'Startup Manager restores exact original command'
    } else {
        Bad "Startup Manager restore mismatch: $restoredVal"
    }

    # Negative test: corrupt backup JSON must fail closed (refuse to overwrite)
    $corruptFile = Join-Path $script:TestSandbox 'corrupt_startup.json'
    [IO.File]::WriteAllText($corruptFile, '{not-valid-json')
    $corruptRes = Disable-StartupItem -Id $discord.Id -BackupFile $corruptFile -RegistryOverrides @{ TEST_RUN = $testRunKey } -FolderOverrides @{}
    if (-not $corruptRes.Ok -and $corruptRes.Error -match 'unreadable') {
        Ok 'Startup Manager fails closed on corrupt backup JSON'
    } else {
        Bad "Startup Manager failed to reject corrupt JSON: $($corruptRes.Error)"
    }

    # Negative test: disallow restore outside allowlist
    $badLocRes = Enable-StartupItem -Id 'deadbeef12345678' -BackupFile $backupJson
    if (-not $badLocRes.Ok) { Ok 'Startup Manager blocks restoring missing/untrusted id' }
    else { Bad 'Startup Manager allowed restoring nonexistent id' }

    # 3. DiskHealth: large files & duplicate detection by SHA-256
    $dhDir = Join-Path $script:TestSandbox 'diskhealth'
    New-Item -ItemType Directory -Path $dhDir -Force | Out-Null
    $dupPayload = [byte[]]::new(70000)
    $dupPayload[0] = 42; $dupPayload[100] = 77
    [IO.File]::WriteAllBytes((Join-Path $dhDir 'a.bin'), $dupPayload)
    [IO.File]::WriteAllBytes((Join-Path $dhDir 'b.bin'), $dupPayload)
    $uniqPayload = [byte[]]::new(70000)
    $uniqPayload[0] = 99
    [IO.File]::WriteAllBytes((Join-Path $dhDir 'c.bin'), $uniqPayload)

    $dups = Find-DuplicateFiles -Path $dhDir -MinSizeKB 64
    if ($dups.Ok -and $dups.GroupCount -eq 1 -and $dups.ReclaimableBytes -eq 70000) {
        Ok 'DiskHealth finds exact SHA-256 duplicate group and reclaimable bytes'
    } else {
        Bad "DiskHealth duplicates unexpected: groups=$($dups.GroupCount) reclaim=$($dups.ReclaimableBytes)"
    }
    $large = Find-LargeFiles -Path $dhDir -MinSizeMB 0 -Limit 2
    if ($large.Ok -and $large.Count -eq 2) { Ok 'DiskHealth Find-LargeFiles respects limit' }
    else { Bad "DiskHealth Find-LargeFiles unexpected: count=$($large.Count)" }

    $trimRes = Invoke-VolumeTrim -DriveLetter 'C' -WhatIf
    if ($trimRes.Ok -and $trimRes.WhatIf) { Ok 'DiskHealth Invoke-VolumeTrim WhatIf safe' }
    else { Bad 'DiskHealth Invoke-VolumeTrim WhatIf failed' }

    # 4. PrivacyReg: backup + clean + restore
    $privDir = Join-Path $script:TestSandbox 'priv_backups'
    $privRecent = Join-Path $script:TestSandbox 'priv_recent'
    New-Item -ItemType Directory -Path $privRecent -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $privRecent 'doc.lnk'), 'fake')
    $privMruKey = 'HKCU:\Software\IsometryTestStartup\RunMRU'
    New-Item -Path $privMruKey -Force | Out-Null
    New-ItemProperty -Path $privMruKey -Name 'a' -Value 'notepad\1' -PropertyType String -Force | Out-Null

    $privClean = Invoke-PrivacyClean -Targets @('recent-docs', 'run-mru') -BackupDir $privDir -PathOverrides @{ 'recent-docs' = $privRecent } -RegistryOverrides @{ 'run-mru' = $privMruKey }
    if ($privClean.Ok -and $privClean.Cleaned -eq 2 -and -not [string]::IsNullOrWhiteSpace($privClean.BackupId)) {
        Ok 'PrivacyReg cleans targets and emits reversible backup id'
    } else {
        Bad "PrivacyReg clean unexpected: ok=$($privClean.Ok) cleaned=$($privClean.Cleaned) id=$($privClean.BackupId)"
    }
    $privRestore = Restore-RegistryBackup -BackupId $privClean.BackupId -BackupDir $privDir -AllowedExtraPaths @($privMruKey)
    $restoredMru = (Get-ItemProperty -LiteralPath $privMruKey -Name 'a' -ErrorAction Stop).a
    if ($privRestore.Ok -and $restoredMru -eq 'notepad\1') {
        Ok 'PrivacyReg restores registry backup accurately'
    } else {
        Bad "PrivacyReg restore failed: $restoredMru"
    }

    # Negative tests: traversal BackupId & unknown privacy target & nonexistent disk folder
    $badBackup = Restore-RegistryBackup -BackupId '../../evil' -BackupDir $privDir
    if (-not $badBackup.Ok) { Ok 'PrivacyReg blocks BackupId traversal' }
    else { Bad 'PrivacyReg allowed traversal BackupId' }

    $badTarget = Invoke-PrivacyClean -Targets @('not-real-target') -BackupDir $privDir
    if (-not $badTarget.Ok) { Ok 'PrivacyReg rejects unknown target' }
    else { Bad 'PrivacyReg silently accepted unknown target' }

    $badFolder = Find-LargeFiles -Path (Join-Path $script:TestSandbox 'does_not_exist_xyz')
    if (-not $badFolder.Ok) { Ok 'DiskHealth fails cleanly on nonexistent folder' }
    else { Bad 'DiskHealth did not fail on nonexistent folder' }

    # 5. HealthScan coordinator
    $scan = Invoke-HealthScan -MinAgeHours 24 -DeepCleanOverrides @{ 'win-temp' = @($dcDir) } -PrivacyPathOverrides @{ 'recent-docs' = $privRecent } -PrivacyRegOverrides @{ 'run-mru' = $privMruKey } -StartupBackupFile $backupJson
    if ($scan.Ok -and $scan.Score -ge 0 -and $scan.Score -le 100 -and $scan.Grade -in @('A', 'B', 'C', 'D')) {
        Ok "HealthScan computes score=$($scan.Score) grade=$($scan.Grade)"
    } else {
        Bad 'HealthScan returned invalid score/grade'
    }
    # 6. Declarative CleanerRules.json & SoftwareHealth
    $catRules = @(Get-DeepCleanCatalog)
    if ($catRules.Count -ge 20) { Ok "CleanerRules.json loads $($catRules.Count) declarative categories" }
    else { Bad "CleanerRules.json loaded only $($catRules.Count) categories" }

    $wuWhatIf = Repair-WindowsUpdate -WhatIf
    if ($wuWhatIf.Ok -and $wuWhatIf.WhatIf) { Ok 'SoftwareHealth Repair-WindowsUpdate WhatIf safe' }
    else { Bad 'SoftwareHealth Repair-WindowsUpdate WhatIf failed' }

    $badWg = Update-WingetApp -Id 'bad id; rm -rf'
    if (-not $badWg.Ok) { Ok 'SoftwareHealth Update-WingetApp rejects invalid package Id' }
    else { Bad 'SoftwareHealth Update-WingetApp accepted invalid package Id' }

    # 7. Causal-saturation regressions: Spanish winget parsing, '+' package IDs, unmounted drive false positives, stable registry IDs
    $spanishWinget = @"
Nombre                                                       Id                                     Versión       Disponible    Origen
---------------------------------------------------------------------------------------------------------------------------------------
7-Zip 26.06 (x64 edition)                                    7zip.7zip                              26.06.00.0    26.07         winget
CrystalDiskInfo 9.9.5                                        XP8K4RGX25G3GM                         9.9.5         9.9.6         msstore
Microsoft Visual C++ v14 Redistributable (x86) - 14.52.37025 Microsoft.VCRedist.2015+.x86           14.52.37025.0 14.52.37029.0 winget
Example Editor                                               Vendor.Editor                          1.0           2.0
4 actualizaciones disponibles.
"@
    $parsedWg = @(ConvertFrom-WingetUpgradeOutput -RawOutput $spanishWinget)
    if ($parsedWg.Count -eq 4 -and $parsedWg[2].Id -eq 'Microsoft.VCRedist.2015+.x86' -and $parsedWg[1].Source -eq 'msstore' -and $parsedWg[3].Name -eq 'Example Editor' -and $parsedWg[3].Id -eq 'Vendor.Editor' -and $parsedWg[3].CurrentVersion -eq '1.0' -and $parsedWg[3].AvailableVersion -eq '2.0' -and $parsedWg[3].Source -eq '') {
        Ok 'SoftwareHealth parses Spanish winget headers, 1-space tight columns, + IDs, and compound names with empty Source'
    } else {
        Bad "SoftwareHealth Spanish winget parse failed (count=$($parsedWg.Count))"
    }

    # Uppercase ID header (DE/FR locales) + 4 double-width CJK chars padded by display width with empty Source
    $wideName = ([char]0x6F22) + ([char]0x5B57) + ([char]0x6F22) + ([char]0x5B57)
    $upperWideWinget = "Name            ID             Version  Available  Source`r`n---------------------------------------------------------`r`n$wideName        Vendor.Wide    1.0      2.0"
    $parsedWide = @(ConvertFrom-WingetUpgradeOutput -RawOutput $upperWideWinget)
    if ($parsedWide.Count -eq 1 -and $parsedWide[0].Id -eq 'Vendor.Wide' -and $parsedWide[0].CurrentVersion -eq '1.0' -and $parsedWide[0].AvailableVersion -eq '2.0' -and $parsedWide[0].Source -eq '') {
        Ok 'SoftwareHealth parses uppercase ID header and double-width CJK names with empty Source'
    } else {
        Bad "SoftwareHealth uppercase/wide-char winget parse failed (count=$($parsedWide.Count))"
    }

    if ((Test-ValidWingetPackageId 'Microsoft.VCRedist.2015+.x86') -and (Test-ValidWingetPackageId 'Notepad++.Notepad++') -and -not (Test-ValidWingetPackageId 'a;b')) {
        Ok 'SoftwareHealth Test-ValidWingetPackageId allows + and blocks shell metachars'
    } else {
        Bad 'SoftwareHealth Test-ValidWingetPackageId validation mismatch'
    }

    # Unmounted drive must NOT trigger false-positive orphan in PrivacyReg or SoftwareHealth; mounted missing path MUST trigger & yield deterministic ID
    $uninstTestRoot = 'HKCU:\Software\IsometryTestStartup\UninstallTest'
    $missingMountedKey = "$uninstTestRoot\MountedMissingApp"
    $unmountedDriveKey = "$uninstTestRoot\UnmountedDriveApp"
    New-Item -Path $missingMountedKey -Force | Out-Null
    New-Item -Path $unmountedDriveKey -Force | Out-Null
    $unmountedLetter = @('Z','Y','X','W','V','Q') | Where-Object { -not [IO.Directory]::Exists("${_}:\") } | Select-Object -First 1
    New-ItemProperty -Path $missingMountedKey -Name 'DisplayName' -Value 'MountedMissingApp' -Force | Out-Null
    New-ItemProperty -Path $missingMountedKey -Name 'InstallLocation' -Value 'C:\Isometry_Definitely_Missing_Dir_987654' -Force | Out-Null
    New-ItemProperty -Path $unmountedDriveKey -Name 'DisplayName' -Value 'UnmountedDriveApp' -Force | Out-Null
    New-ItemProperty -Path $unmountedDriveKey -Name 'InstallLocation' -Value "${unmountedLetter}:\Games\UnpluggedDriveGame" -Force | Out-Null

    $regCheck1 = Get-RegistryIssues -UninstallPaths @($uninstTestRoot)
    $regCheck2 = Get-RegistryIssues -UninstallPaths @($uninstTestRoot)
    $swCheck = Get-InstalledAppsHealth -UninstallPaths @($uninstTestRoot)
    if ($regCheck1.Count -eq 1 -and $regCheck1.Issues[0].DisplayName -eq 'MountedMissingApp' -and $regCheck1.Issues[0].Id -eq $regCheck2.Issues[0].Id) {
        Ok 'PrivacyReg skips unmounted drives and emits deterministic orphan Id'
    } else {
        Bad "PrivacyReg unmounted drive / deterministic Id check failed (count=$($regCheck1.Count))"
    }
    if ($swCheck.OrphanCount -eq 1 -and ($swCheck.Apps | Where-Object { $_.Name -eq 'UnmountedDriveApp' }).PossibleOrphan -eq $false) {
        Ok 'SoftwareHealth skips unmounted drives when detecting orphan apps'
    } else {
        Bad "SoftwareHealth unmounted drive orphan check failed (orphans=$($swCheck.OrphanCount))"
    }

    # 8. Root-cause diagnostics (Diagnostics.ps1) provider filtering & severity classification
    $fakeSys = @(
        [pscustomobject]@{ ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; TimeCreated = (Get-Date).AddHours(-5) },
        [pscustomobject]@{ ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001; TimeCreated = (Get-Date).AddHours(-4) },
        [pscustomobject]@{ ProviderName = 'Microsoft-Windows-Ntfs'; Id = 55; TimeCreated = (Get-Date).AddHours(-3.5) },
        [pscustomobject]@{ ProviderName = 'UnrelatedProvider'; Id = 1001; TimeCreated = (Get-Date).AddHours(-3) }
    )
    $fakeApp = @(
        [pscustomobject]@{ ProviderName = 'Application Error'; Id = 1000; AppName = 'game.exe'; TimeCreated = (Get-Date).AddHours(-2) },
        [pscustomobject]@{ ProviderName = 'Application Error'; Id = 1000; AppName = 'game.exe'; TimeCreated = (Get-Date).AddHours(-1) },
        [pscustomobject]@{ ProviderName = 'CodexSandbox'; Id = 1000; AppName = 'noise.exe'; TimeCreated = (Get-Date) }
    )
    $stab = ConvertFrom-StabilityEventRecords -SystemEvents $fakeSys -AppEvents $fakeApp -Days 30
    if ($stab.Ok -and $stab.Status -eq 'Critical' -and $stab.Counts.UnexpectedShutdowns -eq 1 -and $stab.Counts.BugChecks -eq 1 -and $stab.Counts.DiskErrors -eq 1 -and $stab.Counts.AppCrashes -eq 2 -and $stab.TopCrashingApps[0].App -eq 'game.exe' -and $stab.TopCrashingApps[0].Count -eq 2) {
        Ok 'Diagnostics filters by exact Event Log providers (incl. Microsoft-Windows-Ntfs) and ignores unrelated ID 1000/1001 noise'
    } else {
        Bad "Diagnostics stability classification mismatch (status=$($stab.Status) disk=$($stab.Counts.DiskErrors) crashes=$($stab.Counts.AppCrashes))"
    }

    $emptyStab = ConvertFrom-StabilityEventRecords -SystemEvents @() -AppEvents @() -Days 30
    if ($emptyStab.Ok -and $emptyStab.Status -eq 'Healthy' -and $emptyStab.Findings.Count -eq 0) {
        Ok 'Diagnostics returns Healthy with zero findings on empty logs'
    } else {
        Bad 'Diagnostics empty log state mismatch'
    }

    # Verify live Get-RootCauseDiagnostics exposes truncation/error metadata cleanly
    $liveDiag = Get-RootCauseDiagnostics -Days 30
    if ($liveDiag.Ok -and ($null -ne $liveDiag.Stability.PSObject.Properties['Truncated']) -and ($null -ne $liveDiag.Stability.PSObject.Properties['SystemLogError']) -and ($null -ne $liveDiag.Stability.PSObject.Properties['ApplicationLogError'])) {
        Ok 'Diagnostics live payload exposes Truncated and log-error metadata'
    } else {
        Bad 'Diagnostics live payload missing Truncated/log-error fields'
    }

    # Verify Find-DuplicateFiles exposes SkippedCount and Invoke-HealthScan exposes Partial/Warnings
    $dupMeta = Find-DuplicateFiles -Path $dhDir -MinSizeKB 1 -MaxFiles 50
    $hsMeta = Invoke-HealthScan -SkipDeepClean -StartupBackupFile $backupJson
    if (($null -ne $dupMeta.PSObject.Properties['SkippedCount']) -and ($null -ne $hsMeta.PSObject.Properties['Partial']) -and ($null -ne $hsMeta.PSObject.Properties['Warnings']) -and ($null -ne $hsMeta.Summary.PSObject.Properties['DiskPartial'])) {
        Ok 'DiskHealth SkippedCount and HealthScan Partial/Warnings metadata exposed'
    } else {
        Bad 'Missing SkippedCount or HealthScan Partial/Warnings metadata'
    }

    # Verify Get-GameLibrary handles unmounted EpicRoot drive cleanly without throwing
    . (Join-Path $PSScriptRoot '..\Engine\Gaming.ps1')
    $unmountedLib = Get-GameLibrary -SteamRoots @() -EpicRoot 'Z:\__nonexistent_iso_epic__'
    if ($null -ne $unmountedLib) {
        Ok 'Gaming Get-GameLibrary skips missing/unmounted EpicRoot cleanly'
    } else {
        Bad 'Gaming Get-GameLibrary returned null for missing EpicRoot'
    }
} finally {
    Remove-Item -Path 'HKCU:\Software\IsometryTestStartup' -Recurse -Force -ErrorAction SilentlyContinue
    Remove-TestEnvironment
}

if ($fail -gt 0) {
    Write-Host "Test-BoostSpeed FAILED ($fail failures)" -ForegroundColor Red
    exit 1
}
Write-Host "Test-BoostSpeed PASS" -ForegroundColor Green
exit 0
