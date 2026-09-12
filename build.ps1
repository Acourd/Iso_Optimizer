<#
  ISOMETRY Protocol build script.
  Produces ISO_Optimizer.exe from the local PowerShell/WPF source.
  Requirements: Windows PowerShell 5.1 and .NET Framework csc.exe.
#>

param(
    [string]$IconSource = ''
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$buildFailed = $false
$logFile = Join-Path $root 'build.log'
$consolidatedPath = Join-Path $root 'IsometryProtocol.consolidated.ps1'
$icoPath = Join-Path $root 'icon.ico'
$manifestPath = Join-Path $root 'app.manifest'
$csPath = Join-Path $root 'Program.cs'

function Write-BuildLog {
    param(
        [string]$Message,
        [string]$Level = 'INFO'
    )
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Add-Content -Path $logFile -Value $line -Encoding UTF8
    $color = @{ INFO='Gray'; OK='Green'; WARN='Yellow'; ERROR='Red' }[$Level]
    if (-not $color) { $color = 'Gray' }
    Write-Host $line -ForegroundColor $color
}

function Convert-ImageToIcon {
    param(
        [string]$PngPath,
        [string]$OutPath
    )
    $icoStream = New-Object System.IO.FileStream($OutPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
    $pngStream = New-Object System.IO.FileStream($PngPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    $writer = New-Object System.IO.BinaryWriter($icoStream)
    try {
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]1)
        $writer.Write([byte]0)
        $writer.Write([byte]0)
        $writer.Write([byte]0)
        $writer.Write([byte]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]32)
        $writer.Write([uint32]$pngStream.Length)
        $writer.Write([uint32]22)
        $pngStream.CopyTo($icoStream)
    } finally {
        $writer.Close()
        $pngStream.Close()
        $icoStream.Close()
    }
}

try {
    if (Test-Path $logFile) { Remove-Item -LiteralPath $logFile -Force }
    Write-BuildLog 'Starting ISO_Optimizer.exe build.'

    $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    if (-not (Test-Path $csc)) {
        $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
    }
    if (-not (Test-Path $csc)) {
        throw 'csc.exe was not found. .NET Framework 4.x is required.'
    }
    Write-BuildLog "C# compiler: $csc" 'OK'

    $sma = $null
    try { $sma = [System.Reflection.Assembly]::LoadWithPartialName('System.Management.Automation').Location } catch {}
    if (-not $sma -or -not (Test-Path $sma)) {
        $sma = Join-Path $PSHOME 'System.Management.Automation.dll'
    }
    if (-not (Test-Path $sma)) {
        throw 'System.Management.Automation.dll was not found.'
    }
    Write-BuildLog "PowerShell assembly: $sma" 'OK'

    if ($IconSource) {
        if (-not (Test-Path $IconSource)) {
            throw "IconSource does not exist: $IconSource"
        }
        Add-Type -AssemblyName System.Drawing
        $image = $null
        try {
            try {
                $icon = New-Object System.Drawing.Icon($IconSource, 256, 256)
                $image = $icon.ToBitmap()
                $icon.Dispose()
            } catch {
                $image = [System.Drawing.Image]::FromFile($IconSource)
            }
            $target = Join-Path $root 'Engine\icon.png'
            if (Test-Path $target) { Remove-Item -LiteralPath $target -Force }
            $image.Save($target, [System.Drawing.Imaging.ImageFormat]::Png)
            Write-BuildLog "Updated Engine\icon.png from IconSource." 'OK'
        } finally {
            if ($image) { $image.Dispose() }
        }
    }

    $pngPath = Join-Path $root 'Engine\icon.png'
    if (-not (Test-Path $pngPath)) { throw 'Engine\icon.png was not found.' }
    $iconBase64 = [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($pngPath))

    $localesPath = Join-Path $root 'Engine\Locales.json'
    if (-not (Test-Path $localesPath)) { throw 'Engine\Locales.json was not found.' }
    $localesEscaped = (Get-Content $localesPath -Raw -Encoding UTF8).Replace("'", "''")

    $contractsPath = Join-Path $root 'Engine\Contracts.json'
    if (-not (Test-Path $contractsPath)) { throw 'Engine\Contracts.json was not found (run tools\New-JournalContracts.ps1).' }
    $contractsEscaped = (Get-Content $contractsPath -Raw -Encoding UTF8).Replace("'", "''")

    $presets = @('uso_general.json','gaming_competitivo.json','streaming.json','avanzado.json')
    $presetsHash = '@{'
    foreach ($preset in $presets) {
        $presetPath = Join-Path $root "Profiles\$preset"
        if (-not (Test-Path $presetPath)) { throw "Missing preset: $presetPath" }
        $jsonEscaped = (Get-Content $presetPath -Raw -Encoding UTF8).Replace("'", "''")
        $presetsHash += "`n    '$preset' = @(ConvertFrom-Json '$jsonEscaped')"
    }
    $presetsHash += "`n}"

    $header = @"
# ============================================================================
# ISOMETRY Protocol consolidated release.
# Generated by build.ps1.
# ============================================================================
`$script:IsConsolidated = `$true
`$script:EmbeddedIconBase64 = '$iconBase64'
`$script:EmbeddedLocalesJson = '$localesEscaped'
`$script:EmbeddedContractsJson = '$contractsEscaped'
`$script:EmbeddedPresets = $presetsHash

"@

    $coreCode = Get-Content (Join-Path $root 'Engine\Core.ps1') -Raw -Encoding UTF8
    $catalogCode = Get-Content (Join-Path $root 'Engine\Catalog.ps1') -Raw -Encoding UTF8
    $protocolCode = Get-Content (Join-Path $root 'IsometryProtocol.ps1') -Raw -Encoding UTF8
    $protocolCode = $protocolCode -replace '(?m)^\s*\.\s*"\$PSScriptRoot\\Engine\\Core\.ps1"', '# . "$PSScriptRoot\Engine\Core.ps1"'
    $protocolCode = $protocolCode -replace '(?m)^\s*\.\s*"\$PSScriptRoot\\Engine\\Catalog\.ps1"', '# . "$PSScriptRoot\Engine\Catalog.ps1"'
    $protocolCode = $protocolCode -replace '(?m)^if \(-not \(Test-Admin\) -and \$env:ISOMETRIA_NOSHOW', 'if (-not $script:IsConsolidated -and -not (Test-Admin) -and $env:ISOMETRIA_NOSHOW'

    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText($consolidatedPath, ($header + "`n" + $coreCode + "`n" + $catalogCode + "`n" + $protocolCode), $utf8Bom)
    Write-BuildLog 'Generated consolidated PowerShell script.' 'OK'

    Convert-ImageToIcon -PngPath $pngPath -OutPath $icoPath
    Write-BuildLog 'Generated temporary icon.ico.' 'OK'

    $manifest = @'
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v2">
    <security>
      <requestedPrivileges xmlns="urn:schemas-microsoft-com:asm.v3">
        <requestedExecutionLevel level="requireAdministrator" uiAccess="false" />
      </requestedPrivileges>
    </security>
  </trustInfo>
</assembly>
'@
    [System.IO.File]::WriteAllText($manifestPath, $manifest, [System.Text.Encoding]::UTF8)

    $program = @'
using System;
using System.IO;
using System.Text;
using System.Reflection;
using System.Windows.Forms;
using System.Management.Automation;
using System.Management.Automation.Runspaces;

namespace IsometryProtocol
{
    class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            try
            {
                string scriptContent;
                Assembly assembly = Assembly.GetExecutingAssembly();
                using (Stream stream = assembly.GetManifestResourceStream("script.ps1"))
                {
                    if (stream == null) throw new Exception("Embedded script.ps1 was not found.");
                    using (StreamReader reader = new StreamReader(stream, Encoding.UTF8))
                    {
                        scriptContent = reader.ReadToEnd();
                    }
                }

                Runspace runspace = RunspaceFactory.CreateRunspace();
                runspace.ApartmentState = System.Threading.ApartmentState.STA;
                runspace.ThreadOptions = PSThreadOptions.UseCurrentThread;
                runspace.Open();

                using (PowerShell ps = PowerShell.Create())
                {
                    ps.Runspace = runspace;
                    ps.AddScript(scriptContent);
                    if (args != null)
                    {
                        foreach (string arg in args) ps.AddArgument(arg);
                    }
                    ps.Invoke();
                    if (ps.HadErrors)
                    {
                        StringBuilder sb = new StringBuilder();
                        sb.AppendLine("PowerShell execution errors:");
                        foreach (var err in ps.Streams.Error) sb.AppendLine(err.ToString());
                        File.WriteAllText("ISO_Error.txt", sb.ToString());
                        return 1;
                    }
                }

                runspace.Close();
                return 0;
            }
            catch (Exception ex)
            {
                try { File.WriteAllText("ISO_Error.txt", ex.ToString()); } catch {}
                MessageBox.Show("Error starting ISO Optimizer:\n\n" + ex.Message, "ISO Optimizer Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }
    }
}
'@
    [System.IO.File]::WriteAllText($csPath, $program, [System.Text.Encoding]::UTF8)

    $exePath = Join-Path $root 'ISO_Optimizer.exe'
    if (Test-Path $exePath) { Remove-Item -LiteralPath $exePath -Force }

    $cscArgs = @(
        '/target:winexe',
        '/optimize+',
        "/win32icon:`"$icoPath`"",
        "/win32manifest:`"$manifestPath`"",
        "/resource:`"$consolidatedPath`",script.ps1",
        '/reference:"System.dll"',
        '/reference:"System.Windows.Forms.dll"',
        '/reference:"System.Drawing.dll"',
        "/reference:`"$sma`"",
        "/out:`"$exePath`"",
        "`"$csPath`""
    )

    $process = Start-Process -FilePath $csc -ArgumentList $cscArgs -NoNewWindow -PassThru -Wait
    if ($process.ExitCode -ne 0) {
        throw "csc.exe failed with exit code $($process.ExitCode)."
    }
    if (-not (Test-Path $exePath)) {
        throw 'Build completed but ISO_Optimizer.exe was not created.'
    }

    $size = (Get-Item $exePath).Length
    Write-BuildLog "Build complete: ISO_Optimizer.exe ($size bytes)." 'OK'

    # Firma Authenticode opcional. Para firmar:
    #   $env:ISOMETRY_SIGN_PFX='C:\ruta\cert.pfx'; $env:ISOMETRY_SIGN_PASSWORD='...'
    if ($env:ISOMETRY_SIGN_PFX) {
        if (-not (Test-Path $env:ISOMETRY_SIGN_PFX)) {
            throw "ISOMETRY_SIGN_PFX no existe: $($env:ISOMETRY_SIGN_PFX)"
        }
        $signtool = (Get-Command signtool.exe -ErrorAction SilentlyContinue).Source
        if (-not $signtool) { $signtool = (Get-Command 'C:\Program Files (x86)\Windows Kits\10\bin\x64\signtool.exe' -ErrorAction SilentlyContinue).Source }
        if (-not $signtool) { throw 'signtool.exe no encontrado (instala Windows SDK o anade signtool al PATH).' }
        $signArgs = @('sign', '/fd', 'sha256', '/td', 'sha256', '/tr', 'http://timestamp.digicert.com', '/f', $env:ISOMETRY_SIGN_PFX)
        if ($env:ISOMETRY_SIGN_PASSWORD) { $signArgs += @('/p', $env:ISOMETRY_SIGN_PASSWORD) }
        $signArgs += $exePath
        & $signtool @signArgs
        if ($LASTEXITCODE -ne 0) { throw "signtool fallo con codigo $LASTEXITCODE." }
        $sig = Get-AuthenticodeSignature -FilePath $exePath
        if ($sig.Status -ne 'Valid') { throw "La firma no es valida: $($sig.Status) $($sig.StatusMessage)" }
        Write-BuildLog "ISO_Optimizer.exe firmado (Authenticode, $($sig.SignerCertificate.Subject))." 'OK'
    } else {
        Write-BuildLog 'Sin firma Authenticode (define ISOMETRY_SIGN_PFX para firmar).' 'WARN'
    }

    # Hash del artefacto FINAL (despues de firmar): lo que se publica es lo que se hashea.
    $hash = (Get-FileHash -Path $exePath -Algorithm SHA256).Hash
    $size = (Get-Item $exePath).Length
    Write-BuildLog "Final artifact: ISO_Optimizer.exe ($size bytes)."
    Write-BuildLog "SHA256: $hash"
} catch {
    $buildFailed = $true
    $message = $_.Exception.Message
    Write-BuildLog "Build failed: $message" 'ERROR'
    try { Set-Content -Path (Join-Path $root 'build_error.log') -Value ($_ | Out-String) -Encoding UTF8 } catch {}
} finally {
    foreach ($tmp in @($consolidatedPath, $icoPath, $manifestPath, $csPath)) {
        if ($tmp -and (Test-Path $tmp)) {
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        }
    }
    Write-BuildLog 'Temporary build files cleaned.'
    if ($buildFailed) { exit 1 }
}
