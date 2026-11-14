# Each test process owns its DPAPI key, journals and scratch data.
function Initialize-TestEnvironment {
    $script:TestOriginalLocalAppData = $env:LOCALAPPDATA
    $script:TestSandbox = Join-Path $env:TEMP ('isometry_test_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $script:TestSandbox -ErrorAction Stop | Out-Null
    $env:LOCALAPPDATA = $script:TestSandbox
}
function Remove-TestEnvironment {
    $env:LOCALAPPDATA = $script:TestOriginalLocalAppData
    $resolved = [IO.Path]::GetFullPath($script:TestSandbox)
    $tempRoot = [IO.Path]::GetFullPath($env:TEMP).TrimEnd('\') + '\'
    if (-not $resolved.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase) -or (Split-Path $resolved -Leaf) -notlike 'isometry_test_*') { throw 'Unsafe test cleanup path' }
    Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction SilentlyContinue
}
