# ISOMETRY AETHER — Root-Cause Diagnostics Module (read-only)
# Reads local Windows boot timings (BIOS POST + Diagnostics-Performance) and
# provider-filtered stability events (BSOD, Kernel-Power, Disk/NTFS, WHEA, App Crashes).
# 100% on-demand, zero resident services, zero telemetry, MIT clean-room.

function ConvertFrom-StabilityEventRecords {
    param(
        [AllowEmptyCollection()][object[]]$SystemEvents = @(),
        [AllowEmptyCollection()][object[]]$AppEvents = @(),
        [int]$Days = 30
    )
    $shutdowns = 0; $lastShutdown = ''
    $bugChecks = 0; $lastBugCheck = ''
    $diskErrs = 0; $lastDiskErr = ''
    $hwErrs = 0; $lastHwErr = ''

    foreach ($ev in @($SystemEvents)) {
        if ($null -eq $ev) { continue }
        $prov = [string]$ev.ProviderName
        $id = [int]$ev.Id
        $ts = if ($ev.TimeCreated) { ([datetime]$ev.TimeCreated).ToString('yyyy-MM-dd HH:mm') } else { '' }

        if ($prov -eq 'Microsoft-Windows-Kernel-Power' -and $id -eq 41) {
            $shutdowns++
            if (-not $lastShutdown -or $ts -gt $lastShutdown) { $lastShutdown = $ts }
        } elseif (($prov -eq 'Microsoft-Windows-WER-SystemErrorReporting' -or $prov -eq 'BugCheck') -and $id -eq 1001) {
            $bugChecks++
            if (-not $lastBugCheck -or $ts -gt $lastBugCheck) { $lastBugCheck = $ts }
        } elseif ($prov -in @('disk', 'stornvme', 'storahci', 'Ntfs', 'Microsoft-Windows-Ntfs') -and $id -in @(7, 11, 51, 55, 153)) {
            $diskErrs++
            if (-not $lastDiskErr -or $ts -gt $lastDiskErr) { $lastDiskErr = $ts }
        } elseif ($prov -eq 'Microsoft-Windows-WHEA-Logger' -and $id -in @(17, 18, 19)) {
            $hwErrs++
            if (-not $lastHwErr -or $ts -gt $lastHwErr) { $lastHwErr = $ts }
        }
    }

    $crashMap = @{}
    $totalAppCrashes = 0
    foreach ($ev in @($AppEvents)) {
        if ($null -eq $ev) { continue }
        $prov = [string]$ev.ProviderName
        $id = [int]$ev.Id
        if ($prov -notin @('Application Error', 'Application Hang')) { continue }
        if ($id -notin @(1000, 1002)) { continue }
        $appName = ''
        if ($ev.PSObject.Properties['AppName'] -and -not [string]::IsNullOrWhiteSpace([string]$ev.AppName)) {
            $appName = [string]$ev.AppName
        } elseif ($ev.Properties -and $ev.Properties.Count -gt 0 -and $null -ne $ev.Properties[0].Value) {
            $appName = [string]$ev.Properties[0].Value
        }
        if ([string]::IsNullOrWhiteSpace($appName)) { $appName = 'Desconocida' }
        $ts = if ($ev.TimeCreated) { ([datetime]$ev.TimeCreated).ToString('yyyy-MM-dd HH:mm') } else { '' }
        $totalAppCrashes++
        if (-not $crashMap.ContainsKey($appName)) {
            $crashMap[$appName] = [pscustomobject]@{ App = $appName; Count = 0; LastSeen = $ts }
        }
        $crashMap[$appName].Count++
        if ($ts -and $ts -gt $crashMap[$appName].LastSeen) { $crashMap[$appName].LastSeen = $ts }
    }

    $topCrashes = @($crashMap.Values | Sort-Object @{ Expression = { $_.Count }; Descending = $true }, App | Select-Object -First 6)

    $findings = New-Object System.Collections.ArrayList
    if ($diskErrs -gt 0) {
        [void]$findings.Add([pscustomobject]@{
            Id = 'disk-io-errors'
            Severity = 'Critical'
            Title = "Errores de disco o sistema de archivos ($diskErrs)"
            Detail = "Eventos de disco/NVMe/NTFS en los últimos $Days días (último: $lastDiskErr). Revisa S.M.A.R.T., cables y ejecuta DISM/SFC."
            ActionTab = 'disk'
            ActionLabel = 'Revisar Disco y SFC'
            Count = $diskErrs
            LastSeen = $lastDiskErr
        })
    }
    if ($hwErrs -gt 0) {
        [void]$findings.Add([pscustomobject]@{
            Id = 'whea-hardware'
            Severity = 'Critical'
            Title = "Alertas de hardware WHEA ($hwErrs)"
            Detail = "Errores de CPU/RAM/PCIe registrados en los últimos $Days días (último: $lastHwErr). Revisa overclock, XMP/EXPO o temperaturas."
            ActionTab = 'disk'
            ActionLabel = 'Ver integridad'
            Count = $hwErrs
            LastSeen = $lastHwErr
        })
    }
    if ($bugChecks -gt 0) {
        [void]$findings.Add([pscustomobject]@{
            Id = 'bsod-bugcheck'
            Severity = 'Critical'
            Title = "Pantallas azules / volcados críticos ($bugChecks)"
            Detail = "Windows registró $bugChecks reinicio(s) por fallo crítico en los últimos $Days días (último: $lastBugCheck). Verifica DISM/SFC y drivers."
            ActionTab = 'disk'
            ActionLabel = 'Ejecutar DISM / SFC'
            Count = $bugChecks
            LastSeen = $lastBugCheck
        })
    }
    if ($shutdowns -gt 0) {
        [void]$findings.Add([pscustomobject]@{
            Id = 'kernel-power-41'
            Severity = 'Warning'
            Title = "Apagados o reinicios inesperados ($shutdowns)"
            Detail = "Eventos Kernel-Power 41 en los últimos $Days días (último: $lastShutdown). Puede deberse a cortes eléctricos, suspensión o bloqueos."
            ActionTab = 'disk'
            ActionLabel = 'Revisar salud'
            Count = $shutdowns
            LastSeen = $lastShutdown
        })
    }
    if ($totalAppCrashes -gt 0) {
        $topNames = (@($topCrashes | Select-Object -First 3 | ForEach-Object { "$($_.App) ($($_.Count))" }) -join ', ')
        $sev = if ($totalAppCrashes -ge 5) { 'Warning' } else { 'Info' }
        [void]$findings.Add([pscustomobject]@{
            Id = 'app-crashes'
            Severity = $sev
            Title = "Cierres inesperados de aplicaciones ($totalAppCrashes)"
            Detail = "Últimos $Days días: $topNames. Comprueba si hay actualizaciones pendientes en Apps y updates."
            ActionTab = 'apps'
            ActionLabel = 'Ver actualizaciones'
            Count = $totalAppCrashes
            LastSeen = if ($topCrashes.Count -gt 0) { $topCrashes[0].LastSeen } else { '' }
        })
    }

    $criticalCount = @($findings.ToArray() | Where-Object { $_.Severity -eq 'Critical' }).Count
    $warningCount = @($findings.ToArray() | Where-Object { $_.Severity -eq 'Warning' }).Count
    $status = if ($criticalCount -gt 0) { 'Critical' } elseif ($warningCount -gt 0) { 'Warning' } else { 'Healthy' }

    return [pscustomobject]@{
        Ok = $true
        Days = $Days
        Status = $status
        Counts = [pscustomobject]@{
            UnexpectedShutdowns = $shutdowns
            BugChecks = $bugChecks
            DiskErrors = $diskErrs
            HardwareErrors = $hwErrs
            AppCrashes = $totalAppCrashes
        }
        TopCrashingApps = @($topCrashes)
        Findings = @($findings.ToArray())
    }
}

function Get-BootDiagnostics {
    $biosMs = $null
    $biosSec = $null
    try {
        $pwr = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -ErrorAction Stop
        if ($null -ne $pwr.FwPOSTTime -and [double]$pwr.FwPOSTTime -gt 0) {
            $biosMs = [int]$pwr.FwPOSTTime
            $biosSec = [Math]::Round(([double]$biosMs / 1000.0), 1)
        }
    } catch {}

    $lastBootIso = ''
    $uptimeHours = $null
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        if ($os -and $os.LastBootUpTime) {
            $bt = [datetime]$os.LastBootUpTime
            $lastBootIso = $bt.ToString('yyyy-MM-dd HH:mm')
            $uptimeHours = [Math]::Round(((Get-Date) - $bt).TotalHours, 1)
        }
    } catch {}

    $perfAvailable = $false
    $osBootSec = $null
    $slowApps = New-Object System.Collections.ArrayList
    try {
        $ev100 = Get-WinEvent -FilterHashtable @{
            LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'
            Id = 100
        } -MaxEvents 1 -ErrorAction Stop
        if ($ev100) {
            $xml = [xml]$ev100.ToXml()
            $btNode = $xml.Event.EventData.Data | Where-Object { $_.Name -eq 'BootTime' } | Select-Object -First 1
            if ($btNode -and [double]$btNode.'#text' -gt 0) {
                $osBootSec = [Math]::Round(([double]$btNode.'#text' / 1000.0), 1)
                $perfAvailable = $true
            }
        }
    } catch {}

    if ($perfAvailable) {
        try {
            $ev101 = @(Get-WinEvent -FilterHashtable @{
                LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'
                Id = 101
            } -MaxEvents 8 -ErrorAction Stop)
            $seenSlow = @{}
            foreach ($e in $ev101) {
                try {
                    $xml = [xml]$e.ToXml()
                    $fname = ($xml.Event.EventData.Data | Where-Object { $_.Name -eq 'FriendlyName' } | Select-Object -First 1).'#text'
                    if ([string]::IsNullOrWhiteSpace($fname)) {
                        $fname = ($xml.Event.EventData.Data | Where-Object { $_.Name -eq 'Name' } | Select-Object -First 1).'#text'
                    }
                    $tot = ($xml.Event.EventData.Data | Where-Object { $_.Name -eq 'TotalTime' } | Select-Object -First 1).'#text'
                    if (-not [string]::IsNullOrWhiteSpace($fname) -and -not $seenSlow.ContainsKey($fname)) {
                        $seenSlow[$fname] = $true
                        $sec = if ($tot -and [double]$tot -gt 0) { [Math]::Round(([double]$tot / 1000.0), 1) } else { $null }
                        [void]$slowApps.Add([pscustomobject]@{ Name = [string]$fname; DelaySeconds = $sec })
                    }
                } catch {}
            }
        } catch {}
    }

    $note = if ($perfAvailable) {
        'Tiempos reales leídos del registro de rendimiento de Windows.'
    } else {
        'El registro Diagnostics-Performance no tiene eventos recientes; se muestra tiempo real de BIOS y actividad actual.'
    }

    return [pscustomobject]@{
        Ok = $true
        BiosPostMs = $biosMs
        BiosPostSeconds = $biosSec
        LastBoot = $lastBootIso
        UptimeHours = $uptimeHours
        PerfLogAvailable = $perfAvailable
        OsBootSeconds = $osBootSec
        SlowStartupApps = @($slowApps.ToArray() | Select-Object -First 5)
        Note = $note
    }
}

function Get-StabilityRadar {
    param([int]$Days = 30)
    $clampedDays = [Math]::Max(1, [Math]::Min(90, $Days))
    $windowMs = [long]$clampedDays * 86400000
    $sysEvents = @()
    $appEvents = @()
    $sysErr = ''
    $appErr = ''

    # Use FilterXPath so unregistered optional providers (e.g. BugCheck/storahci/Application Hang) never abort the query
    $sysXPath = "*[System[((Provider[@Name='Microsoft-Windows-Kernel-Power'] and EventID=41) or ((Provider[@Name='Microsoft-Windows-WER-SystemErrorReporting'] or Provider[@Name='BugCheck']) and EventID=1001) or ((Provider[@Name='disk'] or Provider[@Name='stornvme'] or Provider[@Name='storahci'] or Provider[@Name='Ntfs'] or Provider[@Name='Microsoft-Windows-Ntfs']) and (EventID=7 or EventID=11 or EventID=51 or EventID=55 or EventID=153)) or (Provider[@Name='Microsoft-Windows-WHEA-Logger'] and (EventID=17 or EventID=18 or EventID=19))) and TimeCreated[timediff(@SystemTime) <= $windowMs]]]"
    $appXPath = "*[System[((Provider[@Name='Application Error'] and EventID=1000) or (Provider[@Name='Application Hang'] and EventID=1002)) and TimeCreated[timediff(@SystemTime) <= $windowMs]]]"

    try {
        $sysEvents = @(Get-WinEvent -LogName 'System' -FilterXPath $sysXPath -MaxEvents 60 -ErrorAction Stop)
    } catch {
        $fqid = [string]$_.FullyQualifiedErrorId
        if ($fqid -notmatch 'NoMatchingEventsFound' -and $_.Exception.Message -notmatch 'No events were found|No se encontraron eventos') {
            $sysErr = $_.Exception.Message
        }
    }

    try {
        $appEvents = @(Get-WinEvent -LogName 'Application' -FilterXPath $appXPath -MaxEvents 60 -ErrorAction Stop)
    } catch {
        $fqid = [string]$_.FullyQualifiedErrorId
        if ($fqid -notmatch 'NoMatchingEventsFound' -and $_.Exception.Message -notmatch 'No events were found|No se encontraron eventos') {
            $appErr = $_.Exception.Message
        }
    }

    $sysTrunc = ($sysEvents.Count -ge 60)
    $appTrunc = ($appEvents.Count -ge 60)
    $radar = ConvertFrom-StabilityEventRecords -SystemEvents $sysEvents -AppEvents $appEvents -Days $clampedDays
    if (($sysErr -or $appErr) -and $radar.Status -eq 'Healthy') {
        $radar.Status = 'Partial'
    }
    $radar | Add-Member -NotePropertyName 'SystemLogError' -NotePropertyValue $sysErr
    $radar | Add-Member -NotePropertyName 'ApplicationLogError' -NotePropertyValue $appErr
    $radar | Add-Member -NotePropertyName 'Truncated' -NotePropertyValue ($sysTrunc -or $appTrunc)
    $radar | Add-Member -NotePropertyName 'SystemLogTruncated' -NotePropertyValue $sysTrunc
    $radar | Add-Member -NotePropertyName 'ApplicationLogTruncated' -NotePropertyValue $appTrunc
    return $radar
}

function Get-RootCauseDiagnostics {
    param([int]$Days = 30)
    $boot = Get-BootDiagnostics
    $stability = Get-StabilityRadar -Days $Days
    $hasLogErr = (-not [string]::IsNullOrWhiteSpace([string]$stability.SystemLogError)) -or (-not [string]::IsNullOrWhiteSpace([string]$stability.ApplicationLogError))
    $headline = if ($stability.Status -eq 'Critical') {
        'Se detectaron eventos críticos recientes en Windows que requieren atención.'
    } elseif ($stability.Status -eq 'Warning') {
        'Se registraron avisos de estabilidad recientes (reinicios o bloqueos).'
    } elseif ($hasLogErr) {
        'Lectura parcial: uno o más registros de Windows no pudieron consultarse.'
    } else {
        "Sin incidentes críticos registrados en los últimos $Days días."
    }
    return [pscustomobject]@{
        Ok = $true
        Timestamp = (Get-Date).ToString('o')
        Status = $stability.Status
        Headline = $headline
        Boot = $boot
        Stability = $stability
    }
}
