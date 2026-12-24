<p align="center">
  <img src="assets/isometry-aether-banner.svg" alt="ISOMETRY AETHER v5 — Clean-Room Windows Optimizer" width="100%" />
</p>

<p align="center">
  <strong>English</strong> &nbsp;·&nbsp; <a href="README.es.md">Español</a> &nbsp;·&nbsp; <a href="assets/trailer.html">Launch Trailer (1080p 60fps + Audio)</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-Windows%2010%20%2F%2011-0A0A10?style=flat-square&logo=windows&logoColor=C4B5FD" alt="Windows 10/11" />
  <img src="https://img.shields.io/badge/Stack-Rust%20%2B%20Tauri%20v2-0A0A10?style=flat-square&logo=rust&logoColor=C4B5FD" alt="Rust + Tauri v2" />
  <img src="https://img.shields.io/badge/Engine-77%20Tweaks%20%C2%B7%2081%20Contracts-0A0A10?style=flat-square&color=6D28D9" alt="77 Tweaks · 81 Contracts" />
  <img src="https://img.shields.io/badge/License-MIT-0A0A10?style=flat-square&color=8B5CF6" alt="MIT License" />
</p>

---

> **Precision tuning for Windows 10/11 — zero resident background processes, 100% clean-room synthesis, and 1-click transactional rollback.**

**ISOMETRY AETHER** is a single-use Windows optimizer built with **Rust + Tauri v2** and a cryptographically signed **PowerShell 5.1** transactional engine. Apply audited adjustments to power, graphics, network, input, and system services — then close the app completely with zero daemons, zero telemetry, and zero background footprint.

> **Why *AETHER*?** In classical physics, the *aether* represents the weightless, frictionless medium through which energy travels. That is the core principle of this project: strip away OS overhead, let your hardware breathe, and disappear with zero resident processes.

---

## What's Inside v5 AETHER

| Module | What it does for your PC |
| --- | --- |
| **Overview (`Resumen`)** | Live hardware dossier (CPU, GPU, RAM, multi-monitor Hz, Laptop/Desktop), real-time **System Status** readiness ring, 4 hardware-adaptive missions (*Competitive FPS*, *Balanced Daily*, *Streaming / OBS*, *Advanced Lab*), and 1-click per-game optimization for detected titles (`Riot / VALORANT`, `Steam`, `Epic`: IFEO CPU/I/O priority, DirectX high-performance dGPU, and FSO). |
| **Tweaks Catalog (`Ajustes`)** | **77 catalog tweaks** (2 informational, backed by **81 verified AST contracts**) in a 3-zone layout (category/risk sidebar, interactive switch list where active tweaks stay lit in purple and can be toggled off to revert, and a live impact Inspector) with batch apply/revert and real-time status updates. |
| **POWER FORGE (`Energía`)** | Clean-room native `powercfg` synthesizer (zero third-party `.pow` files) with 4 modes (*Competitive* with **Intel vs. AMD auto-detection**, *Thermal / Balanced*, *AMD Ryzen*, *Intel Core*), **Desktop vs. Laptop** selector, adaptive CPU controls (**Boost Mode**, **EPP CPPC2/HWP**, **Core Parking**), fixed **5% min CPU** safety invariant, collapsible AC vs. DC table, `.pow` export, **Installed Windows Power Plans hygiene manager** (1-click activate/delete with Windows Balanced protection), and 1-click restore. |
| **NIP FORGE (`Gráfica`)** | Interactive clean-room `.nip` XML synthesizer (RTX & GTX) imported via bundled open-source `NvidiaProfileInspector.exe`, with multi-monitor Hz selector and manual FPS cap (`FRL V3`), **Preferred GPU (Optimus — High-Performance NVIDIA Processor)**, GPU Power, V-Sync, Ultra Low Latency (`ULL`), Shader Cache, and Texture Filtering — plus 1-click native **NVAPI DRS** default restore (`System32\nvapi64.dll`) and safe **AMD Radeon** registry tweaks. |
| **System (`Sistema`)** | **Safety Vault** (Windows Restore Point creation + instant selection of applied tweaks for rollback) and native shortcuts to *Prepare Windows*. |
| **Command Palette (`Ctrl+K`)** | Instant keyboard navigation to any contract, mission, Power Forge mode, or Windows setting, with live `EN`/`ES` language switching, curated palettes, and Light/Dark native Mica backdrop. |

---

## Quick Start

1. **Download & extract the full portable ZIP** from [Releases](https://github.com/Acourd/Iso_Optimizer/releases) (`ISOMETRY-AETHER-*-win64-portable.zip`) — **keep `ISOMETRY_v5_AETHER.exe` inside its extracted folder** alongside `Engine/`, `Profiles/`, and `tools/` (do not move the `.exe` alone).
2. Run **`ISOMETRY_v5_AETHER.exe`** (embeds a UAC `requireAdministrator` manifest for seamless elevation).
   - *SmartScreen notice:* If a release build is unsigned, Windows Defender SmartScreen may show *"Windows protected your PC"*. You can verify the download checksum against the accompanying `.sha256` file (`Get-FileHash .\ISOMETRY-AETHER-*-win64-portable.zip -Algorithm SHA256`), or build from source below.
3. In **Overview**, review your detected hardware profile and create a **Restore Point** before applying your first batch.
4. Choose a hardware-adaptive mission or inspect contracts one by one in **Tweaks**; every mutation is recorded in an HMAC-signed `Journal.json` for exact 1-click rollback.
   - *Zero-surprise defaults:* **Daily Balanced** intentionally leaves **OneDrive**, **Xbox / Game Pass**, and **Action Center / Notifications** enabled. Sensitive trade-offs (like disabling Memory Integrity/HVCI or the optional Xbox/OneDrive Pack) show a clear warning dialog before applying.
5. In **Power**, use **POWER FORGE** to synthesize and activate a plan tuned to your CPU and form factor (or clean up duplicate Windows power plans in *Installed Power Plans* — deleting asks for confirmation first).
6. In **Graphics**, use **NIP FORGE** to forge and import a driver profile calibrated to your monitor refresh rate (or apply safe AMD Radeon tweaks).

> **Transparency Note:** No universal FPS gain is guaranteed; real-world results depend on the game engine, GPU, and hardware bottleneck. Comparison charts inside the app are parameter-based technical estimates, not live benchmarks. See [docs/Measurement-guide.md](docs/Measurement-guide.md) to benchmark before and after rigorously (PresentMon / 1% lows).

---

## Architecture & Project Layout

```text
Iso_Optimizer/
|-- ISOMETRY_v5_AETHER.exe     Native Rust + Tauri v2 executable (with UAC manifest)
|-- assets/
|   |-- isometry-aether-banner.svg  Animated 4-scene SVG header banner
|   `-- trailer.html                Interactive 1080p 60fps launch trailer (128 BPM audio + WebM export)
|-- ui-aether/
|   |-- frontend/              Cristal visionOS UI (HTML/CSS/JS, EN/ES, Light/Dark)
|   `-- src-tauri/             Rust <-> PowerShell 5.1 bridge, NVAPI DRS, NIP FORGE & POWER FORGE
|-- Engine/
|   |-- Core.ps1               Transactional engine, HMAC journal, backups & utilities
|   |-- Catalog.ps1            77 catalog tweaks (2 informational)
|   |-- Contracts.json         81 AST-generated contract entries (including 4 utility contracts)
|   |-- Planning.ps1           Policy validation & conflict detection
|   `-- Gaming.ps1             Game library detection (Riot, Steam, Epic)
|-- Profiles/
|   |-- NIP/                   Clean-room ISOMETRY_NVIDIA.nip & forged profiles
|   |-- Power/                 Exported .pow plans from POWER FORGE (local)
|   `-- *.json                 Preset missions (uso_general, gaming_competitivo, streaming, avanzado)
|-- tests/                     PowerShell engine regression & security suite
|-- tools/                     Support utilities (NvidiaProfileInspector, PresentMon, contract generator)
|-- validate.ps1               End-to-end engine & contract verification script
`-- docs/                      Benchmarking guide, architecture & security hardening notes
```

---

## Security & Transactional Engine

ISOMETRY modifies Windows configuration and treats its rollback journal as untrusted input:

- **Verified Contracts (`Engine/Contracts.json`):** Every mutation validates its exact AST-generated contract (`tools\New-JournalContracts.ps1`) before touching Windows, restricting writes to allowlisted registry paths, services, and actions.
- **HMAC + DPAPI Signed Journal:** Each journal entry requires a machine-local HMAC signature, installation identity, and one-time nonce (key protected via DPAPI, never stored in plaintext). Reverted entries record signed tombstones and validate against a versioned header (`Journal.json.head`) with `.bak` recovery or fail-closed halt on tampering.
- **Atomic Transactions with Exclusive Locking:** Every tweak snapshots its real prior state before mutating, holds a cross-process lock during `snapshot -> apply -> rollback`, and preserves pending entries for retry if compensation fails.
- **Rollback Scope & Transparency:** Catalog tweaks are recorded in the HMAC-signed `Journal.json` for exact 1-click rollback. Per-game optimizations snapshot exact prior registry values in `Profiles/GameBackups/*.json` before mutating. Direct synthesizer actions (**POWER FORGE** via native `powercfg` and **NIP FORGE** via clean-room UTF-16LE XML + bundled open-source `NvidiaProfileInspector.exe`) are restored directly via *Windows Balanced* and native `System32\nvapi64.dll` DRS defaults. Optional benchmarking uses bundled `PresentMon`.

---

## Development, Testing & Build

```powershell
# 1. Run Rust unit tests & Rust <-> PowerShell 5.1 integration bridge tests
cd ui-aether\src-tauri
cargo test

# 2. Build release executable (Rust + Tauri v2)
cargo build --release

# 3. Validate PowerShell engine, AST contracts & journal security
cd ..\..
powershell -NoProfile -ExecutionPolicy Bypass -File .\validate.ps1
```

---

## License & Third-Party Notices

Released under the [MIT License](LICENSE).

Bundled open-source utilities remain under their respective licenses:
- **NVIDIA Profile Inspector** (`tools/NvidiaProfileInspector/`) — MIT License © 2016 Orbmu2k ([LICENSE.txt](tools/NvidiaProfileInspector/LICENSE.txt)).
- **Intel PresentMon** (`tools/PresentMon/`) — see [LICENSE.txt](tools/PresentMon/LICENSE.txt).

> Additional documentation: [Measurement Guide](docs/Measurement-guide.md) · [Security Hardening](docs/Hardening-2026-10-28.md) · [Windows & Network Doctor](docs/Windows-red-3.1.md) · [Game Features](docs/Producto-3.0.md)
