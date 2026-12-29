<p align="center">
  <img src="assets/isometry-aether-banner.svg" alt="ISOMETRY AETHER v5 — Windows optimizer that closes cleanly" width="100%" />
</p>

<p align="center">
  <strong>English</strong> &nbsp;·&nbsp; <a href="README.es.md">Español</a> &nbsp;·&nbsp; <a href="assets/trailer.html">Trailer (1080p 60fps)</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011-0A0A10?style=flat-square&logo=windows&logoColor=C4B5FD" alt="Windows 10/11" />
  <img src="https://img.shields.io/badge/Rust%20%2B%20Tauri%20v2-Desktop-0A0A10?style=flat-square&logo=rust&logoColor=C4B5FD" alt="Rust + Tauri v2" />
  <img src="https://img.shields.io/badge/77%20Tweaks%20%C2%B7%2081%20Contracts-Reversible-0A0A10?style=flat-square&color=6D28D9" alt="77 Tweaks · 81 Contracts" />
  <img src="https://img.shields.io/badge/License-MIT-0A0A10?style=flat-square&color=8B5CF6" alt="MIT License" />
</p>

<p align="center">
  <img src="assets/previews/trailer_en.webp" alt="ISOMETRY AETHER PULSE launch trailer (animated preview)" width="100%" />
</p>

---

Most Windows optimizers ask you to leave a service running in the background, disable features you actually use, and hope nothing breaks.

**ISOMETRY AETHER** takes the opposite approach. You open it once, pick only the tweaks you understand and want, apply them, and close the app. Nothing stays running in the tray, nothing phones home, and every catalog tweak is saved in a signed rollback journal so you can undo it in one click.

It runs as a portable folder built with **Rust + Tauri v2** on top of a **PowerShell 5.1** engine.

---

## Try it in under two minutes

1. Grab the portable ZIP (`ISOMETRY-AETHER-*-win64-portable.zip`) from [Releases](https://github.com/Acourd/Iso_Optimizer/releases) and **extract the whole folder**. Keep `ISOMETRY_v5_AETHER.exe` next to `Engine/`, `Profiles/`, and `tools/`.
2. Launch **`ISOMETRY_v5_AETHER.exe`** (it asks for Administrator rights via UAC).
   - *About SmartScreen:* If a release is unsigned, Windows will show *"Windows protected your PC"*. You can verify the ZIP with its `.sha256` file (`Get-FileHash .\ISOMETRY-AETHER-*-win64-portable.zip -Algorithm SHA256`) or build it yourself below.
3. Click **Restore point** on the Overview screen before changing anything.
4. Pick a mission that fits how you use your PC, or review individual tweaks in **Tweaks** and toggle only what you want.

> **Fair warning on presets:** **Daily Balanced** leaves **OneDrive**, **Xbox / Game Pass**, and **Action Center / Notifications** working normally. Tweaks that trade security or features for performance (like Memory Integrity/HVCI or the optional Xbox/OneDrive pack) warn you with a confirmation dialog before applying.

---

## What you get inside

| Tab | What it actually does |
| --- | --- |
| **Overview** | Detects your CPU, GPU, RAM, monitor refresh rate, and whether you're on a laptop or desktop. Offers 4 starting missions (*Competitive FPS*, *Daily Balanced*, *Streaming / OBS*, *Advanced Lab*) and detects installed games (`Riot / VALORANT`, `Steam`, `Epic`) for per-game GPU and priority setup. |
| **Tweaks** | **77 catalog tweaks** (2 informational, backed by **81 AST-checked contracts**). Filter by category or risk, read what each change does before touching it, see what is already active, and apply or revert in batches. |
| **Power (`POWER FORGE`)** | Builds a clean power plan directly with Windows `powercfg` (no random third-party `.pow` files). Adapts to **AMD Ryzen** or **Intel Core** and **Desktop vs. Laptop** (separate AC/battery rules, 5% minimum CPU). Also lets you clean up duplicate power plans while protecting *Windows Balanced*. |
| **Graphics (`NIP FORGE`)** | Generates clean `.nip` profiles for RTX & GTX using the bundled open-source `NvidiaProfileInspector.exe` — refresh-rate aware FPS cap, Preferred GPU (Optimus), power mode, V-Sync, Low Latency, and Shader Cache — with 1-click NVAPI default restore (`System32\nvapi64.dll`). For **AMD Radeon**, includes safe reversible toggles to turn off Chill, Boost, and Adrenalin telemetry/animations (leaving ULPS untouched unless you opt in under Tweaks). |
| **System** | **Safety Vault** for creating a Windows Restore Point and selecting active tweaks to roll back, plus shortcuts to native Windows settings. |
| **Command Palette (`Ctrl+K`)** | Jump straight to any tweak, mission, or setting. Switch between **English / Spanish**, light/dark mode, and color palettes without restarting. |

---

## Honest expectations

No optimizer magically doubles FPS on every machine. Gains depend on your game, GPU, thermals, and where your bottleneck actually sits. The comparison bars inside the app are parameter-based estimates, not live benchmarks. If you want real before/after numbers, follow [docs/Measurement-guide.md](docs/Measurement-guide.md) (PresentMon and 1% lows).

---

## How rollback and safety work

ISOMETRY treats your PC's rollback log as untrusted input:

- **Contract allowlist (`Engine/Contracts.json`):** Every tweak is checked against its AST-generated contract (`tools\New-JournalContracts.ps1`) before writing to Windows.
- **Signed journal (`Journal.json`):** Entries carry a machine-local HMAC signature, install ID, and one-time nonce protected with Windows DPAPI. Reverted entries become signed tombstones, with `.bak` recovery and fail-closed halt if tampered with.
- **Per-action rollback boundaries:** Catalog tweaks revert through `Journal.json`. Per-game settings back up prior registry values to `Profiles/GameBackups/*.json` first (keeping the backup if any restore step fails). `POWER FORGE` reverts via *Windows Balanced*, and `NIP FORGE` restores factory driver defaults via `System32\nvapi64.dll`.

---

## Build from source & run tests

```powershell
# Rust unit tests & PowerShell bridge (no Administrator required)
cd ui-aether\src-tauri
cargo test

# Release executable (embeds UAC requireAdministrator + strict CSP)
cargo build --release

# Engine, contracts, journal security & syntax checks
cd ..\..
powershell -NoProfile -ExecutionPolicy Bypass -File .\validate.ps1

# Build a clean portable ZIP in dist/
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Package-Portable.ps1 -Version 5.0.0
```

---

## License & credits

ISOMETRY AETHER is released under the [MIT License](LICENSE).

Bundled third-party components keep their original licenses:
- **NVIDIA Profile Inspector** (`tools/NvidiaProfileInspector/`) — MIT License © 2016 Orbmu2k ([LICENSE.txt](tools/NvidiaProfileInspector/LICENSE.txt))
- **Intel PresentMon** (`tools/PresentMon/`) — MIT License © 2017–2024 Intel Corporation ([LICENSE.txt](tools/PresentMon/LICENSE.txt))
- **Plus Jakarta Sans** (`ui-aether/frontend/fonts/`) — SIL Open Font License 1.1 © 2020 The Plus Jakarta Sans Project Authors ([OFL.txt](ui-aether/frontend/fonts/OFL.txt))

---

<p align="center">
  <a href="docs/Measurement-guide.md">Measurement Guide</a> &nbsp;·&nbsp;
  <a href="docs/Hardening-2026-10-28.md">Security Notes (v2)</a> &nbsp;·&nbsp;
  <a href="docs/Windows-red-3.1.md">Network &amp; Windows (v3)</a> &nbsp;·&nbsp;
  <a href="docs/Producto-3.0.md">Game Features (v3)</a>
</p>
