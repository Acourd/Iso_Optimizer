<p align="center">
  <img src="assets/isometry-aether-banner.svg" alt="ISOMETRY AETHER v5 — Optimizador Clean-Room para Windows" width="100%" />
</p>

<p align="center">
  <a href="README.md">English</a> &nbsp;·&nbsp; <strong>Español</strong> &nbsp;·&nbsp; <a href="assets/trailer.html">Tráiler de lanzamiento (1080p 60fps + Audio)</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Plataforma-Windows%2010%20%2F%2011-0A0A10?style=flat-square&logo=windows&logoColor=C4B5FD" alt="Windows 10/11" />
  <img src="https://img.shields.io/badge/Stack-Rust%20%2B%20Tauri%20v2-0A0A10?style=flat-square&logo=rust&logoColor=C4B5FD" alt="Rust + Tauri v2" />
  <img src="https://img.shields.io/badge/Motor-77%20Ajustes%20%C2%B7%2081%20Contratos-0A0A10?style=flat-square&color=6D28D9" alt="77 Ajustes · 81 Contratos" />
  <img src="https://img.shields.io/badge/Licencia-MIT-0A0A10?style=flat-square&color=8B5CF6" alt="Licencia MIT" />
</p>

---

> **Ajuste de precisión para Windows 10/11 — cero procesos residentes, 100% clean-room y rollback transaccional en 1 clic.**

**ISOMETRY AETHER** es un optimizador de un solo uso para Windows construido con **Rust + Tauri v2** y un motor transaccional firmado en **PowerShell 5.1**. Aplica cambios auditados sobre energía, gráficos, red, entrada y servicios del sistema, y luego se cierra por completo sin dejar servicios ni telemetría corriendo en segundo plano.

> **¿Por qué *AETHER*?** En física clásica, el *éter* (*aether*) representa el medio ligero y sin fricción por el que viaja la energía. Ese es el principio del proyecto: quitar sobrecarga del sistema, dejar que tu hardware respire y desaparecer sin procesos residentes.

---

## Qué incluye v5 AETHER

| Módulo | Qué hace por tu equipo |
| --- | --- |
| **Resumen** | Diagnóstico en vivo de hardware (CPU, GPU, RAM, Hz de monitores, Laptop/Desktop), anillo de **Estado del Sistema** actualizado en tiempo real, 4 misiones adaptativas al hardware (*Competitivo FPS*, *Equilibrado Diario*, *Streaming / OBS*, *Laboratorio Avanzado*) y optimizador en 1 clic por juego detectado (`Riot / VALORANT`, `Steam`, `Epic`: prioridad CPU+I/O IFEO, GPU dedicada DirectX y FSO). |
| **Ajustes (3 zonas)** | **77 ajustes de catálogo** (2 informativos, respaldados por **81 contratos AST**) con barra lateral por categorías y filtros de riesgo (`Seguro`, `Medio`, `Avanzado`, `Peligro`, `Solo pendientes`), interruptores visuales donde los ajustes ya activos permanecen encendidos en morado (y se pueden apagar para revertir), Inspector detallado de impacto y ejecución por lote o individual con reversión exacta. |
| **POWER FORGE (`Energía`)** | Sintetizador clean-room nativo vía `powercfg` (sin archivos `.pow` de terceros) con 4 modos (*Competitivo* con **autodetección Intel vs. AMD**, *Térmico / Equilibrado*, *AMD Ryzen*, *Intel Core*), selector **Desktop vs. Laptop**, controles adaptativos al CPU (**Boost Mode**, **EPP CPPC2/HWP**, **Core Parking**), mínimo de CPU fijo al **5%**, tabla desplegable AC vs. DC, exportación `.pow`, **gestor de higiene de planes instalados en Windows** (activar o eliminar planes duplicados en 1 clic con protección para *Windows Equilibrado*) y restauración rápida. |
| **NIP FORGE (`Gráfica`)** | Sintetizador interactivo clean-room de perfiles `.nip` (RTX & GTX) importados mediante la utilidad open-source incluida `NvidiaProfileInspector.exe`, con selector de Hz multi-monitor y tope FPS manual (`FRL V3`), **GPU Preferida (Optimus — Procesador NVIDIA de Alto Rendimiento)**, energía GPU, V-Sync, Baja Latencia (`ULL`), Shader Cache y filtrado de texturas, más restauración nativa vía **NVAPI DRS** (`System32\nvapi64.dll`) y ajustes seguros para **AMD Radeon**. |
| **Sistema** | **Bóveda de Seguridad** (punto de restauración de Windows y selección instantánea de ajustes aplicados para revertir) + accesos directos nativos a *Prepara Windows*. |
| **Paleta `Ctrl+K`** | Navegación instantánea por teclado a cualquier contrato, misión, modo de Power Forge o ajuste de Windows, con cambio en vivo de idioma (`ES`/`EN`), paletas sobrias y modo Claro/Oscuro (Mica nativo). |

---

## Inicio rápido

1. **Descarga y descomprime el ZIP portable completo** desde [Releases](https://github.com/Acourd/Iso_Optimizer/releases) (`ISOMETRY-AETHER-*-win64-portable.zip`) — **mantén `ISOMETRY_v5_AETHER.exe` dentro de su carpeta** junto a `Engine/`, `Profiles/` y `tools/` (no muevas el `.exe` solo).
2. Ejecuta **`ISOMETRY_v5_AETHER.exe`** (incluye manifiesto UAC para solicitar permisos de Administrador de forma transparente).
   - *Aviso de SmartScreen:* Si una compilación aún no tiene firma digital, Windows Defender SmartScreen puede mostrar *"Windows protegió su PC"*. Puedes verificar la integridad contra el archivo `.sha256` adjunto (`Get-FileHash .\ISOMETRY-AETHER-*-win64-portable.zip -Algorithm SHA256`), o compilar desde el código fuente.
3. En **Resumen**, revisa el diagnóstico detectado para tu equipo y crea un **Punto seguro** antes de tu primer lote.
4. Elige una misión o inspecciona contrato por contrato en **Ajustes**; cada mutación se registra en `Journal.json` firmado con HMAC para revertirse en 1 clic.
   - *Sin sorpresas por defecto:* **Equilibrado Diario** mantiene activos **OneDrive**, **Xbox / Game Pass** y el **Centro de notificaciones**. Los ajustes con impacto sensible (como desactivar Integridad de memoria/HVCI o el paquete opcional de Xbox/OneDrive) muestran una confirmación clara antes de aplicarse.
5. En **Energía**, usa **POWER FORGE** para sintetizar y activar un plan calibrado a tu CPU y formato (o limpia planes duplicados en *Planes instalados en Windows* — pide confirmación antes de borrar).
6. En **Gráfica**, usa **NIP FORGE** para forjar e importar un perfil calibrado a los Hz de tu monitor (o aplica los ajustes seguros de AMD Radeon).

> **Nota de transparencia:** Ninguna ganancia de FPS está garantizada universalmente; los resultados dependen del juego, la GPU y el cuello de botella de tu hardware. Las gráficas comparativas dentro de la app son estimaciones técnicas basadas en parámetros, no benchmarks medidos. Consulta [docs/Measurement-guide.md](docs/Measurement-guide.md) para medir antes y después con rigor (PresentMon / 1% lows).

---

## Arquitectura y mapa del proyecto

```text
Iso_Optimizer/
|-- ISOMETRY_v5_AETHER.exe     Ejecutable nativo Rust + Tauri v2 (con manifiesto UAC)
|-- assets/
|   |-- isometry-aether-banner.svg  Banner SVG animado de 4 escenas
|   `-- trailer.html                Tráiler interactivo 1080p 60fps (audio 128 BPM + exportación WebM)
|-- ui-aether/
|   |-- frontend/              Interfaz Cristal visionOS (HTML/CSS/JS, ES/EN, Claro/Oscuro)
|   `-- src-tauri/             Puente Rust <-> PowerShell 5.1, NVAPI DRS, NIP FORGE y POWER FORGE
|-- Engine/
|   |-- Core.ps1               Motor transaccional, journal HMAC, backups y utilidades
|   |-- Catalog.ps1            77 ajustes de catálogo (2 informativos)
|   |-- Contracts.json         81 contratos generados desde el AST (incluye 4 utilitarios)
|   |-- Planning.ps1           Validación de políticas y detección de conflictos
|   `-- Gaming.ps1             Detección de biblioteca de juegos (Riot, Steam, Epic)
|-- Profiles/
|   |-- NIP/                   Perfil oficial clean-room ISOMETRY_NVIDIA.nip y perfiles forjados
|   |-- Power/                 Planes .pow exportados por POWER FORGE (local)
|   `-- *.json                 Misiones preconfiguradas (uso_general, gaming_competitivo, streaming, avanzado)
|-- tests/                     Suite de regresión y seguridad del motor PowerShell
|-- tools/                     Utilidades de soporte (NvidiaProfileInspector, PresentMon, generador de contratos)
|-- validate.ps1               Validación integral del motor y contratos
`-- docs/                      Guía de medición, arquitectura y endurecimiento de seguridad
```

---

## Seguridad y motor transaccional

ISOMETRY modifica configuración de Windows y trata el journal de reversión como datos no confiables:

- **Contratos verificados (`Engine/Contracts.json`):** cada mutación valida su contrato exacto (generado desde el AST del catálogo por `tools\New-JournalContracts.ps1`) antes de tocar el sistema, limitando escrituras a rutas de registro, servicios o acciones permitidas.
- **Journal firmado con HMAC + DPAPI:** cada entrada exige firma HMAC local de máquina, identidad de instalación y *nonce* de un solo uso (clave protegida con DPAPI, sin respaldo en texto plano). Las entradas revertidas registran *tombstones* firmados y se validan contra una cabecera versionada (`Journal.json.head`) con recuperación automática desde `.bak` o bloqueo *fail-closed* ante manipulación.
- **Transacciones atómicas con bloqueo exclusivo:** cada ajuste captura su estado previo real antes de mutar, mantiene bloqueo exclusivo entre procesos durante `snapshot -> apply -> rollback` y conserva entradas pendientes para reintento si una compensación falla.
- **Alcance de reversión y transparencia:** los ajustes del catálogo se registran en `Journal.json` firmado con HMAC para rollback exacto en 1 clic. Las optimizaciones por juego guardan un respaldo previo exacto en `Profiles/GameBackups/*.json` antes de mutar. Los sintetizadores directos (**POWER FORGE** vía `powercfg` nativo y **NIP FORGE** vía XML UTF-16LE clean-room + `NvidiaProfileInspector.exe` open-source incluido) se restauran directamente mediante *Windows Equilibrado* y valores de fábrica vía `System32\nvapi64.dll` DRS. La medición opcional utiliza `PresentMon` incluido.

---

## Desarrollo, pruebas y compilación

```powershell
# 1. Ejecutar pruebas unitarias y de puente Rust <-> PowerShell 5.1
cd ui-aether\src-tauri
cargo test

# 2. Compilar ejecutable release (Rust + Tauri v2)
cargo build --release

# 3. Validar motor PowerShell, contratos y seguridad del journal
cd ..\..
powershell -NoProfile -ExecutionPolicy Bypass -File .\validate.ps1
```

---

## Licencia y avisos de terceros

Distribuido bajo la [Licencia MIT](LICENSE).

Las utilidades open-source incluidas conservan sus licencias originales:
- **NVIDIA Profile Inspector** (`tools/NvidiaProfileInspector/`) — Licencia MIT © 2016 Orbmu2k ([LICENSE.txt](tools/NvidiaProfileInspector/LICENSE.txt)).
- **Intel PresentMon** (`tools/PresentMon/`) — ver [LICENSE.txt](tools/PresentMon/LICENSE.txt).

> Documentación técnica adicional: [Guía de medición](docs/Measurement-guide.md) · [Endurecimiento de seguridad](docs/Hardening-2026-10-28.md) · [Windows y Doctor de red](docs/Windows-red-3.1.md) · [Funciones de juego](docs/Producto-3.0.md)
