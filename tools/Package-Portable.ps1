<#
  Creates a self-contained portable ZIP for ISOMETRY AETHER v5.
  Includes ISOMETRY_v5_AETHER.exe plus required runtime directories
  (Engine, Profiles, Tools) while excluding local user state.
#>
[CmdletBinding()]
param(
    [string]$Version = '5.0.0',
    [string]$OutputDir = 'dist'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$safeVer = ($Version -replace '[^A-Za-z0-9._-]', '')
if (-not $safeVer) { throw 'Invalid version string.' }

$exePath = Join-Path $root 'ISOMETRY_v5_AETHER.exe'
if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
    throw "Missing executable: $exePath"
}

$outFull = if ([System.IO.Path]::IsPathRooted($OutputDir)) { $OutputDir } else { Join-Path $root $OutputDir }
$stageRoot = Join-Path $outFull "_stage_ISOMETRY_AETHER_$safeVer"
$zipName = "ISOMETRY-AETHER-$safeVer-win64-portable.zip"
$zipPath = Join-Path $outFull $zipName
$shaPath = "$zipPath.sha256"

if (Test-Path -LiteralPath $stageRoot) { Remove-Item -LiteralPath $stageRoot -Recurse -Force }
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
if (Test-Path -LiteralPath $shaPath) { Remove-Item -LiteralPath $shaPath -Force }

New-Item -ItemType Directory -Path $stageRoot -Force | Out-Null

# Core executable & root docs
Copy-Item -LiteralPath $exePath -Destination $stageRoot -Force
foreach ($doc in @('README.md', 'README.es.md', 'LICENSE')) {
    $src = Join-Path $root $doc
    if (Test-Path -LiteralPath $src -PathType Leaf) {
        Copy-Item -LiteralPath $src -Destination $stageRoot -Force
    }
}
$fontOfl = Join-Path $root 'ui-aether\frontend\fonts\OFL.txt'
if (Test-Path -LiteralPath $fontOfl -PathType Leaf) {
    $noticesDst = Join-Path $stageRoot 'THIRD_PARTY_NOTICES'
    New-Item -ItemType Directory -Path $noticesDst -Force | Out-Null
    Copy-Item -LiteralPath $fontOfl -Destination (Join-Path $noticesDst 'PlusJakartaSans-OFL.txt') -Force
}

# Engine/ (exclude local runtime keys/theme)
$engineDst = Join-Path $stageRoot 'Engine'
New-Item -ItemType Directory -Path $engineDst -Force | Out-Null
Get-ChildItem -LiteralPath (Join-Path $root 'Engine') -File | Where-Object {
    $_.Name -notin @('journal.key', 'Theme.txt')
} | ForEach-Object {
    Copy-Item -LiteralPath $_.FullName -Destination $engineDst -Force
}

# Profiles/ (only curated presets and official clean-room NIP)
$profDst = Join-Path $stageRoot 'Profiles'
$nipDst = Join-Path $profDst 'NIP'
New-Item -ItemType Directory -Path $nipDst -Force | Out-Null
foreach ($preset in @('uso_general.json', 'gaming_competitivo.json', 'streaming.json', 'avanzado.json')) {
    $src = Join-Path (Join-Path $root 'Profiles') $preset
    if (Test-Path -LiteralPath $src -PathType Leaf) {
        Copy-Item -LiteralPath $src -Destination $profDst -Force
    }
}
$officialNip = Join-Path $root 'Profiles\NIP\ISOMETRY_NVIDIA.nip'
if (Test-Path -LiteralPath $officialNip -PathType Leaf) {
    Copy-Item -LiteralPath $officialNip -Destination $nipDst -Force
}

# Tools/ runtime helpers (exclude build/dev-only scripts)
foreach ($toolDir in @('NvidiaProfileInspector', 'PresentMon')) {
    $srcDir = Join-Path (Join-Path $root 'Tools') $toolDir
    if (Test-Path -LiteralPath $srcDir -PathType Container) {
        $dstDir = Join-Path (Join-Path $stageRoot 'tools') $toolDir
        New-Item -ItemType Directory -Path $dstDir -Force | Out-Null
        Copy-Item -Path (Join-Path $srcDir '*') -Destination $dstDir -Recurse -Force
    }
}

# Compress and verify required layout
Compress-Archive -Path (Join-Path $stageRoot '*') -DestinationPath $zipPath -CompressionLevel Optimal -Force
Remove-Item -LiteralPath $stageRoot -Recurse -Force

$hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash
"$hash  $zipName" | Out-File -FilePath $shaPath -Encoding ascii

# Sanity-check required files inside the generated archive
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
try {
    $entries = @($archive.Entries | ForEach-Object { $_.FullName -replace '\\', '/' })
    $required = @(
        'ISOMETRY_v5_AETHER.exe',
        'Engine/Core.ps1',
        'Engine/Contracts.json',
        'Engine/Catalog.ps1',
        'Profiles/uso_general.json',
        'Profiles/NIP/ISOMETRY_NVIDIA.nip',
        'tools/NvidiaProfileInspector/nvidiaProfileInspector.exe',
        'tools/NvidiaProfileInspector/LICENSE.txt',
        'tools/PresentMon/PresentMon-2.6.0-x64.exe',
        'LICENSE'
    )
    foreach ($req in $required) {
        if ($req -notin $entries) {
            throw "Portable ZIP missing required entry: $req"
        }
    }
} finally {
    $archive.Dispose()
}

$sizeMb = [math]::Round((Get-Item -LiteralPath $zipPath).Length / 1MB, 2)
Write-Host "[OK] Created $zipPath ($sizeMb MB)"
Write-Host "[OK] SHA256: $hash"
