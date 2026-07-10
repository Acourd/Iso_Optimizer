# ISOMETRY Protocol

ISOMETRY Protocol is a Windows latency optimizer focused on competitive gaming. It uses Windows PowerShell 5.1 and native WPF, with no external runtime dependencies.

PowerShell 5.1 is the scripting/runtime layer used by the optimizer engine. WPF is the native Windows UI framework used to render the graphical interface.

The project is designed to be auditable, reversible, and explicit about risk. Every supported system change is routed through the engine helpers so ISOMETRY can keep a protected reversal register.

## Highlights

- Control Center with system state, active profile, and last action.
- 68 tweaks organized by category and risk level.
- Protected reversal register for applied changes.
- Restore point and registry backup flow.
- History, favorites, presets, technical inspector, DNS benchmark, cleaner, impact report, and maintenance tools.
- Spanish and English UI.

## Recommended Usage

For normal users, run the packaged executable:

```text
ISO_Optimizer.exe
```

The executable includes:

- a Windows application icon;
- an administrator manifest, so Windows asks for UAC elevation;
- the PowerShell source embedded inside the executable;
- embedded presets, localization strings, and icon resources.

## Source Usage

Developers can also run the PowerShell source directly:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\IsometryProtocol.ps1
```

This launches the same WPF interface, but through the PowerShell host. It is useful for development, inspection, debugging, and validating source changes. It can look less polished in Windows search/task switching because Windows treats it as a PowerShell-hosted script instead of a packaged application.

## Build

Use this only when you want to regenerate `ISO_Optimizer.exe` from the source files:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

Optional custom icon source:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -IconSource "C:\path\icon.png"
```

## Basic Flow

1. Run `ISO_Optimizer.exe`.
2. Accept the administrator prompt.
3. Choose a preset or select tweaks manually.
4. Use `CREATE BACKUP` if you want a restore point and registry backup.
5. Press `APPLY OPTIMIZATION`.
6. Use `REVERT SELECTION` or `REVERT ALL` if you need to undo changes.

## Presets

- `STABLE`: conservative settings.
- `COMPETITIVE`: main latency/performance profile.
- `EXPERIMENTAL`: higher-risk or lower-certainty settings.
- `CREATOR / OBS`: available in the actions menu.

## Project Structure

```text
ISO_Optimizer/
|-- ISO_Optimizer.exe       Standalone executable
|-- IsometryProtocol.ps1    WPF GUI and orchestration source
|-- build.ps1               Build script for ISO_Optimizer.exe
|-- validate.ps1            Integrity validation
|-- Engine/
|   |-- Core.ps1            Engine, journal, backup, helpers, utilities
|   |-- Catalog.ps1         Tweak catalog
|   |-- Locales.json        ES/EN UI strings
|   |-- Lang.txt            Active language
|   `-- icon.png            Application icon
|-- Profiles/               Base presets
`-- docs/                   Agent and maintenance documentation
```

## Validation

Run after every code change:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\validate.ps1
```

The validation checks UTF-8 BOM, PowerShell syntax, GUI construction, reversal engine behavior, and profile integrity.

## Safety Note

ISOMETRY modifies Windows configuration. Review the risk labels and create a backup before applying non-stable settings.
