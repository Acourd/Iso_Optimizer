# ISOMETRY AETHER — 1-Click Health Scan Coordinator (read-only analysis)

function Invoke-HealthScan {
    param(
        [int]$MinAgeHours = 24,
        [hashtable]$DeepCleanOverrides = @{},
        [hashtable]$PrivacyPathOverrides = @{},
        [hashtable]$PrivacyRegOverrides = @{},
        [string]$StartupBackupFile = '',
        [switch]$SkipDeepClean
    )
    $engDir = $PSScriptRoot
    foreach ($mod in @('DeepClean.ps1', 'Startup.ps1', 'DiskHealth.ps1', 'PrivacyReg.ps1')) {
        $p = Join-Path $engDir $mod
        if (Test-Path -LiteralPath $p) { . $p }
    }

    $deep = if ($SkipDeepClean) {
        [pscustomobject]@{ Ok = $true; MinAgeHours = $MinAgeHours; TotalBytes = [long]0; TotalFiles = 0; Categories = @() }
    } else {
        Get-DeepCleanAnalysis -MinAgeHours $MinAgeHours -PathOverrides $DeepCleanOverrides
    }
    $startup = @(Get-StartupItems -BackupFile $StartupBackupFile)
    $disk = Get-DiskHealthSummary
    $privacy = Get-PrivacyAnalysis -PathOverrides $PrivacyPathOverrides -RegistryOverrides $PrivacyRegOverrides
    $reg = Get-RegistryIssues

    $junkMB = [Math]::Round(($deep.TotalBytes / 1MB), 1)
    $junkPenalty = [Math]::Min(30, [int][Math]::Floor($junkMB / 100.0) * 3)
    if ($junkMB -gt 20 -and $junkPenalty -lt 4) { $junkPenalty = 4 }

    $enabledStartup = @($startup | Where-Object { $_.Enabled -and -not $_.IsCritical })
    $highStartup = @($enabledStartup | Where-Object { $_.Impact -eq 'High' }).Count
    $medStartup = @($enabledStartup | Where-Object { $_.Impact -eq 'Medium' }).Count
    $startupPenalty = [Math]::Min(25, ($highStartup * 5) + ($medStartup * 2))

    $diskPenalty = [Math]::Min(25, ($disk.UnhealthyCount * 20) + ($disk.LowSpaceCount * 10))
    $privacyPenalty = [Math]::Min(20, [int][Math]::Floor($privacy.TotalItems / 10.0) * 2 + ($reg.Count * 2))

    $score = [Math]::Max(0, 100 - $junkPenalty - $startupPenalty - $diskPenalty - $privacyPenalty)
    $grade = if ($score -ge 90) { 'A' } elseif ($score -ge 75) { 'B' } elseif ($score -ge 55) { 'C' } else { 'D' }

    $recommendedClean = @($deep.Categories | Where-Object { -not $_.ReadOnly -and $_.DefaultChecked -and ($_.Bytes -gt 0 -or $_.FileCount -gt 0) } | ForEach-Object { $_.Id })
    $recommendedPrivacy = @($privacy.Targets | Where-Object { $_.DefaultChecked -and $_.Count -gt 0 } | ForEach-Object { $_.Id })

    $diskWarnings = New-Object System.Collections.ArrayList
    if (-not $disk.Ok) { [void]$diskWarnings.Add('Disk telemetry unavailable') }
    if ($disk.PhysicalDisksError) { [void]$diskWarnings.Add([string]$disk.PhysicalDisksError) }
    if ($disk.VolumesError) { [void]$diskWarnings.Add([string]$disk.VolumesError) }
    $diskPartial = ($diskWarnings.Count -gt 0)

    return [pscustomobject]@{
        Ok = $true
        Partial = $diskPartial
        Warnings = @($diskWarnings.ToArray())
        Timestamp = (Get-Date).ToString('o')
        Score = $score
        Grade = $grade
        Penalties = [pscustomobject]@{
            Junk = $junkPenalty
            Startup = $startupPenalty
            Disk = $diskPenalty
            Privacy = $privacyPenalty
        }
        Summary = [pscustomobject]@{
            JunkBytes = $deep.TotalBytes
            JunkMB = $junkMB
            JunkFiles = $deep.TotalFiles
            StartupHighCount = $highStartup
            StartupEnabledCount = $enabledStartup.Count
            DiskUnhealthyCount = $disk.UnhealthyCount
            DiskLowSpaceCount = $disk.LowSpaceCount
            DiskPartial = $diskPartial
            PrivacyTraceCount = $privacy.TotalItems
            RegistryIssueCount = $reg.Count
        }
        RecommendedCleanIds = @($recommendedClean)
        RecommendedPrivacyIds = @($recommendedPrivacy)
        DeepClean = $deep
        Startup = $startup
        DiskHealth = $disk
        Privacy = $privacy
        RegistryIssues = $reg
    }
}
