<p align="center">
  <img src="assets/isometry-aether-banner.svg" alt="ISOMETRY AETHER v5 — Optimizador para Windows que se cierra limpio" width="100%" />
</p>

<p align="center">
  <a href="README.md">English</a> &nbsp;·&nbsp; <strong>Español</strong> &nbsp;·&nbsp; <a href="assets/trailer.html">Tráiler (1080p 60fps)</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011-0A0A10?style=flat-square&logo=windows&logoColor=C4B5FD" alt="Windows 10/11" />
  <img src="https://img.shields.io/badge/Rust%20%2B%20Tauri%20v2-Desktop-0A0A10?style=flat-square&logo=rust&logoColor=C4B5FD" alt="Rust + Tauri v2" />
  <img src="https://img.shields.io/badge/77%20Ajustes%20%C2%B7%2081%20Contratos-Reversible-0A0A10?style=flat-square&color=6D28D9" alt="77 Ajustes · 81 Contratos" />
  <img src="https://img.shields.io/badge/Licencia-MIT-0A0A10?style=flat-square&color=8B5CF6" alt="Licencia MIT" />
</p>

<p align="center">
  <img src="assets/previews/trailer_es.webp" alt="Tráiler de lanzamiento de ISOMETRY AETHER PULSE (vista animada)" width="100%" />
</p>

---

La mayoría de optimizadores para Windows se quedan abiertos en segundo plano, apagan cosas que sí usas y te dejan sin forma clara de volver atrás si algo no te convence.

**ISOMETRY AETHER** hace justo lo contrario. Lo abres una vez, eliges solo lo que entiendes y te sirve, aplicas y lo cierras. No deja servicios residentes ni telemetría, y cada ajuste del catálogo queda guardado en un registro firmado para deshacerlo en un clic.

Funciona como carpeta portable construida con **Rust + Tauri v2** sobre un motor en **PowerShell 5.1**.

---

## Pruébalo en menos de dos minutos

1. Descarga el ZIP portable (`ISOMETRY-AETHER-*-win64-portable.zip`) en [Releases](https://github.com/Acourd/Iso_Optimizer/releases) y **descomprímelo completo**. Mantén `ISOMETRY_v5_AETHER.exe` junto a `Engine/`, `Profiles/` y `tools/`.
2. Abre **`ISOMETRY_v5_AETHER.exe`** (pedirá permisos de Administrador mediante UAC).
   - *Sobre SmartScreen:* Si una versión aún no tiene firma digital, Windows mostrará *"Windows protegió su PC"*. Puedes comprobar la descarga con su archivo `.sha256` (`Get-FileHash .\ISOMETRY-AETHER-*-win64-portable.zip -Algorithm SHA256`) o compilarlo desde el código fuente.
3. Pulsa **Punto seguro** en **Resumen** antes de tocar nada.
4. Elige una misión acorde a cómo usas tu PC, o revisa cada ajuste uno por uno en **Ajustes**.

> **Sin sorpresas por defecto:** **Equilibrado Diario** deja funcionando **OneDrive**, **Xbox / Game Pass** y el **Centro de notificaciones**. Los ajustes con contrapartidas reales (como Integridad de memoria/HVCI o el paquete opcional de Xbox/OneDrive) muestran una confirmación antes de aplicarse.

---

## Qué incluye por dentro

| Sección | Qué hace realmente |
| --- | --- |
| **Resumen** | Detecta tu CPU, GPU, RAM, Hz de monitor y si es laptop o escritorio. Incluye 4 misiones de partida (*Competitivo FPS*, *Equilibrado Diario*, *Streaming / OBS*, *Laboratorio Avanzado*) y detecta juegos instalados (`Riot / VALORANT`, `Steam`, `Epic`) para ajustar GPU dedicada y prioridad por juego. |
| **Ajustes** | **77 ajustes de catálogo** (2 informativos, respaldados por **81 contratos AST**). Filtra por categoría o riesgo, lee qué cambia cada uno, ve al instante cuáles están activos y aplica o revierte por lotes. |
| **Energía (`POWER FORGE`)** | Crea un plan limpio usando `powercfg` nativo (sin archivos `.pow` de terceros). Se adapta a **AMD Ryzen** o **Intel Core** y a **Desktop o Laptop** (reglas separadas en corriente y batería, mínimo de CPU al 5%). También permite borrar planes duplicados protegiendo *Windows Equilibrado*. |
| **Gráfica (`NIP FORGE`)** | Genera perfiles `.nip` limpios para RTX y GTX usando `NvidiaProfileInspector.exe` (open-source incluido): tope FPS según tus Hz, GPU preferida (Optimus), energía GPU, V-Sync, baja latencia y Shader Cache, con restauración nativa vía `System32\nvapi64.dll`. En **AMD Radeon**, aplica ajustes seguros y reversibles para desactivar Chill, Boost y telemetría/animaciones de Adrenalin (sin tocar ULPS salvo que lo elijas en Ajustes). |
| **Sistema** | **Bóveda de Seguridad** para crear un punto de restauración y seleccionar ajustes activos para revertir, más accesos rápidos a la configuración nativa de Windows. |
| **Paleta `Ctrl+K`** | Salta a cualquier ajuste, misión o opción desde el teclado. Cambia idioma (**ES / EN**), modo claro/oscuro y paleta de color sin reiniciar. |

---

## Expectativas claras

Ningún optimizador duplica los FPS por arte de magia en cualquier PC. El resultado depende del juego, la GPU, las temperaturas y dónde esté tu cuello de botella. Las barras comparativas de la app son estimaciones basadas en parámetros, no mediciones reales; para comparar antes y después con datos, sigue la [guía de medición](docs/Measurement-guide.md) (PresentMon y 1% lows).

---

## Cómo funcionan la seguridad y la reversión

ISOMETRY trata el historial de cambios como datos no confiables:

- **Contratos permitidos (`Engine/Contracts.json`):** cada ajuste se valida contra su contrato generado desde el AST (`tools\New-JournalContracts.ps1`) antes de tocar Windows.
- **Journal firmado (`Journal.json`):** las entradas llevan firma HMAC local, ID de instalación y *nonce* de un solo uso protegido con DPAPI. Lo revertido queda marcado con lápidas firmadas, con respaldo `.bak` y bloqueo si se manipula.
- **Alcance exacto de reversión:** el catálogo revierte con `Journal.json`. Los juegos guardan copia previa en `Profiles/GameBackups/*.json` (conservándola si falla algún paso al restaurar). `POWER FORGE` vuelve a *Windows Equilibrado* y `NIP FORGE` restaura los valores de fábrica vía `System32\nvapi64.dll`.

---

## Compilar desde código y correr pruebas

```powershell
# Pruebas Rust y puente con PowerShell (no requiere Administrador)
cd ui-aether\src-tauri
cargo test

# Ejecutable release (UAC requireAdministrator + CSP estricto)
cargo build --release

# Validación del motor, contratos, seguridad del journal y sintaxis
cd ..\..
powershell -NoProfile -ExecutionPolicy Bypass -File .\validate.ps1

# Generar ZIP portable limpio en dist/
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Package-Portable.ps1 -Version 5.0.0
```

---

## Licencia y créditos

ISOMETRY AETHER se distribuye bajo la [Licencia MIT](LICENSE).

Las herramientas y recursos de terceros incluidos conservan sus licencias originales:
- **NVIDIA Profile Inspector** (`tools/NvidiaProfileInspector/`) — Licencia MIT © 2016 Orbmu2k ([LICENSE.txt](tools/NvidiaProfileInspector/LICENSE.txt))
- **Intel PresentMon** (`tools/PresentMon/`) — Licencia MIT © 2017–2024 Intel Corporation ([LICENSE.txt](tools/PresentMon/LICENSE.txt))
- **Plus Jakarta Sans** (`ui-aether/frontend/fonts/`) — SIL Open Font License 1.1 © 2020 The Plus Jakarta Sans Project Authors ([OFL.txt](ui-aether/frontend/fonts/OFL.txt))

---

<p align="center">
  <a href="docs/Measurement-guide.md">Guía de medición</a> &nbsp;·&nbsp;
  <a href="docs/Hardening-2026-10-28.md">Notas de seguridad (v2)</a> &nbsp;·&nbsp;
  <a href="docs/Windows-red-3.1.md">Red y Windows (v3)</a> &nbsp;·&nbsp;
  <a href="docs/Producto-3.0.md">Funciones de juego (v3)</a>
</p>
