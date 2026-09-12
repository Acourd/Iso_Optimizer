# ISOMETRY Protocol

Native Windows optimization control center built with PowerShell 5.1 and WPF.

ISOMETRY is focused on gaming latency, explicit risk labels, protected reversibility, and a clean technical interface that stays close to Windows instead of acting like a generic one-click optimizer.

![ISOMETRY Control Center](docs/assets/isometry-control-center.png)

## Overview

| Area | What it does |
| --- | --- |
| Control Center | Shows system state, active profile, last action, and protection status. |
| Tweak Catalog | Groups 74 tweaks by category, risk, impact, and explanation. |
| Profiles | Includes Stable, Competitive, Experimental, and Creator / OBS. |
| Protection | Supports restore points, registry backups, journaled changes, and revert flows. |
| Tools | Includes history, favorites, DNS benchmark, cleaner, technical inspector, and impact report. |

## Quick Start

1. Download or open `ISO_Optimizer.exe`.
2. Accept the administrator prompt.
3. Choose a profile or select tweaks manually.
4. Press `CREATE BACKUP`.
5. Press `APPLY OPTIMIZATION`.
6. Use `REVERT SELECTION` or `REVERT ALL` when you want to undo changes.

If you downloaded the repository as a ZIP, extract it first and double-click `Start-ISOMETRY.cmd`.

## EXE vs Source

| Option | Best for | Notes |
| --- | --- | --- |
| `ISO_Optimizer.exe` | Normal usage | Packaged app with icon, UAC manifest, embedded source, presets, language strings, and resources. |
| `Start-ISOMETRY.cmd` | ZIP/source users | Double-click launcher for the PowerShell source. Useful when you do not want to type commands manually. |
| `IsometryProtocol.ps1` | Development and inspection | Runs the same WPF interface through PowerShell. It may look less polished in Windows search/task switching because it is script-hosted. |
| `build.ps1` | Rebuilding the executable | Regenerates `ISO_Optimizer.exe` from the source files. |
| `validate.ps1` | Quality checks | Verifies encoding, syntax, GUI construction, engine behavior, journal security, EXE/source parity, and profile integrity. |

Launch the extracted ZIP/source version:

```text
Start-ISOMETRY.cmd
```

Run from source:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\IsometryProtocol.ps1
```

Rebuild the executable:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

Optional custom icon:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -IconSource "C:\path\icon.png"
```

## Project Map

```text
ISO_Optimizer/
|-- ISO_Optimizer.exe       Standalone packaged app
|-- Start-ISOMETRY.cmd      Double-click source launcher
|-- IsometryProtocol.ps1    WPF interface and orchestration
|-- build.ps1               Executable builder
|-- validate.ps1            Project validation
|-- Engine/
|   |-- Core.ps1            Engine, journal, backup, utilities
|   |-- Catalog.ps1         Tweak catalog
|   |-- Locales.json        English and Spanish UI strings
|   |-- Lang.txt            Active language
|   `-- icon.png            Application icon
|-- Profiles/               Base presets
|-- tests/                  Security regression tests
`-- docs/assets/            README screenshots
```

## Validation

Run before publishing changes:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\validate.ps1
```

CI (GitHub Actions, `windows-latest`) rebuilds the EXE and runs the full validation on every push and pull request.

## Safety

ISOMETRY modifies Windows configuration. Review each risk label and create a backup before applying non-stable settings.

The reversion journal is treated as untrusted data: every mutation checks the tweak's exact contract (`Engine/Contracts.json`, generated from the catalog AST by `tools\New-JournalContracts.ps1`) before touching the system, so it can only write the registry paths, value names, services, or allowlisted actions the tweak declares. **Every** journal entry requires a machine-local HMAC signature plus an install identity and a one-time nonce (DPAPI-protected key; no plaintext fallback), and consumed entries are recorded as signed tombstones inside the journal itself — validated against a signed, versioned head (revision + content hash) so deleting or editing the journal is detected and healed from its `.bak`, or fails closed and blocks mutations. Registry, service, and command entries are all covered, replayed exports are rejected, and dynamic targets cannot reach devices that were not captured. The journal is durable: cross-process exclusive lock held for the whole snapshot → apply → rollback cycle, appended or replaced atomically, and recovered from interruption; if the signing key is missing while a journal exists, reads and new mutations are blocked instead of silently orphaned. Writes are transactional per tweak: each operation records its own previous state so re-applies roll back exactly what this call changed, every apply path (manual apply, Network Rescue, DNS utility) uses the same transaction, non-reversible actions (winsock reset) are journaled before executing, `PostSnapshot` actions journal a pending entry before mutating and recover the real delta after a crash, and certificate recovery only considers certificates enumerated from the official SST downloaded by that run — an incomplete snapshot blocks recovery instead of assuming nothing changed. Entries are kept for retry when compensation fails. Optional Authenticode signing: set `ISOMETRY_SIGN_PFX` (optionally `ISOMETRY_SIGN_PASSWORD`) before running `build.ps1`; the hash is computed after signing. CI validates the committed EXE byte-for-byte against the regenerated consolidated bundle, runs the journal/transaction suites, executes the packaged EXE headless when elevated to compare behavior, and release tags require a valid signature, publish the signed binary plus its SHA256, and run under a protected `release` environment with least-privilege, SHA-pinned actions.
