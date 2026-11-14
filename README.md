# ISOMETRY Protocol

Versión de desarrollo: **3.1**. [Windows, navegación y Doctor de red](docs/Windows-red-3.1.md) · [Funciones de juego](docs/Producto-3.0.md) · [Comparación con la competencia](docs/Competencia-3.0.md).

Centro de juego y optimización para Windows con biblioteca local, preparación por juego, sesiones temporales y mediciones de tiempos de cuadro. PowerShell 5.1 / WPF.

![ISOMETRY 3.0](docs/assets/isometry-control-center.png)

## Qué puedes hacer

| Área | Función |
| --- | --- |
| Inicio | Accesos a gráficos, pantalla, inicio de aplicaciones, descargas, Modo Juego y energía; objetivos y biblioteca. |
| Biblioteca | Detectar Steam/Epic, añadir un ejecutable local y preparar o abrir un juego. |
| Sesión | Ceder prioridad de aplicaciones elegidas y cambiar energía temporalmente; recuperar al terminar. |
| Ajustes del juego | Revisar y guardar gráficos en formatos iniciales compatibles de KovaaK’s/Fortnite; respaldo y restauración. |
| Rendimiento | Capturar con PresentMon incluido o importar CSV y comparar FPS, 1% bajo y p99. |
| Optimizar Windows | Catálogo avanzado, planes revisables, perfiles y recuperación del journal. |
| Doctor de red | Estado de adaptadores, respuesta de router/destino, comparación DNS y cambios recuperables en el adaptador elegido. |
| Herramientas | Mantenimiento, historial, favoritos y diagnóstico local. |

## Empezar

1. Extrae el ZIP completo y abre ISO_Optimizer.exe. Conserva tools junto al EXE para las capturas.
2. Analiza el equipo y elige un objetivo. La aplicación no aplica ajustes durante el análisis.
3. Selecciona un juego de la biblioteca o añade su ejecutable.
4. Revisa las aplicaciones de fondo y la opción de energía. «Preparar y jugar» inicia la sesión temporal.
5. Para medir, declara la escena y los ajustes, elige el proceso abierto y captura una referencia o sesión. Repite bajo condiciones equivalentes.
6. «Terminar y restaurar» recupera los cambios de la sesión. Los ajustes gráficos tienen su propia restauración con el juego cerrado.
7. Los cambios persistentes de Windows se revisan y aplican desde Optimizar Windows.

Lee la [guía de medición](docs/Measurement-guide.md). No se ha certificado una mejora de FPS ni compatibilidad general con juegos. La validación actual usa pruebas aisladas y capturas de la interfaz; la certificación de hardware/VM y la firma de distribución siguen pendientes.

Desde fuentes, puedes abrir Start-ISOMETRY.cmd.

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
|   |-- Presentation.ps1    Frozen brushes and indexed display snapshots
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

## Hardening update — 2026-10-28

See [technical changes and validation limits](docs/Hardening-2026-10-28.md). This build adds complete catalog simulation, isolated test keys, real reverse-order recovery across overlapping tweaks, checked registry/service restoration, corrected power actions, safer cleanup and explicit UI states. Preset buttons select settings; applying them is a separate action.

The status dashboard checks recorded registry and service values. Native commands are checked by exit codes; hardware performance and driver compatibility require separate disposable-system testing.
