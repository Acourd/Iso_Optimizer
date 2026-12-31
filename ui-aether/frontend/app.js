const invoke = window.__TAURI__?.core?.invoke;

const ICONS = {
  ALL: '<svg viewBox="0 0 24 24"><rect x="4" y="4" width="6" height="6" rx="1.5"/><rect x="14" y="4" width="6" height="6" rx="1.5"/><rect x="4" y="14" width="6" height="6" rx="1.5"/><rect x="14" y="14" width="6" height="6" rx="1.5"/></svg>',
  CPU: '<svg viewBox="0 0 24 24"><rect x="7" y="7" width="10" height="10" rx="2"/><path d="M10 3v4M14 3v4M10 17v4M14 17v4M3 10h4M3 14h4M17 10h4M17 14h4"/></svg>',
  GPU: '<svg viewBox="0 0 24 24"><rect x="2.5" y="6" width="19" height="12" rx="3"/><circle cx="9.5" cy="12" r="3"/><path d="M9.5 9v6M6.5 12h6M16 9.5v5M18.5 10.5v3"/></svg>',
  SYS: '<svg viewBox="0 0 24 24"><rect x="4" y="5" width="16" height="11" rx="2"/><path d="M8 20h8M12 16v4"/></svg>',
  NET: '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="9"/><path d="M3.5 9h17M3.5 15h17M12 3c2.5 3 2.5 15 0 18-2.5-3-2.5-15 0-18"/></svg>',
  GAME: '<svg viewBox="0 0 24 24"><path d="M6.5 8h11a3.5 3.5 0 0 1 3.5 3.5l-.8 5a2 2 0 0 1-3.4.8L14.5 15h-5l-2.3 2.3a2 2 0 0 1-3.4-.8l-.8-5A3.5 3.5 0 0 1 6.5 8z"/></svg>',
  EXP: '<svg viewBox="0 0 24 24"><path d="M9 3h6M10 3v6l-5 9a2 2 0 0 0 1.8 3h10.4A2 2 0 0 0 19 18l-5-9V3M8 15h8"/></svg>',
  SHIELD: '<svg viewBox="0 0 24 24"><path d="M12 3 19 6v5.5c0 4.7-3 8.3-7 9.5-4-1.2-7-4.8-7-9.5V6z"/></svg>',
  BOLT: '<svg viewBox="0 0 24 24"><path d="M13 2 4 14h7l-1 8 9-12h-7z"/></svg>',
  STREAM: '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="2.5"/><path d="M8.5 8.5a5 5 0 0 0 0 7M15.5 8.5a5 5 0 0 1 0 7M5.5 5.5a9 9 0 0 0 0 13M18.5 5.5a9 9 0 0 1 0 13"/></svg>',
  SUN: '<path d="M12 4V2M12 22v-2M4.9 4.9 3.5 3.5M20.5 20.5l-1.4-1.4M4 12H2M22 12h-2M4.9 19.1l-1.4 1.4M20.5 3.5l-1.4 1.4"/><circle cx="12" cy="12" r="4"/>',
  MOON: '<path d="M21 12.8A9 9 0 1 1 11.2 3 7 7 0 0 0 21 12.8z"/>',
  CHECK: '<svg viewBox="0 0 24 24"><polyline points="20 6 9 17 4 12"/></svg>',
  CIRCLE: '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="7"/></svg>',
  WARN: '<svg viewBox="0 0 24 24"><path d="M12 9v4M12 17h.01M10.3 3.9 1.8 18.5A2 2 0 0 0 3.5 21.5h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z"/></svg>',
  UNDO: '<svg viewBox="0 0 24 24"><polyline points="1 4 1 10 7 10"/><path d="M3.5 15a9 9 0 1 0 2.1-9.4L1 10"/></svg>'
};

const RISK_META = {
  Safe: { icon: 'CHECK', es: 'Seguro', en: 'Safe' },
  Medium: { icon: 'WARN', es: 'Medio', en: 'Medium' },
  High: { icon: 'BOLT', es: 'Avanzado', en: 'High' },
  Danger: { icon: 'WARN', es: 'Peligro', en: 'Danger' }
};

function escapeHtml(val) {
  return String(val ?? '')
    .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
}

function getCatIcon(catEn) {
  const c = (catEn || '').toLowerCase();
  if (c.includes('perf')) return ICONS.CPU;
  if (c.includes('graph')) return ICONS.GPU;
  if (c.includes('sys')) return ICONS.SYS;
  if (c.includes('conn') || c.includes('net')) return ICONS.NET;
  if (c.includes('prof')) return ICONS.GAME;
  if (c.includes('exp')) return ICONS.EXP;
  return ICONS.ALL;
}

const i18n = {
  es: {
    nav_home: 'Resumen', nav_tweaks: 'Ajustes', nav_power: 'Energía', nav_gpu: 'Gráfica', nav_health: 'Salud', nav_maint: 'Mantenimiento', nav_system: 'Sistema',
    cmdk_ph: 'Buscar...', pop_color: 'Paleta sobria', pop_lang: 'Idioma',
    home_eyebrow: 'DIAGNÓSTICO ACTIVO DE EQUIPO',
    home_title: 'Optimiza Windows con precisión, sin procesos residentes.',
    home_sub: 'Selecciona una misión preconfigurada o inspecciona cada contrato antes de aplicarlo.',
    btn_review_cat: 'Revisar en Catálogo', btn_apply_mission: 'Aplicar misión',
    ring_title: 'ESTADO DEL SISTEMA', ring_sub: 'Journal firmado · Rollback en 1 clic',
    btn_restore_short: 'Punto seguro', btn_refresh: 'Actualizar',
    dossier_hw: 'FICHA DE HARDWARE', kv_cpu: 'Procesador', kv_gpu: 'Gráfica', kv_ram: 'Memoria',
    sec_games: 'JUEGOS DETECTADOS', nv_curated: 'Perfil propio',
    nv_home_desc: 'Sintetizador clean-room adaptativo a tus Hz para RTX y GTX + restauración NVAPI en 1 clic.',
    open_nvidia_mod: 'Abrir estudio de Gráfica',
    nv_page_sub: 'Unificado para NVIDIA (RTX y GTX mediante .nip) y AMD Radeon (ajustes seguros de registro).',
    btn_open_npi: 'Abrir Inspector',
    btn_restore_nv: 'Restaurar defaults NVIDIA',
    forge_title: 'Sintetizador adaptativo de perfiles .nip',
    forge_sub: 'Ajusta en vivo energía GPU, límite de FPS/Hz, V-Sync, baja latencia, Shader Cache y GPU preferida (Optimus) en un perfil clean-room RTX & GTX.',
    forge_apply_btn: 'Forjar e importar perfil',
    forge_fps_lbl: 'MONITOR HZ & LÍMITE FPS (FRL V3)',
    forge_fps_auto: 'Auto',
    forge_fps_custom: 'Manual',
    forge_fps_off: 'Sin límite',
    forge_prefgpu_lbl: 'GPU PREFERIDA (OPTIMUS)',
    forge_prefgpu_nv: 'NVIDIA Alto Rend.',
    forge_prefgpu_def: 'Auto-select',
    forge_pwr_lbl: 'ENERGÍA GPU',
    forge_pwr_max: 'Máx. rend.',
    forge_pwr_opt: 'Óptimo',
    forge_pwr_adp: 'Adaptativo',
    forge_vsync_lbl: 'VERTICAL SYNC (V-SYNC)',
    forge_ull_lbl: 'BAJA LATENCIA (ULL)',
    forge_shader_lbl: 'SHADER DISK CACHE',
    forge_shader_unl: 'Ilimitado',
    forge_tex_lbl: 'FILTRADO DE TEXTURAS',
    forge_tex_hp: 'Alto rend.',
    forge_tex_p: 'Rendimiento',
    forge_tex_q: 'Calidad',
    forge_specs_eyebrow: 'RESUMEN DEL PERFIL .NIP A FORJAR',
    forge_specs_title: 'Ver flags y valores resultantes',
    pwr_eyebrow: 'PLANES DE ENERGÍA CLEAN-ROOM (POWERCFG)',
    pwr_title: 'Estudio de Energía',
    pwr_sub: 'Generados nativamente vía powercfg sin archivos de terceros. En laptops separan corriente (AC) de batería (DC).',
    btn_restore_pwr: 'Restaurar Windows Equilibrado',
    pforge_title: 'Sintetizador adaptativo de energía (powercfg)',
    pforge_sub: 'Forja un plan nativo sobre Windows Equilibrado adaptado a tu procesador y formato (Desktop o Laptop), con mínimo de CPU al 5% y separación AC vs. DC.',
    pforge_export_btn: 'Exportar .pow',
    pforge_apply_btn: 'Forjar y activar plan',
    pforge_boost_lbl: 'BOOST MODE (AC)',
    pforge_epp_lbl: 'EPP (CPPC2 / HWP)',
    pforge_park_lbl: 'CORE PARKING (AC)',
    pforge_params_eyebrow: 'DETALLE TÉCNICO POWERCFG',
    pforge_params_title: 'Ver tabla de parámetros AC vs. DC',
    pwr_inst_eyebrow: 'HIGIENE DE ENERGÍA',
    pwr_inst_title: 'Planes instalados en Windows',
    pwr_inst_sub: 'Elimina planes duplicados o antiguos instalados en Windows. Windows Equilibrado permanece protegido y se restaura automáticamente si eliminas el plan activo.',
    pwr_cmp_eyebrow: 'COMPARATIVA DE ENERGÍA',
    pwr_cmp_title: 'Comparativa técnica de perfiles Power Forge',
    pwr_cmp_note: 'Comparativa técnica según los parámetros reales de cada perfil forjado (Core Parking, Boost Mode, EPP, PCIe/USB AC vs. DC). Todos son 100% reversibles eligiendo Windows Equilibrado.',
    gpu_eyebrow: 'ESTUDIO DE GRÁFICA', gpu_title: 'Configuración de Gráfica',
    amd_title: 'Ajustes seguros para gráficas AMD Radeon',
    amd_desc: 'AMD no requiere herramientas de terceros obsoletas (como RadeonMod). Aplicamos únicamente claves de registro seguras y reversibles, dejando los perfiles por juego a AMD Adrenalin.',
    amd_apply_btn: 'Aplicar ajustes AMD seguros',
    amd_badge: 'REGISTRO REVERSIBLE',
    amd_spec1_k: 'Radeon Chill / Boost', amd_spec1_v: 'Desactivados (sin bajar relojes)',
    amd_spec2_k: 'Adrenalin (telemetría / UI)', amd_spec2_v: 'AutoUpdate, web y animaciones Off',
    amd_spec3_k: 'ULPS / Perfiles por juego', amd_spec3_v: 'Intacto (ULPS opcional en Ajustes)',
    activate_plan: 'Activar plan',
    vault_eyebrow: 'BÓVEDA DE SEGURIDAD', vault_title: 'Respaldo y reversión inmediata',
    btn_restore_pt: 'Crear punto de restauración', vault_sel_applied: 'Seleccionar aplicados para revertir',
    sec_windows: 'Prepara Windows', sec_windows_sub: 'Accesos directos a ajustes nativos de Windows 10/11.',
    btn_clear: 'Limpiar', btn_revert: 'Revertir', btn_apply: 'Aplicar seleccionados',
    search_ph: 'Filtrar ajustes por nombre, impacto o ID...',
    cmdk_input_ph: 'Salta a un ajuste, misión, perfil NVIDIA o ajuste de Windows...',
    applied: 'APLICADO', not_applied: 'PENDIENTE', queued: 'EN COLA',
    all: 'Todos', pending_only: 'Solo pendientes', selected_lbl: 'seleccionados',
    import_nip: 'Importar', open_cfg: 'Abrir ajuste',
    inspector_eyebrow: 'INSPECTOR DEL CONTRATO',
    impact_title: 'QUÉ CAMBIA EN TU EQUIPO',
    add_queue: 'Añadir al lote', remove_queue: 'Quitar del lote',
    apply_one: 'Aplicar ahora', revert_one: 'Revertir ahora',
    rollback_txt: 'Reversible en 1 clic vía journal firmado',
    will_apply: 'Listo para aplicar en tu Windows',
    already_active: 'Ya está activo en tu Windows',
    no_tweaks_match: 'Ningún ajuste coincide con el filtro actual.',
    no_admin_warn: 'Sin permisos de Administrador',
    toast_preview_only: 'Modo vista previa: ejecuta ISOMETRY_v5_AETHER.exe para aplicar cambios.',
    toast_busy: 'Hay una operación en curso...',
    toast_refreshed: 'Detección actualizada',
    toast_refresh_failed: 'No se pudo actualizar la detección',
    cat_title: 'Categorías', filter_title: 'Filtros',
    nv_chart_eyebrow: 'COMPARATIVA TÉCNICA DE PERFILES (.NIP)',
    nv_chart_title: 'ISOMETRY NIP FORGE vs. Perfiles Comunitarios vs. Driver Stock',
    nv_leg_forge: 'ISOMETRY NIP FORGE (24–26 flags)',
    nv_leg_comm: 'Perfiles comunitarios (99–104)',
    nv_leg_stock: 'Driver Stock',
    nv_chart_note: 'Estimación técnica basada en los flags reales auditados en cada archivo .nip (Shader Cache, baja latencia, limpieza sin IDs de GPU ajenas ni flags legacy de SLI/3D). Los FPS reales varían según el juego y tu cuello de botella CPU/GPU.',
    cmp_est_badge: 'Estimación técnica basada en parámetros · no es benchmark medido',
    load_err_title: 'No se pudo conectar con el motor',
    load_err_hint: 'Verifica que Engine\\ y Profiles\\ estén en la misma carpeta que ISOMETRY_v5_AETHER.exe.',
    load_err_retry: 'Reintentar'
  },
  en: {
    nav_home: 'Overview', nav_tweaks: 'Tweaks', nav_power: 'Power', nav_gpu: 'Graphics', nav_health: 'Health', nav_maint: 'Maintenance', nav_system: 'System',
    cmdk_ph: 'Search...', pop_color: 'Sober Palette', pop_lang: 'Language',
    home_eyebrow: 'ACTIVE HARDWARE DIAGNOSIS',
    home_title: 'Tune Windows with precision, zero background bloat.',
    home_sub: 'Pick a curated mission or inspect every signed contract before applying.',
    btn_review_cat: 'Review in Catalog', btn_apply_mission: 'Apply mission',
    ring_title: 'SYSTEM READINESS', ring_sub: 'Signed journal · 1-click rollback',
    btn_restore_short: 'Restore point', btn_refresh: 'Refresh',
    dossier_hw: 'HARDWARE DOSSIER', kv_cpu: 'Processor', kv_gpu: 'Graphics', kv_ram: 'Memory',
    sec_games: 'DETECTED GAMES', nv_curated: 'Curated profile',
    nv_home_desc: 'Refresh-rate adaptive clean-room synthesizer for RTX & GTX + 1-click NVAPI restore.',
    open_nvidia_mod: 'Open Graphics Studio',
    nv_page_sub: 'Unified for NVIDIA (RTX & GTX via .nip) and AMD Radeon (safe reversible registry tweaks).',
    btn_open_npi: 'Open Inspector',
    btn_restore_nv: 'Restore NVIDIA Defaults',
    forge_title: 'Adaptive .nip Profile Synthesizer',
    forge_sub: 'Tune GPU power, Hz/FPS cap, V-Sync, low latency, Shader Cache, and preferred Optimus GPU live in a clean-room RTX & GTX profile.',
    forge_apply_btn: 'Forge & Import Profile',
    forge_fps_lbl: 'MONITOR HZ & FPS LIMIT (FRL V3)',
    forge_fps_auto: 'Auto',
    forge_fps_custom: 'Custom',
    forge_fps_off: 'Uncapped',
    forge_prefgpu_lbl: 'PREFERRED GPU (OPTIMUS)',
    forge_prefgpu_nv: 'High-Perf NVIDIA',
    forge_prefgpu_def: 'Auto-select',
    forge_pwr_lbl: 'GPU POWER MODE',
    forge_pwr_max: 'Max Perf',
    forge_pwr_opt: 'Optimal',
    forge_pwr_adp: 'Adaptive',
    forge_vsync_lbl: 'VERTICAL SYNC (V-SYNC)',
    forge_ull_lbl: 'LOW LATENCY (ULL)',
    forge_shader_lbl: 'SHADER DISK CACHE',
    forge_shader_unl: 'Unlimited',
    forge_tex_lbl: 'TEXTURE FILTERING',
    forge_tex_hp: 'High Perf',
    forge_tex_p: 'Performance',
    forge_tex_q: 'Quality',
    forge_specs_eyebrow: 'FORGED .NIP PROFILE SUMMARY',
    forge_specs_title: 'View resulting flags & values',
    pwr_eyebrow: 'CLEAN-ROOM POWER PLANS (POWERCFG)',
    pwr_title: 'Power Studio',
    pwr_sub: 'Generated natively via powercfg with zero third-party binary blobs. Laptops separate AC (plugged) from DC (battery).',
    btn_restore_pwr: 'Restore Windows Balanced',
    pforge_title: 'Adaptive Power Plan Synthesizer (powercfg)',
    pforge_sub: 'Forges a native plan on top of Windows Balanced adapted to your CPU and form factor (Desktop or Laptop), keeping 5% min CPU and strict AC vs. DC separation.',
    pforge_export_btn: 'Export .pow',
    pforge_apply_btn: 'Forge & Activate Plan',
    pforge_boost_lbl: 'BOOST MODE (AC)',
    pforge_epp_lbl: 'EPP (CPPC2 / HWP)',
    pforge_park_lbl: 'CORE PARKING (AC)',
    pforge_params_eyebrow: 'POWERCFG TECHNICAL DETAILS',
    pforge_params_title: 'View AC vs. DC parameter table',
    pwr_inst_eyebrow: 'POWER HYGIENE',
    pwr_inst_title: 'Installed Windows power plans',
    pwr_inst_sub: 'Delete duplicate or old power plans installed in Windows. Windows Balanced stays protected and is automatically restored if you delete the active plan.',
    pwr_cmp_eyebrow: 'POWER COMPARISON',
    pwr_cmp_title: 'Power Forge technical comparison',
    pwr_cmp_note: 'Technical comparison based on real forged scheme settings (Core Parking, Boost Mode, EPP, PCIe/USB AC vs DC). 100% reversible by selecting Windows Balanced.',
    gpu_eyebrow: 'GRAPHICS STUDIO', gpu_title: 'Graphics Configuration',
    amd_title: 'Safe tweaks for AMD Radeon GPUs',
    amd_desc: 'AMD does not need outdated third-party tools (like RadeonMod). We apply only safe reversible registry keys, leaving per-game profiles to AMD Adrenalin.',
    amd_apply_btn: 'Apply safe AMD tweaks',
    amd_badge: 'REVERSIBLE REGISTRY',
    amd_spec1_k: 'Radeon Chill / Boost', amd_spec1_v: 'Disabled (prevents clock throttling)',
    amd_spec2_k: 'Adrenalin (telemetry / UI)', amd_spec2_v: 'AutoUpdate, web & animations Off',
    amd_spec3_k: 'ULPS / Per-game profiles', amd_spec3_v: 'Untouched (ULPS optional in Tweaks)',
    activate_plan: 'Activate plan',
    vault_eyebrow: 'SAFETY VAULT', vault_title: 'Backup & instant rollback',
    btn_restore_pt: 'Create restore point', vault_sel_applied: 'Select applied to revert',
    sec_windows: 'Prepare Windows', sec_windows_sub: 'Direct shortcuts to native Windows 10/11 settings.',
    btn_clear: 'Clear', btn_revert: 'Revert', btn_apply: 'Apply selected',
    search_ph: 'Filter tweaks by name, impact or ID...',
    cmdk_input_ph: 'Jump to any tweak, mission, NVIDIA profile or Windows setting...',
    applied: 'APPLIED', not_applied: 'PENDING', queued: 'QUEUED',
    all: 'All', pending_only: 'Pending only', selected_lbl: 'selected',
    import_nip: 'Import', open_cfg: 'Open setting',
    inspector_eyebrow: 'CONTRACT INSPECTOR',
    impact_title: 'WHAT CHANGES ON YOUR PC',
    add_queue: 'Add to batch', remove_queue: 'Remove from batch',
    apply_one: 'Apply now', revert_one: 'Revert now',
    rollback_txt: '1-click reversible via signed journal',
    will_apply: 'Ready to apply on your Windows',
    already_active: 'Already active on your Windows',
    no_tweaks_match: 'No tweaks match the current filter.',
    no_admin_warn: 'Not running as Administrator',
    toast_preview_only: 'Preview mode: run ISOMETRY_v5_AETHER.exe to apply changes.',
    toast_busy: 'An operation is already running...',
    toast_refreshed: 'Detection updated',
    toast_refresh_failed: 'Failed to refresh detection',
    cat_title: 'Categories', filter_title: 'Filters',
    nv_chart_eyebrow: 'TECHNICAL PROFILE COMPARISON (.NIP)',
    nv_chart_title: 'ISOMETRY NIP FORGE vs. Community Profiles vs. Stock Driver',
    nv_leg_forge: 'ISOMETRY NIP FORGE (24–26 flags)',
    nv_leg_comm: 'Community Profiles (99–104)',
    nv_leg_stock: 'Stock Driver',
    nv_chart_note: 'Technical estimate derived from audited flags in each .nip file (Shader Cache, low latency, clean hardware-agnostic profile without foreign GPU IDs or legacy SLI/3D clutter). Actual FPS depends on game and CPU/GPU bottleneck.',
    cmp_est_badge: 'Technical estimate from parameters · not a live benchmark',
    load_err_title: 'Could not connect to the engine',
    load_err_hint: 'Make sure Engine\\ and Profiles\\ are in the same folder as ISOMETRY_v5_AETHER.exe.',
    load_err_retry: 'Retry'
  }
};

const MISSIONS = [
  { key: 'gaming_competitivo', icon: 'BOLT', es: 'Competitivo FPS', en: 'Competitive FPS', badge: 'Medium', descEs: 'Máxima estabilidad 1% lows para Valorant y shooters · energía, red y baja latencia.', descEn: 'Maximum 1% low stability for Valorant & shooters · power, network and low latency.' },
  { key: 'uso_general', icon: 'SHIELD', es: 'Equilibrado Diario', en: 'Daily Balanced', badge: 'Safe', descEs: 'Optimización limpia y segura sin perder funciones cotidianas de Windows.', descEn: 'Clean, safe tuning with zero loss of everyday Windows features.' },
  { key: 'streaming', icon: 'STREAM', es: 'Streaming / OBS', en: 'Streaming / OBS', badge: 'Safe', descEs: 'Conserva captura, audio y estabilidad de fotogramas para directos.', descEn: 'Preserves capture, audio and frame stability while streaming.' },
  { key: 'avanzado', icon: 'EXP', es: 'Laboratorio Avanzado', en: 'Advanced Lab', badge: 'High', descEs: 'Ajustes profundos de temporizador y sistema para usuarios que miden cada cambio.', descEn: 'Deep timer and system tweaks for users who benchmark every change.' }
];

const WIN_SETTINGS = [
  { uri: 'ms-settings:display-advancedgraphics', icon: 'GPU', es: 'Gráficos y GPU', en: 'Graphics & GPU', descEs: 'GPU por aplicación y optimizaciones de ventana.', descEn: 'Per-app GPU and windowed game optimizations.' },
  { uri: 'ms-settings:display', icon: 'SYS', es: 'Pantalla y frecuencia', en: 'Display & Refresh Rate', descEs: 'Revisa hercios reales de tu monitor.', descEn: 'Verify your monitor native refresh rate.' },
  { uri: 'ms-settings:gaming-gamemode', icon: 'GAME', es: 'Modo Juego', en: 'Game Mode', descEs: 'Configura el modo dedicado a partidas.', descEn: 'Configure Windows Game Mode.' },
  { uri: 'ms-settings:startupapps', icon: 'BOLT', es: 'Apps al iniciar', en: 'Startup Apps', descEs: 'Reduce carga de fondo al arrancar Windows.', descEn: 'Reduce background apps at boot.' },
  { uri: 'ms-settings:powersleep', icon: 'CPU', es: 'Energía y batería', en: 'Power & Battery', descEs: 'Equilibrio entre rendimiento y temperatura.', descEn: 'Balance performance and thermals.' },
  { uri: 'ms-settings:delivery-optimization-advanced', icon: 'NET', es: 'Descargas de Windows', en: 'Delivery Optimization', descEs: 'Limita ancho de banda de actualizaciones.', descEn: 'Limit Windows Update bandwidth.' }
];

const FORGE_MODES = [
  { id: 'competitive', icon: 'BOLT', es: 'Competitivo Esports', en: 'Esports Competitive', tagEs: 'Latencia mín.', tagEn: 'Min Latency', descEs: 'Máx. rendimiento, V-Sync Off, NVIDIA Alto Rend. y sin tope FPS.', descEn: 'Max performance, V-Sync Off, High-Perf NVIDIA & uncapped FPS.' },
  { id: 'gsync_vrr', icon: 'GPU', es: 'G-Sync / VRR (Hz−3)', en: 'G-Sync / VRR (Hz−3)', tagEs: 'Cero tearing', tagEn: 'Zero Tearing', descEs: 'Fórmula Blur Busters: V-Sync On + FRL V3 a Hz−3 para frametimes perfectos.', descEn: 'Blur Busters formula: V-Sync On + FRL V3 at Hz−3 for silky frametimes.' },
  { id: 'laptop_thermal', icon: 'SHIELD', es: 'Laptop Térmico', en: 'Laptop Thermal', tagEs: 'Fresco', tagEn: 'Cool & Quiet', descEs: 'Optimal Power en reposo, tope térmico automático y 30 FPS en fondo.', descEn: 'Optimal Power at idle, automatic thermal cap & 30 FPS background limit.' },
  { id: 'streaming', icon: 'STREAM', es: 'Streaming / OBS', en: 'Streaming / OBS', tagEs: 'Cadencia 60', tagEn: '60fps Lock', descEs: 'Tope múltiplo exacto de 60 FPS + 60 FPS en fondo para captura NVENC.', descEn: 'Exact 60 FPS multiple cap + 60 FPS background limit for judder-free NVENC.' }
];

const POWER_FORGE_MODES = [
  { id: 'competitive', icon: 'BOLT', es: 'Competitivo', en: 'Competitive', tagEs: '0% EPP · Unpark', tagEn: '0% EPP · Unpark', descEs: 'Máxima respuesta: 100% núcleos activos, EPP 0%, Boost Aggressive y USB/PCIe sin suspensión.', descEn: 'Maximum responsiveness: 100% unparked cores, 0% EPP, Aggressive Boost, zero USB/PCIe suspend.' },
  { id: 'thermal_silent', icon: 'SHIELD', es: 'Térmico / Equilibrado', en: 'Thermal / Balanced', tagEs: 'Laptop · Silencioso', tagEn: 'Laptop · Quiet', descEs: 'Ideal para laptops: Boost eficiente, 50% núcleos y tope térmico silencioso en batería (DC).', descEn: 'Ideal for laptops: Efficient Boost, 50% cores and quiet thermal cap on battery (DC).' },
  { id: 'ryzen_cppc2', icon: 'CPU', es: 'AMD Ryzen', en: 'AMD Ryzen', tagEs: 'CPPC2 · Zen 3/4/5', tagEn: 'CPPC2 · Zen 3/4/5', descEs: 'Base Equilibrado para Precision Boost 2 + CPPC2 con mínimo al 5% adaptado a Desktop o Laptop.', descEn: 'Balanced base for Precision Boost 2 + CPPC2 with 5% min CPU tuned for Desktop or Laptop.' },
  { id: 'intel_hybrid', icon: 'CPU', es: 'Intel Core', en: 'Intel Core', tagEs: 'Híbrido P/E-Cores', tagEn: 'Hybrid P/E-Cores', descEs: 'Preserva Thread Director priorizando P-Cores en corriente (AC) y automático en batería (DC).', descEn: 'Preserves Thread Director preferring P-Cores on AC and Automatic on DC.' }
];

const DEV_PREVIEW_DATA = {
  isAdmin: true,
  hardware: { cpu: 'AMD Ryzen 5 (Preview)', gpus: ['NVIDIA GeForce RTX (Preview)'], ramGb: 16, isLaptop: false, hasNvidia: true, hasAmd: false, isAmdCpu: true, isIntelCpu: false, refreshHz: 144, refreshRates: [144, 60] },
  activePowerPlan: { guid: '381b4222-f694-41f0-9685-ff5bb260df2e', name: 'Equilibrado' },
  appliedCount: 3,
  games: [{ key: 'riot:valorant', name: 'VALORANT', platform: 'Riot', executable: 'C:\\Games\\VALORANT\\live\\VALORANT.exe', installDir: 'C:\\Games\\VALORANT\\live' }],
  nips: [
    { name: 'ISOMETRY_NVIDIA.nip', sizeKb: 4 }
  ],
  presets: {
    uso_general: ['sys-hvci-off', 'gfx-windowed-flip-on'],
    gaming_competitivo: ['sys-hvci-off', 'gfx-windowed-flip-on', 'nv-silk-unhide', 'io-data-queue-16'],
    streaming: ['gfx-windowed-flip-on'],
    avanzado: ['sys-hvci-off', 'io-data-queue-16', 'amd-safe-tweaks', 'net-nagle-off']
  },
  tweaks: [
    { id: 'sys-hvci-off', name: 'Desactivar HVCI / Integridad de Memoria', nameEn: 'Disable HVCI / Memory Integrity', category: 'Sistema', categoryEn: 'System', risk: 'Medium', hardware: 'All', applied: true, why: 'Desactiva la virtualización de código de núcleo para reducir sobrecarga en juegos. Contra: baja la protección de integridad de núcleo de Windows.', whyEn: 'Disables kernel code virtualization to reduce gaming overhead. Con: lowers Windows kernel integrity protection.' },
    { id: 'gfx-windowed-flip-on', name: 'Optimización Flip Model para Ventana', nameEn: 'Windowed Game Flip Model', category: 'Gráficos', categoryEn: 'Graphics', risk: 'Safe', hardware: 'Win11', applied: true, why: 'Reduce el input lag en juegos en modo ventana sin bordes activando presentación directa DXGI Flip.', whyEn: 'Reduces input lag in borderless windowed games via direct DXGI Flip presentation.' },
    { id: 'nv-silk-unhide', name: 'NVIDIA Silk Smoothness & Low Latency', nameEn: 'NVIDIA Silk Smoothness & Low Latency', category: 'Gráficos', categoryEn: 'Graphics', risk: 'Safe', hardware: 'NVIDIA', applied: false, why: 'Desbloquea el ajuste oculto de suavizado de frames para estabilizar los 1% lows en RTX.', whyEn: 'Unlocks hidden frame-pacing control to stabilize 1% lows on RTX GPUs.' },
    { id: 'io-data-queue-16', name: 'Cola de Datos I/O (16 buffers)', nameEn: 'I/O Data Queue Size (16)', category: 'Rendimiento', categoryEn: 'Performance', risk: 'Medium', hardware: 'All', applied: false, why: 'Aumenta los buffers de cola de entrada/salida para reducir micro-tirones de lectura en NVMe.', whyEn: 'Increases I/O queue buffers to reduce NVMe micro-stutters during gameplay.' },
    { id: 'amd-safe-tweaks', name: 'Plan Ryzen HS Sin Core Parking', nameEn: 'Ryzen HS Anti-Core Parking', category: 'Rendimiento', categoryEn: 'Performance', risk: 'Safe', hardware: 'AMD', applied: true, why: 'Evita el aparcamiento agresivo de núcleos en Ryzen HS manteniendo temperaturas controladas.', whyEn: 'Prevents aggressive core parking on Ryzen HS laptops while keeping thermals in check.' },
    { id: 'net-nagle-off', name: 'Desactivar Algoritmo Nagle (TCPNoDelay)', nameEn: 'Disable Nagle Algorithm', category: 'Red', categoryEn: 'Network', risk: 'High', hardware: 'All', applied: false, why: 'Envía paquetes TCP inmediatamente sin agruparlos para reducir jitter en shooters competitivos.', whyEn: 'Flushes TCP packets immediately without batching to reduce jitter.' }
  ]
};

const state = {
  lang: localStorage.getItem('ae_lang') || 'es',
  seed: localStorage.getItem('ae_seed') || 'obsidian',
  mode: localStorage.getItem('ae_mode') || 'dark',
  view: 'home',
  activeMission: 'gaming_competitivo',
  pwrForgeForm: 'laptop',
  pwrForgeMode: 'competitive',
  pwrForgeBoost: 'auto',
  pwrForgeEpp: 'auto',
  pwrForgeParking: 'auto',
  gpuVendor: 'nvidia',
  forgeMode: 'competitive',
  forgeHz: 60,
  forgeFpsMode: 'auto',
  forgeCustomFps: 141,
  forgeUll: 'on',
  forgePower: 'auto',
  forgeVsync: 'auto',
  forgeShader: 'unlimited',
  forgeTex: 'auto',
  forgePrefGpu: 'auto',
  optimizedGames: new Set(),
  cat: 'ALL',
  risk: 'ALL',
  pendingOnly: false,
  search: '',
  selected: new Set(),
  inspectedId: null,
  isBusy: false,
  cmdkIndex: 0,
  data: null
};

const t = (k) => i18n[state.lang][k] || k;

function riskPill(risk) {
  const m = RISK_META[risk] || { icon: 'CIRCLE', es: risk, en: risk };
  return `<span class="ae-tag ${escapeHtml(risk)}">${ICONS[m.icon]}<span>${escapeHtml(state.lang === 'en' ? m.en : m.es)}</span></span>`;
}

function showToast(msg) {
  const el = document.getElementById('toast');
  el.textContent = msg;
  el.classList.add('show');
  clearTimeout(window._aeToast);
  window._aeToast = setTimeout(() => el.classList.remove('show'), 3600);
}

function setBusy(busy) {
  state.isBusy = busy;
  ['btn-apply-sel', 'btn-revert-sel', 'btn-mission-apply', 'home-restore-pt', 'home-refresh', 'vault-restore-pt', 'btn-restore-nvidia', 'btn-forge-apply', 'btn-restore-power', 'btn-pwr-forge-apply', 'btn-pwr-forge-export', 'btn-apply-amd-safe', 'insp-direct'].forEach(id => {
    const el = document.getElementById(id);
    if (el) el.disabled = busy;
  });
  document.querySelectorAll('[data-nip], [data-game-idx], [data-pwr-activate], [data-pwr-delete]').forEach(el => { el.disabled = busy; });
}

let _confirmResolver = null;
function setModalBackgroundInert(flag) {
  [document.querySelector('.ae-topbar'), document.querySelector('main'), document.getElementById('action-bar')].forEach(el => {
    if (el) el.inert = Boolean(flag);
  });
}
function closeConfirm(result) {
  const bd = document.getElementById('confirm-backdrop');
  if (bd) bd.hidden = true;
  setModalBackgroundInert(false);
  if (_confirmResolver) {
    const fn = _confirmResolver;
    _confirmResolver = null;
    fn(Boolean(result));
  }
}
function askConfirm({ eyebrow, title, body, bullets = [], confirmLabel, okLabel, cancelLabel, danger = false }) {
  if (_confirmResolver) return Promise.resolve(false);
  const es = state.lang !== 'en';
  const bd = document.getElementById('confirm-backdrop');
  if (!bd) return Promise.resolve(true);
  document.getElementById('confirm-eyebrow').textContent = eyebrow || (es ? 'CONFIRMACIÓN' : 'CONFIRMATION');
  document.getElementById('confirm-title').textContent = title || (es ? '¿Continuar?' : 'Continue?');
  document.getElementById('confirm-body').textContent = body || '';
  const listEl = document.getElementById('confirm-list');
  if (bullets.length) {
    listEl.innerHTML = bullets.map(b => `<li>${escapeHtml(b)}</li>`).join('');
    listEl.hidden = false;
  } else {
    listEl.innerHTML = '';
    listEl.hidden = true;
  }
  const okBtn = document.getElementById('confirm-ok');
  const cancelBtn = document.getElementById('confirm-cancel');
  okBtn.textContent = confirmLabel || okLabel || (es ? 'Confirmar' : 'Confirm');
  cancelBtn.textContent = cancelLabel || (es ? 'Cancelar' : 'Cancel');
  okBtn.className = `ae-btn ${danger ? 'danger-tonal' : 'filled'} sm`;
  setModalBackgroundInert(true);
  bd.hidden = false;
  cancelBtn.focus();
  return new Promise(resolve => { _confirmResolver = resolve; });
}

function collectBatchWarnings(ids) {
  const es = state.lang !== 'en';
  const byId = new Map((state.data?.tweaks || []).map(x => [x.id, x]));
  const warnings = [];
  const hasId = (id) => ids.includes(id);
  if (hasId('sys-vbs-off')) {
    warnings.push(es
      ? 'VBS & Hyper-V (Peligro): baja la seguridad frente a malware y desactiva la virtualización.'
      : 'VBS & Hyper-V (Danger): lowers malware protection and turns off virtualization.');
  }
  if (hasId('sys-hvci-off')) {
    warnings.push(es
      ? 'Integridad de memoria (HVCI): reduce la protección de núcleo de Windows (reversible).'
      : 'Memory Integrity (HVCI): lowers Windows kernel integrity protection (reversible).');
  }
  if (hasId('pack-bloatware-xbox')) {
    warnings.push(es
      ? 'Bloatware & Xbox Pack: desactiva OneDrive, Game Bar y servicios Xbox (puede romper Game Pass/Minecraft).'
      : 'Bloatware & Xbox Pack: disables OneDrive sync, Game Bar, and Xbox services (may break Game Pass/Minecraft).');
  }
  if (hasId('pack-qol-privacy')) {
    warnings.push(es
      ? 'QoL & Privacy Pack: oculta el Centro de notificaciones y desactiva efectos visuales de Windows.'
      : 'QoL & Privacy Pack: hides Action Center/Notifications and turns off Windows visual effects.');
  }
  if (hasId('net-ndu-off')) {
    warnings.push(es
      ? 'Driver Ndu: perderás el historial de uso de datos por aplicación en Configuración.'
      : 'Ndu driver: removes per-app network data usage history in Windows Settings.');
  }
  if (hasId('sys-memcompression-off')) {
    warnings.push(es
      ? 'Compresión de memoria: puede aumentar la paginación si tu equipo tiene poca RAM.'
      : 'Memory Compression: may increase disk paging on low-RAM PCs.');
  }
  const highOrDanger = ids.filter(id => ['High', 'Danger'].includes(byId.get(id)?.risk));
  if (highOrDanger.length) {
    warnings.push(es
      ? `Incluye ${highOrDanger.length} ajuste(s) Avanzado/Peligro. Mide antes y después.`
      : `Includes ${highOrDanger.length} Advanced/Danger tweak(s). Benchmark before and after.`);
  }
  const needsReboot = ids.some(id => /reinicio|reboot/i.test(`${byId.get(id)?.why || ''} ${byId.get(id)?.whyEn || ''}`));
  if (needsReboot) {
    warnings.push(es
      ? 'Al menos un ajuste requiere reiniciar Windows para surtir efecto.'
      : 'At least one tweak requires a Windows reboot to take effect.');
  }
  return warnings;
}

function applyAppearance() {
  localStorage.setItem('ae_seed', state.seed);
  localStorage.setItem('ae_mode', state.mode);
  document.documentElement.setAttribute('data-seed', state.seed);
  document.documentElement.setAttribute('data-mode', state.mode);
  document.querySelectorAll('#palette-popover [data-seed]').forEach(s => s.classList.toggle('active', s.dataset.seed === state.seed));
  document.getElementById('mode-icon').innerHTML = state.mode === 'dark' ? ICONS.SUN : ICONS.MOON;
  if (invoke) {
    invoke('set_window_backdrop', { theme: state.mode === 'light' ? 'win11-light' : 'win11-dark' }).catch(() => {});
  }
}

function applyLang(lang) {
  state.lang = lang;
  localStorage.setItem('ae_lang', lang);
  document.documentElement.lang = lang;
  document.getElementById('lang-label').textContent = lang.toUpperCase();
  document.querySelectorAll('#lang-popover [data-lang]').forEach(b => b.classList.toggle('active', b.dataset.lang === lang));
  document.getElementById('tweaks-search').placeholder = t('search_ph');
  document.getElementById('cmdk-input').placeholder = t('cmdk_input_ph');
  document.querySelectorAll('[data-i18n]').forEach(el => { el.textContent = t(el.dataset.i18n); });
  renderAll();
}

function switchView(view) {
  state.view = view;
  document.querySelectorAll('.ae-nav-pill[data-view]').forEach(b => b.classList.toggle('active', b.dataset.view === view));
  document.querySelectorAll('.ae-view').forEach(v => v.classList.toggle('active', v.id === 'view-' + view));
  if (view === 'home' && state.data) animateReadinessRing(window._lastScore || 0);
}

function animateCounter(el, targetScore, dur = 680) {
  if (!el) return;
  const clamped = Math.max(0, Math.min(100, Math.round(Number(targetScore) || 0)));
  if (window.matchMedia?.('(prefers-reduced-motion: reduce)').matches) {
    el.textContent = String(clamped);
    return;
  }
  const start = performance.now();
  function tick(now) {
    const p = Math.min(1, (now - start) / dur);
    const eased = 1 - Math.pow(1 - p, 3);
    el.textContent = String(Math.round(eased * clamped));
    if (p < 1) requestAnimationFrame(tick);
  }
  requestAnimationFrame(tick);
}

function animateReadinessRing(targetScore) {
  window._lastScore = targetScore;
  const arc = document.getElementById('readiness-arc');
  const numEl = document.getElementById('readiness-score');
  const circ = 2 * Math.PI * 41;
  arc.style.transition = 'none';
  arc.style.strokeDashoffset = circ.toFixed(1);
  requestAnimationFrame(() => {
    requestAnimationFrame(() => {
      arc.style.transition = 'stroke-dashoffset 0.9s cubic-bezier(0.22, 1, 0.36, 1)';
      arc.style.strokeDashoffset = (circ * (1 - targetScore / 100)).toFixed(1);
    });
  });
  animateCounter(numEl, targetScore, 680);
}

function getValidMissionIds(key) {
  if (!state.data) return [];
  const hw = state.data.hardware || {};
  const hasNv = Boolean(hw.hasNvidia) || (hw.gpus || []).some(g => /nvidia|rtx|gtx/i.test(g));
  const hasAmdGpu = Boolean(hw.hasAmd) || (hw.gpus || []).some(g => /radeon|amd/i.test(g));
  const isAmdCpu = Boolean(hw.isAmdCpu) || /ryzen|amd/i.test(hw.cpu || '');
  const isIntelCpu = Boolean(hw.isIntelCpu) || /intel/i.test(hw.cpu || '');
  const isLaptop = Boolean(hw.isLaptop);
  const buildNum = Number(hw.build) || 0;
  const onBattery = isLaptop && hw.powerState && hw.powerState !== 'AC';
  const lowRam = Boolean(hw.ramGb && hw.ramGb <= 8);
  const acOnlyIds = new Set(['power-boost-aggressive', 'cpu-unpark']);
  const byId = new Map((state.data.tweaks || []).filter(x => !x.informational).map(x => [x.id, x]));

  const out = [];
  const seen = new Set();
  const pushIfCompat = (id) => {
    if (seen.has(id) || !byId.has(id)) return;
    const tw = byId.get(id);
    const reqHw = (tw.hardware || 'All').toLowerCase();
    if (reqHw === 'nvidia' && !hasNv) return;
    if (reqHw === 'amdgpu' && !hasAmdGpu) return;
    if (reqHw === 'amd' && !isAmdCpu) return;
    if (reqHw === 'intel' && !isIntelCpu) return;
    if (reqHw === 'laptop' && !isLaptop) return;
    if (id === 'sys-global-timer-res' && buildNum > 0 && buildNum < 22000) return;
    if (onBattery && acOnlyIds.has(id)) return;
    if (lowRam && (id === 'cpu-svchost-split' || id === 'sys-memcompression-off')) return;
    seen.add(id);
    out.push(id);
  };

  (state.data.presets?.[key] || []).forEach(pushIfCompat);

  // Auto-include detected game priority tweaks when not already covered by pack-allgames-priority
  if (!seen.has('pack-allgames-priority') && (key === 'gaming_competitivo' || key === 'avanzado' || key === 'uso_general')) {
    const games = state.data.games || [];
    const gameMap = [
      [/valorant/i, 'game-valorant-priority'],
      [/counter-strike|cs2/i, 'game-cs2-priority'],
      [/fortnite/i, 'game-fortnite-priority'],
      [/apex/i, 'game-apex-priority'],
      [/warzone|call of duty/i, 'game-warzone-priority'],
      [/the finals/i, 'game-thefinals-priority'],
      [/fc\s*24/i, 'game-fc24-priority'],
      [/fivem/i, 'game-fivem-priority']
    ];
    games.forEach(g => {
      for (const [re, tid] of gameMap) {
        if (re.test(g.name || '')) pushIfCompat(tid);
      }
    });
  }
  return out;
}

function renderHardwareIntelligence() {
  const hw = state.data.hardware || {};
  const tweaks = state.data.tweaks || [];
  const applied = tweaks.filter(x => x.applied).length;
  const total = tweaks.length;
  const games = state.data.games || [];
  const nips = state.data.nips || [];

  document.getElementById('nav-tweaks-count').textContent = total;
  const adminBadge = document.getElementById('admin-badge');
  if (state.data.isAdmin === false) {
    adminBadge.textContent = t('no_admin_warn');
    adminBadge.hidden = false;
  } else {
    adminBadge.hidden = true;
  }

  const hasNv = (hw.gpus || []).some(g => /nvidia|rtx|gtx/i.test(g));

  // Auto-select form factor, GPU vendor, Hz & Forge modes on first hardware load
  if (!window._aeAutoPicked) {
    window._aeAutoPicked = true;
    const cpuStr = hw.cpu || '';
    state.pwrForgeForm = hw.isLaptop ? 'laptop' : 'desktop';
    if (hw.isAmdCpu || /ryzen|amd/i.test(cpuStr)) state.pwrForgeMode = 'ryzen_cppc2';
    else if (hw.isIntelCpu || /intel/i.test(cpuStr)) state.pwrForgeMode = 'intel_hybrid';
    else state.pwrForgeMode = hw.isLaptop ? 'thermal_silent' : 'competitive';
    const hasAmdOnly = (hw.gpus || []).some(g => /radeon|amd/i.test(g)) && !hasNv;
    state.gpuVendor = hasAmdOnly ? 'amd' : 'nvidia';
    const hz = Math.max(30, Math.min(540, Number(hw.refreshHz) || 60));
    state.forgeHz = hz;
    state.forgeCustomFps = Math.max(30, hz - 3);
    if (hw.isLaptop) state.forgeMode = 'laptop_thermal';
    else if (hz >= 120) state.forgeMode = 'gsync_vrr';
    else state.forgeMode = 'competitive';
    syncPowerAndGpuTabs();
  }

  // Dynamic Hardware-Aware Headline
  const hl = document.getElementById('intel-headline');
  const sub = document.getElementById('intel-sub');
  if (hw.ramGb && hw.ramGb <= 8 && hw.isLaptop) {
    hl.textContent = state.lang === 'en'
      ? '8 GB Laptop detected — focus on free RAM & thermals.'
      : 'Laptop con 8 GB detectada — prioriza RAM libre y estabilidad térmica.';
    sub.textContent = state.lang === 'en'
      ? `Instead of blind checkboxes, pick a mission tuned for low-memory laptops with 1-click rollback.`
      : `En vez de marcar ${total} opciones a ciegas, elige una misión afinada para tu equipo con reversión en 1 clic.`;
  } else {
    hl.textContent = t('home_title');
    sub.textContent = t('home_sub');
  }

  // Readiness SVG Ring (animated sweep + count-up)
  const score = Math.min(100, 58 + Math.round((applied / Math.max(1, total)) * 34) + (games.length ? 4 : 0) + (nips.length ? 4 : 0));
  animateReadinessRing(score);
  document.getElementById('ring-applied-txt').textContent = state.lang === 'en'
    ? `${applied} / ${total} active contracts`
    : `${applied} / ${total} contratos activos`;
  document.getElementById('vault-status').textContent = state.lang === 'en'
    ? `${applied} contract(s) currently active in your signed HMAC journal.`
    : `${applied} contrato(s) activo(s) actualmente en tu journal firmado con HMAC.`;

  // Hardware Dossier
  document.getElementById('hw-form-badge').textContent = hw.isLaptop ? 'LAPTOP' : 'DESKTOP';
  document.getElementById('hw-cpu').textContent = hw.cpu || '—';
  document.getElementById('hw-gpu').textContent = (hw.gpus || []).join(' / ') || '—';
  document.getElementById('hw-ram').textContent = `${hw.ramGb || '?'} GB RAM`;

  const insights = [];
  if (hw.ramGb && hw.ramGb <= 8) insights.push(state.lang === 'en' ? 'RAM Priority' : 'Prioridad RAM 8 GB');
  if (hw.isLaptop) insights.push(state.lang === 'en' ? 'Thermal Safe' : 'Térmica Laptop');
  if (hasNv) {
    const gpuStr = (hw.gpus || []).join(' ');
    insights.push(/\brtx\b/i.test(gpuStr) ? 'NVIDIA RTX Ready' : 'NVIDIA GTX Ready');
  }
  document.getElementById('hw-insights').innerHTML = insights.map(x => `<span class="ae-tag accent">${escapeHtml(x)}</span>`).join('');
}

function renderMissions() {
  const grid = document.getElementById('mission-grid');
  grid.innerHTML = MISSIONS.map(m => {
    const ids = getValidMissionIds(m.key);
    const sel = state.activeMission === m.key;
    return `
      <button type="button" class="ae-mission-card ${sel ? 'selected' : ''}" data-mission="${m.key}">
        <div class="ae-mission-top">
          <span class="ae-icon-box ${sel ? 'accent' : ''}">${ICONS[m.icon]}</span>
          ${riskPill(m.badge)}
        </div>
        <div>
          <h2>${escapeHtml(state.lang === 'en' ? m.en : m.es)}</h2>
          <p class="ae-sub small">${escapeHtml(state.lang === 'en' ? m.descEn : m.descEs)}</p>
        </div>
        <div class="ae-mission-foot">
          <span>${ids.length} ${state.lang === 'en' ? 'tweaks' : 'ajustes'}</span>
          <span>${sel ? (state.lang === 'en' ? 'Selected' : 'Activa') : '→'}</span>
        </div>
      </button>`;
  }).join('');

  grid.querySelectorAll('[data-mission]').forEach(btn => {
    btn.addEventListener('click', () => {
      state.activeMission = btn.dataset.mission;
      renderMissions();
    });
  });

  // Update Live Mission Preview Dock
  const meta = MISSIONS.find(m => m.key === state.activeMission) || MISSIONS[0];
  const ids = getValidMissionIds(meta.key);
  const byId = new Map((state.data?.tweaks || []).map(x => [x.id, x]));
  const already = ids.filter(id => byId.get(id)?.applied).length;
  const fresh = ids.length - already;
  document.getElementById('dock-eyebrow').textContent = state.lang === 'en' ? 'SELECTED MISSION' : 'MISIÓN SELECCIONADA';
  document.getElementById('dock-title').textContent = state.lang === 'en' ? meta.en : meta.es;
  document.getElementById('dock-summary').textContent = state.lang === 'en'
    ? `${ids.length} total tweaks · ${fresh} new to apply · ${already} already active on your PC`
    : `${ids.length} ajustes en total · ${fresh} nuevos por aplicar · ${already} ya activos en tu PC`;
}

function renderGames() {
  const list = document.getElementById('games-list');
  const games = state.data.games || [];
  const es = state.lang !== 'en';
  if (!games.length) {
    list.innerHTML = `<div class="ae-tile"><div class="ae-tile-left"><span class="ae-icon-box ae-tile-icon">${ICONS.GAME}</span><div><div class="ae-tile-title">${es ? 'Sin juegos detectados' : 'No games detected'}</div><div class="ae-sub small">${es ? 'Se detectarán automáticamente en Steam, Epic o Riot.' : 'Steam, Epic, and Riot titles appear here automatically.'}</div></div></div></div>`;
    return;
  }
  list.innerHTML = games.map((g, idx) => {
    const gKey = g.key || g.name;
    const isOpt = state.optimizedGames.has(gKey);
    const canOpt = Boolean(g.executable || /valorant|cs2|counter-strike|fortnite|apex|warzone/i.test(g.name || ''));
    return `
    <div class="ae-tile">
      <div class="ae-tile-left">
        <span class="ae-icon-box ae-tile-icon ${isOpt ? 'accent' : ''}">${ICONS.GAME}</span>
        <div>
          <div class="ae-tile-title">${escapeHtml(g.name)}</div>
          <div class="ae-sub small">${escapeHtml(g.platform)}${isOpt ? ` · ${es ? 'CPU/IO + GPU Alto' : 'High CPU/IO + dGPU'}` : ''}</div>
        </div>
      </div>
      ${canOpt ? `<button type="button" class="ae-btn ${isOpt ? 'tonal' : 'filled'} ae-game-opt-btn" data-game-idx="${idx}">${escapeHtml(isOpt ? (es ? 'Revertir' : 'Revert') : (es ? 'Optimizar' : 'Optimize'))}</button>`
        : `<span class="ae-tag accent">OK</span>`}
    </div>`;
  }).join('');

  list.querySelectorAll('[data-game-idx]').forEach(btn => {
    btn.addEventListener('click', async () => {
      const g = games[Number(btn.dataset.gameIdx)];
      if (!g) return;
      if (!invoke) { showToast(t('toast_preview_only')); return; }
      if (state.isBusy) { showToast(t('toast_busy')); return; }
      const gKey = g.key || g.name;
      const revert = state.optimizedGames.has(gKey);
      let exe = g.executable || '';
      if (!exe) {
        if (/valorant/i.test(g.name)) exe = 'VALORANT-Win64-Shipping.exe';
        else if (/counter-strike|cs2/i.test(g.name)) exe = 'cs2.exe';
        else if (/fortnite/i.test(g.name)) exe = 'FortniteClient-Win64-Shipping.exe';
        else if (/apex/i.test(g.name)) exe = 'r5apex.exe';
        else if (/warzone|call of duty/i.test(g.name)) exe = 'cod.exe';
      }
      if (!exe) { showToast(es ? 'No se encontró ejecutable para este juego.' : 'No executable found for this game.'); return; }
      setBusy(true);
      showToast(revert ? `${es ? 'Revirtiendo' : 'Reverting'} ${g.name}...` : `${es ? 'Optimizando' : 'Optimizing'} ${g.name}...`);
      try {
        const res = await invoke('optimize_detected_game', {
          payload: {
            name: g.name,
            executable: exe,
            installDir: g.installDir || '',
            preset: 'competitive',
            revert
          }
        });
        if (res.ok) {
          if (revert) state.optimizedGames.delete(gKey);
          else state.optimizedGames.add(gKey);
          renderGames();
        }
        showToast(res.message || (res.ok ? 'OK' : 'Error'));
      } catch (e) { showToast(String(e)); }
      finally { setBusy(false); }
    });
  });
}

function syncPowerAndGpuTabs() {
  document.querySelectorAll('#pwr-form-tabs [data-pform]').forEach(b => b.classList.toggle('active', b.dataset.pform === state.pwrForgeForm));
  document.querySelectorAll('#gpu-vendor-tabs [data-vendor]').forEach(b => b.classList.toggle('active', b.dataset.vendor === state.gpuVendor));
  const nvPanel = document.getElementById('gpu-panel-nvidia');
  const amdPanel = document.getElementById('gpu-panel-amd');
  const isNv = state.gpuVendor === 'nvidia';
  if (nvPanel && amdPanel) {
    nvPanel.hidden = !isNv;
    amdPanel.hidden = isNv;
  }
  const restoreNvBtn = document.getElementById('btn-restore-nvidia');
  const openNpiBtn = document.getElementById('btn-open-npi');
  if (restoreNvBtn) restoreNvBtn.hidden = !isNv;
  if (openNpiBtn) openNpiBtn.hidden = !isNv;
}

function computePowerForgePreview(mode, boostMode, eppProfile, coreParking, isLaptop, cpuVendor = 'auto') {
  const compPreset = cpuVendor === 'intel'
    ? { acCores: 100, dcCores: 15, acBoost: 2, dcBoost: 3, acEpp: 0, dcEpp: 65, acAspm: 0, dcMaxCpu: 100 }
    : (cpuVendor === 'amd'
      ? { acCores: 100, dcCores: 10, acBoost: isLaptop ? 4 : 2, dcBoost: 3, acEpp: 0, dcEpp: 65, acAspm: 0, dcMaxCpu: 100 }
      : { acCores: 100, dcCores: 10, acBoost: 2, dcBoost: 3, acEpp: 0, dcEpp: 65, acAspm: 0, dcMaxCpu: 100 });
  const presets = {
    competitive: compPreset,
    thermal_silent: { acCores: 50, dcCores: 5, acBoost: 4, dcBoost: 0, acEpp: 33, dcEpp: 75, acAspm: 1, dcMaxCpu: 85 },
    ryzen_cppc2: { acCores: 100, dcCores: 10, acBoost: isLaptop ? 4 : 2, dcBoost: 3, acEpp: isLaptop ? 15 : 10, dcEpp: 65, acAspm: 0, dcMaxCpu: 100 },
    intel_hybrid: { acCores: 100, dcCores: 15, acBoost: isLaptop ? 4 : 2, dcBoost: 3, acEpp: isLaptop ? 15 : 5, dcEpp: 65, acAspm: 0, dcMaxCpu: 100 }
  };
  const d = presets[mode] || presets.competitive;
  const acBoost = boostMode === 'aggressive' ? 2 : (boostMode === 'efficient_aggressive' ? 4 : (boostMode === 'disabled' ? 0 : d.acBoost));
  const acEpp = eppProfile === 'max_perf' ? 0 : (eppProfile === 'balanced' ? 33 : (eppProfile === 'eco' ? 65 : d.acEpp));
  const acCores = coreParking === 'unpark_all' ? 100 : (coreParking === 'balanced' ? 50 : (coreParking === 'windows_default' ? 10 : d.acCores));
  const dcCores = isLaptop ? d.dcCores : 10;
  const dcBoost = isLaptop ? d.dcBoost : 3;
  const dcEpp = isLaptop ? d.dcEpp : 50;
  const dcMaxCpu = isLaptop ? d.dcMaxCpu : 100;
  const boostLbl = (v) => ({ 0: 'Disabled (0)', 1: 'Enabled (1)', 2: 'Aggressive (2)', 3: 'Efficient Enabled (3)', 4: 'Efficient Aggressive (4)' }[v] || String(v));
  const boostShort = (v) => ({ 0: 'Off', 2: 'Aggr.', 4: 'Eff. Aggr.' }[v] || String(v));
  return { acCores, dcCores, acBoost, dcBoost, acEpp, dcEpp, acAspm: d.acAspm, dcMaxCpu, defBoost: d.acBoost, defEpp: d.acEpp, defCores: d.acCores, boostLbl, boostShort };
}

function renderPowerForge() {
  const modesGrid = document.getElementById('pwr-forge-modes-grid');
  const tableHost = document.getElementById('pwr-forge-preview-table');
  const hwBadge = document.getElementById('pwr-forge-hw-badge');
  const activeNameEl = document.getElementById('pwr-active-name');
  if (!modesGrid || !tableHost) return;
  const es = state.lang !== 'en';
  const hw = state.data?.hardware || {};
  const isLaptop = state.pwrForgeForm === 'laptop';
  const detectedCpuVendor = (hw.isAmdCpu || /ryzen|amd/i.test(hw.cpu || ''))
    ? 'amd'
    : ((hw.isIntelCpu || /intel/i.test(hw.cpu || '')) ? 'intel' : 'auto');
  const isAmd = state.pwrForgeMode === 'ryzen_cppc2' || (state.pwrForgeMode !== 'intel_hybrid' && detectedCpuVendor === 'amd');
  const isIntel = state.pwrForgeMode === 'intel_hybrid' || (!isAmd && detectedCpuVendor === 'intel');
  const cpuVendor = isAmd ? 'AMD Ryzen' : (isIntel ? 'Intel Core' : 'CPU');
  if (hwBadge) {
    hwBadge.textContent = `${isLaptop ? 'Laptop AC/DC' : 'Desktop AC'} · ${cpuVendor} · Min CPU 5%`;
  }
  const activeBadgeEl = document.getElementById('pwr-active-badge');
  if (activeNameEl) {
    const apName = state.data?.activePowerPlan?.name;
    const apGuid = state.data?.activePowerPlan?.guid;
    activeNameEl.textContent = apName
      ? `${es ? 'Activo' : 'Active'}: ${apName}`
      : (es ? 'Plan activo: Windows' : 'Active plan: Windows');
    if (activeBadgeEl && apName) {
      activeBadgeEl.title = apGuid ? `${apName} (${apGuid})` : apName;
    }
  }

  document.querySelectorAll('#pwr-form-tabs [data-pform]').forEach(b => b.classList.toggle('active', b.dataset.pform === state.pwrForgeForm));

  modesGrid.innerHTML = POWER_FORGE_MODES.map(m => {
    const sel = state.pwrForgeMode === m.id;
    const tagTxt = m.id === 'competitive' && detectedCpuVendor !== 'auto'
      ? `Auto · ${detectedCpuVendor === 'amd' ? 'AMD Ryzen' : 'Intel Core'}`
      : (es ? m.tagEs : m.tagEn);
    const descTxt = m.id === 'competitive' && detectedCpuVendor === 'amd'
      ? (es
        ? `Auto-detectado AMD Ryzen (${isLaptop ? 'Laptop' : 'Escritorio'}): 100% núcleos, EPP 0% CPPC2 y Boost ${isLaptop ? 'Agresivo efic.' : 'Agresivo'}.`
        : `Auto-detected AMD Ryzen (${isLaptop ? 'Laptop' : 'Desktop'}): 100% cores, 0% CPPC2 EPP & ${isLaptop ? 'Efficient Aggressive' : 'Aggressive'} Boost.`)
      : (m.id === 'competitive' && detectedCpuVendor === 'intel'
        ? (es
          ? 'Auto-detectado Intel Core: 100% núcleos, EPP 0%, Boost Agresivo y prioridad híbrida a P-Cores.'
          : 'Auto-detected Intel Core: 100% cores, 0% EPP, Aggressive Boost & hybrid P-Core priority.')
        : (es ? m.descEs : m.descEn));
    return `
      <button type="button" class="ae-mission-card ${sel ? 'selected' : ''}" data-pforge-mode="${m.id}">
        <div class="ae-mission-top">
          <span class="ae-icon-box ${sel ? 'accent' : ''}">${ICONS[m.icon]}</span>
          <span class="ae-tag ${sel ? 'accent' : ''}">${escapeHtml(tagTxt)}</span>
        </div>
        <div>
          <h3>${escapeHtml(es ? m.es : m.en)}</h3>
          <p class="ae-sub small">${escapeHtml(descTxt)}</p>
        </div>
      </button>`;
  }).join('');

  modesGrid.querySelectorAll('[data-pforge-mode]').forEach(btn => {
    btn.addEventListener('click', () => {
      state.pwrForgeMode = btn.dataset.pforgeMode;
      renderPowerPlans();
    });
  });

  const p = computePowerForgePreview(state.pwrForgeMode, state.pwrForgeBoost, state.pwrForgeEpp, state.pwrForgeParking, isLaptop, detectedCpuVendor);

  // CPU-adaptive labels & dynamic Auto hints
  const eppLblEl = document.getElementById('pwr-epp-lbl');
  if (eppLblEl) eppLblEl.textContent = isAmd ? 'EPP (AMD CPPC2)' : (isIntel ? 'EPP (INTEL HWP)' : 'EPP (CPPC2 / HWP)');
  const boostAutoBtn = document.getElementById('pboost-auto-btn');
  if (boostAutoBtn) boostAutoBtn.textContent = `Auto (${p.boostShort(p.defBoost)})`;
  const eppAutoBtn = document.getElementById('pepp-auto-btn');
  if (eppAutoBtn) eppAutoBtn.textContent = `Auto (${p.defEpp}%)`;
  const parkAutoBtn = document.getElementById('ppark-auto-btn');
  if (parkAutoBtn) parkAutoBtn.textContent = `Auto (${p.defCores}%)`;

  document.querySelectorAll('#pwr-boost-tabs [data-pboost]').forEach(b => b.classList.toggle('active', b.dataset.pboost === state.pwrForgeBoost));
  document.querySelectorAll('#pwr-epp-tabs [data-pepp]').forEach(b => b.classList.toggle('active', b.dataset.pepp === state.pwrForgeEpp));
  document.querySelectorAll('#pwr-parking-tabs [data-ppark]').forEach(b => b.classList.toggle('active', b.dataset.ppark === state.pwrForgeParking));

  const paramsLbl = document.getElementById('pwr-params-summary-lbl');
  if (paramsLbl) {
    paramsLbl.textContent = isLaptop
      ? (es ? `AC: ${p.acCores}% núcleos · ${p.boostShort(p.acBoost)} · EPP ${p.acEpp}%  |  DC: ${p.dcCores}% · Máx. ${p.dcMaxCpu}%` : `AC: ${p.acCores}% cores · ${p.boostShort(p.acBoost)} · EPP ${p.acEpp}%  |  DC: ${p.dcCores}% · Max ${p.dcMaxCpu}%`)
      : (es ? `Escritorio AC: ${p.acCores}% núcleos · ${p.boostShort(p.acBoost)} · EPP ${p.acEpp}% · Mín. 5%` : `Desktop AC: ${p.acCores}% cores · ${p.boostShort(p.acBoost)} · EPP ${p.acEpp}% · Min 5%`);
  }

  const rows = [
    [es ? 'Estacionamiento de núcleos mín. (CPMINCORES)' : 'Core Parking Min (CPMINCORES)', `${p.acCores}%${p.acCores === 100 ? (es ? ' (Sin aparcar)' : ' (Unparked)') : ''}`, `${p.dcCores}% (${es ? 'Ahorro' : 'Saver'})`],
    [es ? 'Modo Boost (PERFBOOSTMODE)' : 'Boost Mode (PERFBOOSTMODE)', p.boostLbl(p.acBoost), p.boostLbl(p.dcBoost)],
    [isAmd ? (es ? 'Preferencia de energía (CPPC2)' : 'Energy Perf Preference (CPPC2)') : (isIntel ? (es ? 'Preferencia de energía (Intel HWP)' : 'Energy Perf Preference (Intel HWP)') : (es ? 'Preferencia de energía (PERFEPP)' : 'Energy Perf Preference (PERFEPP)')), `${p.acEpp}%`, `${p.dcEpp}%`],
    [es ? 'Estado CPU mín. / máx. (Longevidad)' : 'Min / Max CPU State (Longevity)', es ? '5% / 100% (C-States seguros)' : '5% / 100% (C-States Safe)', `5% / ${p.dcMaxCpu}%`],
    [es ? 'PCIe ASPM y suspensión USB selectiva' : 'PCIe ASPM & USB Selective Suspend', `${p.acAspm === 0 ? (es ? 'ASPM desactivado' : 'ASPM Off') : (es ? 'ASPM moderado' : 'ASPM Moderate')} · ${es ? 'USB desactivado' : 'USB Off'}`, es ? 'ASPM ahorro máx. · USB activo' : 'ASPM Max Savings · USB On'],
    [es ? 'Reposo de disco (NVMe / SSD)' : 'Disk Idle Timeout (NVMe / SSD)', es ? 'Nunca (0s)' : 'Never (0s)', '5 min (300s)']
  ];
  if (state.pwrForgeMode === 'intel_hybrid' || (state.pwrForgeMode === 'competitive' && detectedCpuVendor === 'intel')) {
    rows.splice(4, 0, [es ? 'Planificador Híbrido (P-Core / E-Core)' : 'Hybrid Scheduler (P-Core / E-Core)', 'Prefer P-Cores (2)', es ? 'Automático (5)' : 'Automatic (5)']);
  }

  tableHost.innerHTML = `
    <table class="ae-acdc-table">
      <thead>
        <tr>
          <th>${escapeHtml(es ? 'Parámetro powercfg (Base: Equilibrado)' : 'powercfg Parameter (Base: Balanced)')}</th>
          <th>${escapeHtml(es ? 'Corriente (AC)' : 'Plugged In (AC)')}</th>
          ${isLaptop ? `<th>${escapeHtml(es ? 'Batería (DC)' : 'On Battery (DC)')}</th>` : ''}
        </tr>
      </thead>
      <tbody>
        ${rows.map(([k, ac, dc]) => `
          <tr>
            <td>${escapeHtml(k)}</td>
            <td class="ae-acdc-ac">${escapeHtml(ac)}</td>
            ${isLaptop ? `<td class="ae-acdc-dc">${escapeHtml(dc)}</td>` : ''}
          </tr>`).join('')}
      </tbody>
    </table>`;

  renderInstalledPowerPlans();
}

function renderInstalledPowerPlans() {
  const host = document.getElementById('pwr-installed-list');
  const countEl = document.getElementById('pwr-installed-count');
  if (!host) return;
  const es = state.lang !== 'en';
  const plans = state.data?.installedPowerPlans || [];
  if (countEl) {
    countEl.textContent = es
      ? `${plans.length} ${plans.length === 1 ? 'plan' : 'planes'}`
      : `${plans.length} ${plans.length === 1 ? 'plan' : 'plans'}`;
  }
  if (!plans.length) {
    host.innerHTML = `<p class="ae-sub small">${escapeHtml(es ? 'No se detectaron planes instalados.' : 'No installed power plans detected.')}</p>`;
    return;
  }
  host.innerHTML = plans.map(pl => {
    const isAct = Boolean(pl.active);
    const isProt = Boolean(pl.protected);
    const shortGuid = String(pl.guid || '').slice(0, 8);
    return `
      <div class="ae-installed-pwr-row ${isAct ? 'active' : ''}">
        <div class="ae-installed-pwr-info">
          <div class="ae-installed-pwr-title">
            <span>${escapeHtml(pl.name || pl.guid)}</span>
            ${isAct ? `<span class="ae-tag safe">${escapeHtml(es ? 'Activo' : 'Active')}</span>` : ''}
            ${isProt ? `<span class="ae-tag">${escapeHtml(es ? 'Base Windows' : 'Windows Base')}</span>` : ''}
          </div>
          <span class="ae-installed-pwr-guid" title="${escapeHtml(pl.guid)}">GUID: ${escapeHtml(shortGuid)}…</span>
        </div>
        <div class="ae-installed-pwr-actions">
          ${!isAct ? `<button type="button" class="ae-btn tonal sm" data-pwr-activate="${escapeHtml(pl.guid)}">${escapeHtml(es ? 'Activar' : 'Activate')}</button>` : ''}
          ${!isProt ? `<button type="button" class="ae-btn danger-tonal sm" data-pwr-delete="${escapeHtml(pl.guid)}" data-pwr-name="${escapeHtml(pl.name || pl.guid)}">${escapeHtml(es ? 'Eliminar' : 'Delete')}</button>` : ''}
        </div>
      </div>`;
  }).join('');

  host.querySelectorAll('[data-pwr-activate]').forEach(btn => {
    btn.addEventListener('click', async () => {
      if (!invoke) { showToast(t('toast_preview_only')); return; }
      if (state.isBusy) { showToast(t('toast_busy')); return; }
      setBusy(true);
      try {
        const res = await invoke('activate_installed_power_plan', { guid: btn.dataset.pwrActivate });
        if (state.data) {
          if (res.activePowerPlan?.name) state.data.activePowerPlan = res.activePowerPlan;
          if (Array.isArray(res.installedPowerPlans)) state.data.installedPowerPlans = res.installedPowerPlans;
          renderPowerForge();
        }
        showToast(res.message || (res.ok ? 'OK' : 'Error'));
      } catch (e) { showToast(String(e)); }
      finally { setBusy(false); }
    });
  });

  host.querySelectorAll('[data-pwr-delete]').forEach(btn => {
    btn.addEventListener('click', async () => {
      if (!invoke) { showToast(t('toast_preview_only')); return; }
      if (state.isBusy) { showToast(t('toast_busy')); return; }
      const pName = btn.dataset.pwrName || btn.dataset.pwrDelete;
      const confirmed = await askConfirm({
        eyebrow: es ? 'ELIMINAR PLAN' : 'DELETE PLAN',
        title: es ? `¿Eliminar "${pName}"?` : `Delete "${pName}"?`,
        body: es
          ? 'El plan se quitará permanentemente de Windows. Si está activo, se restaurará Windows Equilibrado automáticamente.'
          : 'The plan will be permanently removed from Windows. If it is active, Windows Balanced will be restored automatically.',
        confirmLabel: es ? 'Eliminar plan' : 'Delete plan',
        danger: true
      });
      if (!confirmed) return;
      setBusy(true);
      showToast(es ? `Eliminando ${pName}...` : `Deleting ${pName}...`);
      try {
        const res = await invoke('delete_installed_power_plan', { guid: btn.dataset.pwrDelete });
        if (state.data) {
          if (res.activePowerPlan?.name) state.data.activePowerPlan = res.activePowerPlan;
          if (Array.isArray(res.installedPowerPlans)) state.data.installedPowerPlans = res.installedPowerPlans;
          renderPowerForge();
        }
        showToast(res.ok ? (es ? `Eliminado: ${pName}` : `Deleted: ${pName}`) : (res.message || 'Error'));
      } catch (e) { showToast(String(e)); }
      finally { setBusy(false); }
    });
  });
}

function renderPowerPlans() {
  renderPowerForge();
  const bars = document.getElementById('power-comparison-bars');
  if (!bars) return;
  const es = state.lang !== 'en';
  const isLaptop = state.pwrForgeForm === 'laptop';
  const list = [
    { id: 'competitive', name: es ? 'Competitivo' : 'Competitive', lat: 97, boost: 95, therm: isLaptop ? 76 : 82, bat: isLaptop ? 86 : 40 },
    { id: 'ryzen_cppc2', name: 'AMD Ryzen', lat: 94, boost: 95, therm: isLaptop ? 88 : 86, bat: isLaptop ? 90 : 52 },
    { id: 'intel_hybrid', name: 'Intel Core', lat: 95, boost: 94, therm: isLaptop ? 86 : 84, bat: isLaptop ? 88 : 50 },
    { id: 'thermal_silent', name: es ? 'Térmico / Equil.' : 'Thermal / Bal.', lat: 84, boost: 83, therm: 96, bat: 95 },
    { id: 'win_balanced', name: es ? 'Win Equilibrado' : 'Win Balanced', lat: 74, boost: 79, therm: 95, bat: 98 }
  ];

  const axes = [
    { key: 'lat', title: es ? 'Respuesta y Latencia (Core Parking / EPP)' : 'Response & Latency (Core Parking / EPP)' },
    { key: 'boost', title: es ? 'Estabilidad de Boost en Juegos' : 'In-Game Boost Stability' },
    { key: 'therm', title: es ? 'Control Térmico y Ruido' : 'Thermal & Fan Noise Control' },
    { key: 'bat', title: isLaptop ? (es ? 'Eficiencia en Batería (DC)' : 'Battery Efficiency (DC)') : (es ? 'Eficiencia en Reposo (Min 5%)' : 'Idle Efficiency (5% Min)') }
  ];
  bars.innerHTML = axes.map(ax => `
    <div class="ae-bar-group">
      <div class="ae-bar-metric">${escapeHtml(ax.title)}</div>
      ${list.map((p, i) => {
        const isSel = p.id === state.pwrForgeMode;
        return `
        <div class="ae-bar-row ${isSel ? 'is-top' : ''}">
          <span class="ae-bar-lbl">${escapeHtml(p.name)}</span>
          <div class="ae-bar-track"><div class="ae-bar-fill ${isSel ? 'p1' : (i < 3 ? 'p2' : 'p4')}" style="width:${p[ax.key]}%"></div></div>
          <span class="ae-bar-val">${p[ax.key]}%</span>
        </div>`;
      }).join('')}
    </div>`).join('');
}

function renderNvidiaComparison() {
  const host = document.getElementById('nv-comparison-bars');
  if (!host) return;
  const es = state.lang !== 'en';
  const commLbl = es ? 'Comunitarios' : 'Community';
  const stockLbl = es ? 'Driver Stock' : 'Stock Driver';
  const metrics = [
    {
      title: es ? 'Estabilidad 1% Lows & Shader Cache' : '1% Low Stability & Shader Cache',
      rows: [
        ['NIP FORGE', 96, 'p1', true],
        [commLbl, 85, 'p2', false],
        [stockLbl, 68, 'p4', false]
      ]
    },
    {
      title: es ? 'Latencia + GPU Preferida (Optimus)' : 'Latency + Preferred GPU (Optimus)',
      rows: [
        ['NIP FORGE', 97, 'p1', true],
        [commLbl, 88, 'p2', false],
        [stockLbl, 62, 'p4', false]
      ]
    },
    {
      title: es ? 'Calibración Hz / FRL V3 + RTX & GTX' : 'Hz / FRL V3 Calibration + RTX & GTX',
      rows: [
        ['NIP FORGE', 100, 'p1', true],
        [commLbl, 54, 'p2', false],
        [stockLbl, 80, 'p4', false]
      ]
    },
    {
      title: es ? 'Limpieza sin Bloat / Flags Legacy' : 'Cleanliness (Zero Legacy SLI/3D Bloat)',
      rows: [
        ['NIP FORGE', 99, 'p1', true],
        [commLbl, 38, 'p2', false],
        [stockLbl, 90, 'p4', false]
      ]
    }
  ];
  host.innerHTML = metrics.map(m => `
    <div class="ae-bar-group">
      <div class="ae-bar-metric">${escapeHtml(m.title)}</div>
      ${m.rows.map(([lbl, val, cls, top]) => `
        <div class="ae-bar-row ${top ? 'is-top' : ''}">
          <span class="ae-bar-lbl">${escapeHtml(lbl)}</span>
          <div class="ae-bar-track"><div class="ae-bar-fill ${cls}" style="width:${val}%"></div></div>
          <span class="ae-bar-val">${val}%</span>
        </div>`).join('')}
    </div>`).join('');
}

function computeForgePreviewFps(mode, hz, fpsMode, customFps) {
  const safeHz = Math.max(30, Math.min(540, Number(hz) || 60));
  if (fpsMode === 'off') return 0;
  if (fpsMode === 'hz_minus_3') return Math.max(30, safeHz - 3);
  if (fpsMode === 'custom') return Math.max(20, Math.min(1000, Number(customFps) || safeHz));
  if (mode === 'competitive') return 0;
  if (mode === 'gsync_vrr') return Math.max(30, safeHz - 3);
  if (mode === 'laptop_thermal') return safeHz >= 120 ? Math.max(30, safeHz - 3) : safeHz;
  if (mode === 'streaming') return safeHz >= 240 ? 180 : (safeHz >= 120 ? 120 : 60);
  return 0;
}

function renderNipForge() {
  const modesGrid = document.getElementById('forge-modes-grid');
  const specsHost = document.getElementById('forge-preview-specs');
  const hwBadge = document.getElementById('forge-hw-badge');
  if (!modesGrid || !specsHost) return;
  const es = state.lang !== 'en';
  const hw = state.data?.hardware || {};
  const hz = Math.max(30, Math.min(540, Number(state.forgeHz) || Number(hw.refreshHz) || 60));
  if (hwBadge) {
    hwBadge.textContent = `${hz} Hz · ${hw.isLaptop ? 'Laptop' : 'Desktop'} · RTX & GTX`;
  }

  // Detected monitor Hz quick-select pills
  const hzPillsHost = document.getElementById('forge-hz-pills');
  const hzInput = document.getElementById('forge-hz-input');
  const customFpsWrap = document.getElementById('forge-custom-fps-wrap');
  const customFpsInput = document.getElementById('forge-custom-fps-input');
  if (hzInput && document.activeElement !== hzInput) hzInput.value = hz;
  if (customFpsWrap) customFpsWrap.hidden = state.forgeFpsMode !== 'custom';
  if (customFpsInput && document.activeElement !== customFpsInput) customFpsInput.value = state.forgeCustomFps;
  if (hzPillsHost) {
    const detectedRates = Array.isArray(hw.refreshRates) && hw.refreshRates.length ? hw.refreshRates : [Number(hw.refreshHz) || 60];
    const quickRates = [...new Set([...detectedRates, 60, 144, 165, 240])].sort((a, b) => a - b).slice(0, 5);
    hzPillsHost.innerHTML = quickRates.map(r => `<button type="button" class="ae-hz-pill ${r === hz ? 'active' : ''}" data-set-hz="${r}">${r}Hz</button>`).join('');
    hzPillsHost.querySelectorAll('[data-set-hz]').forEach(b => {
      b.addEventListener('click', () => {
        state.forgeHz = Number(b.dataset.setHz) || 60;
        renderNipForge();
      });
    });
  }

  modesGrid.innerHTML = FORGE_MODES.map(m => {
    const sel = state.forgeMode === m.id;
    return `
      <button type="button" class="ae-mission-card ${sel ? 'selected' : ''}" data-forge-mode="${m.id}">
        <div class="ae-mission-top">
          <span class="ae-icon-box ${sel ? 'accent' : ''}">${ICONS[m.icon]}</span>
          <span class="ae-tag ${sel ? 'accent' : ''}">${escapeHtml(es ? m.tagEs : m.tagEn)}</span>
        </div>
        <div>
          <h3>${escapeHtml(es ? m.es : m.en)}</h3>
          <p class="ae-sub small">${escapeHtml(es ? m.descEs : m.descEn)}</p>
        </div>
      </button>`;
  }).join('');

  modesGrid.querySelectorAll('[data-forge-mode]').forEach(btn => {
    btn.addEventListener('click', () => {
      state.forgeMode = btn.dataset.forgeMode;
      renderNipForge();
    });
  });

  document.querySelectorAll('#forge-fps-tabs [data-fps-mode]').forEach(b => b.classList.toggle('active', b.dataset.fpsMode === state.forgeFpsMode));
  document.querySelectorAll('#forge-ull-tabs [data-ull]').forEach(b => b.classList.toggle('active', b.dataset.ull === state.forgeUll));
  document.querySelectorAll('#forge-power-tabs [data-nvpwr]').forEach(b => b.classList.toggle('active', b.dataset.nvpwr === state.forgePower));
  document.querySelectorAll('#forge-vsync-tabs [data-vsync]').forEach(b => b.classList.toggle('active', b.dataset.vsync === state.forgeVsync));
  document.querySelectorAll('#forge-shader-tabs [data-shader]').forEach(b => b.classList.toggle('active', b.dataset.shader === state.forgeShader));
  document.querySelectorAll('#forge-tex-tabs [data-tex]').forEach(b => b.classList.toggle('active', b.dataset.tex === state.forgeTex));
  document.querySelectorAll('#forge-prefgpu-tabs [data-prefgpu]').forEach(b => b.classList.toggle('active', b.dataset.prefgpu === state.forgePrefGpu));

  const fpsCap = computeForgePreviewFps(state.forgeMode, hz, state.forgeFpsMode, state.forgeCustomFps);
  const powerLbl = state.forgePower === 'max_perf' ? (es ? 'Máximo rendimiento' : 'Prefer Max Performance')
    : (state.forgePower === 'optimal' ? (es ? 'Optimal Power (Fresco)' : 'Optimal Power (Cool)')
      : (state.forgePower === 'adaptive' ? (es ? 'Adaptativo' : 'Adaptive')
        : (state.forgeMode === 'laptop_thermal' ? (es ? 'Optimal Power (Fresco)' : 'Optimal Power (Cool)') : (es ? 'Máximo rendimiento' : 'Prefer Max Performance'))));

  const vsyncLbl = state.forgeVsync === 'off' ? 'Force Off'
    : (state.forgeVsync === 'on' ? 'Force On (G-Sync)'
      : (state.forgeVsync === 'app' ? (es ? 'Controlado por app' : 'App Controlled')
        : (state.forgeMode === 'gsync_vrr' ? 'Force On (G-Sync Ceiling)' : (state.forgeMode === 'laptop_thermal' ? (es ? 'Controlado por app' : 'App Controlled') : 'Force Off'))));

  const ullLbl = state.forgeUll === 'ultra' ? 'Ultra' : (state.forgeUll === 'off' ? 'Off' : 'On (Reflex-Safe)');
  const shaderLbl = state.forgeShader === '10gb' ? '10 GB' : (state.forgeShader === 'default' ? 'Driver Default' : (es ? 'Ilimitado' : 'Unlimited'));
  const texLbl = state.forgeTex === 'high_perf' ? (es ? 'Alto rendimiento' : 'High Performance')
    : (state.forgeTex === 'perf' ? (es ? 'Rendimiento' : 'Performance')
      : (state.forgeTex === 'quality' ? (es ? 'Calidad' : 'Quality')
        : ((state.forgeMode === 'laptop_thermal' || state.forgeMode === 'streaming') ? (es ? 'Rendimiento' : 'Performance') : (es ? 'Alto rendimiento' : 'High Performance'))));
  const forceDgpu = state.forgePrefGpu === 'high_perf' || (state.forgePrefGpu === 'auto' && state.forgeMode !== 'laptop_thermal');
  const prefGpuLbl = forceDgpu ? (es ? 'NVIDIA Alto Rendimiento' : 'High-Perf NVIDIA Processor') : 'Auto-Select (Optimus)';
  const bgFps = state.forgeMode === 'streaming' ? '60 FPS (OBS)' : '30 FPS';
  const gsyncOn = state.forgeMode === 'gsync_vrr' || state.forgeVsync === 'on';
  const flagCount = 24 + (gsyncOn ? 2 : 0);

  const specsLbl = document.getElementById('forge-specs-summary-lbl');
  if (specsLbl) {
    specsLbl.textContent = `${fpsCap === 0 ? (es ? 'Sin límite FPS' : 'Uncapped') : `${fpsCap} FPS`} · V-Sync ${vsyncLbl.split(' ')[0]} · ${prefGpuLbl} · ${flagCount} flags`;
  }

  const items = [
    [es ? 'GPU Preferida (Optimus)' : 'Preferred GPU (Optimus)', prefGpuLbl],
    [es ? 'Energía GPU' : 'GPU Power', powerLbl],
    ['Frame Rate Limiter V3', fpsCap === 0 ? (es ? 'Sin límite' : 'Uncapped') : `${fpsCap} FPS (${hz}Hz)`],
    ['Vertical Sync', vsyncLbl],
    ['Ultra Low Latency', ullLbl],
    [es ? 'Shader Cache / Texturas' : 'Shader Cache / Textures', `${shaderLbl} · ${texLbl}`],
    [es ? 'Fondo / Ansel / Flags' : 'Bg Cap / Ansel / Flags', `${bgFps} · Ansel Off · ${flagCount} flags`]
  ];
  specsHost.innerHTML = items.map(([k, v]) => `<div class="ae-spec-item"><span>${escapeHtml(k)}</span><strong>${escapeHtml(v)}</strong></div>`).join('');
}

function renderNips() {
  renderNipForge();
  renderNvidiaComparison();
  // Only show user-added custom .nip files (exclude static ISOMETRY_NVIDIA.nip and generated ISOMETRY_FORGE_*.nip)
  const nips = (state.data.nips || []).filter(n => n.name !== 'ISOMETRY_NVIDIA.nip' && !n.name.startsWith('ISOMETRY_FORGE_'));
  const cards = document.getElementById('nip-cards');
  if (!nips.length) {
    cards.innerHTML = '';
  } else {
    cards.innerHTML = nips.map(n => `
      <div class="ae-card">
        <div class="ae-card-head">
          <span class="ae-icon-box">${ICONS.GPU}</span>
          <span class="ae-tag">${escapeHtml(n.sizeKb)} KB</span>
        </div>
        <h4 class="ae-card-title">${escapeHtml(n.name)}</h4>
        <p class="ae-sub small">Profiles\\NIP\\${escapeHtml(n.name)}</p>
        <div class="ae-card-foot"><button class="ae-btn tonal sm" data-nip="${escapeHtml(n.name)}">${escapeHtml(t('import_nip'))}</button></div>
      </div>`).join('');
  }
  document.querySelectorAll('[data-nip]').forEach(btn => {
    btn.onclick = async () => {
      if (!invoke) { showToast(t('toast_preview_only')); return; }
      if (state.isBusy) { showToast(t('toast_busy')); return; }
      setBusy(true);
      showToast(`${t('import_nip')}: ${btn.dataset.nip}...`);
      try {
        const res = await invoke('import_nip', { filename: btn.dataset.nip });
        showToast(res.ok ? `OK: ${btn.dataset.nip}` : `Error (${res.code})`);
      } catch (e) { showToast(String(e)); }
      finally { setBusy(false); }
    };
  });
}

function renderWinSettings() {
  const grid = document.getElementById('win-settings-grid');
  grid.innerHTML = WIN_SETTINGS.map(w => `
    <div class="ae-card">
      <div class="ae-card-head"><span class="ae-icon-box">${ICONS[w.icon]}</span></div>
      <h3 class="ae-card-title">${escapeHtml(state.lang === 'en' ? w.en : w.es)}</h3>
      <p class="ae-sub small ae-win-desc">${escapeHtml(state.lang === 'en' ? w.descEn : w.descEs)}</p>
      <div class="ae-card-foot"><button class="ae-btn tonal sm" data-win="${escapeHtml(w.uri)}">${escapeHtml(t('open_cfg'))}</button></div>
    </div>`).join('');
  grid.querySelectorAll('[data-win]').forEach(b => {
    b.addEventListener('click', () => {
      if (!invoke) { showToast(t('toast_preview_only')); return; }
      invoke('open_win_setting', { uri: b.dataset.win }).catch(e => showToast(String(e)));
    });
  });
}

function renderChips() {
  const seen = new Map();
  (state.data.tweaks || []).forEach(x => {
    const lbl = state.lang === 'en' ? x.categoryEn : x.category;
    if (!seen.has(lbl)) seen.set(lbl, { en: x.categoryEn, count: 0 });
    seen.get(lbl).count++;
  });
  const cats = [['ALL', { en: 'ALL', count: (state.data.tweaks || []).length }], ...seen.entries()];
  const formatCat = (lbl) => (lbl === 'ALL' ? t('all') : (lbl === 'Perfiles' ? 'Juegos' : (lbl === 'Profiles' ? 'Games' : lbl)));
  document.getElementById('cat-chips').innerHTML = cats.map(([lbl, info]) =>
    `<button class="ae-rail-btn ${state.cat === lbl ? 'active' : ''}" data-cat="${escapeHtml(lbl)}"><span class="ae-rail-btn-l">${lbl === 'ALL' ? ICONS.ALL : getCatIcon(info.en)}<span>${escapeHtml(formatCat(lbl))}</span></span><span class="ae-rail-cnt">${info.count}</span></button>`
  ).join('');
  document.querySelectorAll('[data-cat]').forEach(b => b.addEventListener('click', () => {
    state.cat = b.dataset.cat; renderChips(); renderTweaks();
  }));

  const risks = ['ALL', 'Safe', 'Medium', 'High', 'Danger', 'APPLIED'];
  const riskHtml = risks.map(r => {
    const lbl = r === 'ALL' ? t('all') : (r === 'APPLIED' ? t('applied') : (state.lang === 'en' ? RISK_META[r].en : RISK_META[r].es));
    return `<button class="ae-rail-btn ${state.risk === r ? 'active' : ''}" data-risk="${r}"><span class="ae-rail-btn-l"><span>${escapeHtml(lbl)}</span></span></button>`;
  }).join('');
  document.getElementById('risk-chips').innerHTML = riskHtml +
    `<button class="ae-rail-btn ${state.pendingOnly ? 'active' : ''}" id="toggle-pending"><span class="ae-rail-btn-l">${ICONS.CIRCLE}<span>${escapeHtml(t('pending_only'))}</span></span></button>`;

  document.querySelectorAll('[data-risk]').forEach(b => b.addEventListener('click', () => {
    state.risk = b.dataset.risk; renderChips(); renderTweaks();
  }));
  document.getElementById('toggle-pending').addEventListener('click', () => {
    state.pendingOnly = !state.pendingOnly; renderChips(); renderTweaks();
  });
}

function toggleSelection(id, restoreFocus = false) {
  const item = state.data?.tweaks?.find(x => x.id === id);
  if (!item || item.informational) return;
  if (state.selected.has(id)) state.selected.delete(id);
  else state.selected.add(id);
  state.inspectedId = id;
  renderTweaks();
  showInspector(item);
  renderActionBar();
  if (restoreFocus) {
    const el = document.querySelector(`.ae-tweak-row[data-id="${CSS.escape(id)}"]`);
    if (el) el.focus({ preventScroll: true });
  }
}

function renderTweaks() {
  if (!state.data) return;
  const list = document.getElementById('tweaks-list');
  const q = state.search.toLowerCase().trim();
  const filtered = (state.data.tweaks || []).filter(x => {
    const catName = state.lang === 'en' ? x.categoryEn : x.category;
    const title = (state.lang === 'en' ? x.nameEn : x.name).toLowerCase();
    const why = (state.lang === 'en' ? x.whyEn : x.why).toLowerCase();
    if (state.cat !== 'ALL' && catName !== state.cat) return false;
    if (state.pendingOnly && x.applied) return false;
    if (state.risk === 'APPLIED' && !x.applied) return false;
    if (state.risk !== 'ALL' && state.risk !== 'APPLIED' && x.risk !== state.risk) return false;
    if (q && !title.includes(q) && !why.includes(q) && !x.id.toLowerCase().includes(q)) return false;
    return true;
  });

  const countEl = document.getElementById('tweaks-result-count');
  if (countEl) countEl.textContent = `${filtered.length} ${state.lang === 'en' ? 'tweaks' : 'ajustes'}`;

  if (!filtered.length) {
    list.innerHTML = `<div class="ae-card ae-empty-card"><p class="ae-sub">${escapeHtml(t('no_tweaks_match'))}</p></div>`;
    document.getElementById('inspector').innerHTML = `<span class="ae-eyebrow">${state.lang === 'en' ? 'INSPECTOR' : 'INSPECTOR'}</span><p class="ae-sub small">${state.lang === 'en' ? 'Select a tweak or adjust filters to inspect its safety contract and rollback steps.' : 'Selecciona un ajuste o cambia los filtros para ver su contrato de seguridad y cómo revertirlo.'}</p>`;
    return;
  }

  const es = state.lang !== 'en';
  list.innerHTML = filtered.map(x => {
    const sel = state.selected.has(x.id);
    const isQueuedApply = !x.applied && sel;
    const isQueuedRevert = Boolean(x.applied) && sel;
    const isOn = (Boolean(x.applied) && !sel) || isQueuedApply;
    const insp = state.inspectedId === x.id;
    const title = state.lang === 'en' ? x.nameEn : x.name;
    const desc = state.lang === 'en' ? x.whyEn : x.why;
    const catName = state.lang === 'en' ? x.categoryEn : x.category;
    const statusTag = isQueuedRevert
      ? `<span class="ae-tag danger">${ICONS.UNDO}<span>${escapeHtml(es ? 'Por revertir' : 'To revert')}</span></span>`
      : (x.applied
        ? `<span class="ae-tag accent">${ICONS.CHECK}<span>${escapeHtml(t('applied'))}</span></span>`
        : (isQueuedApply
          ? `<span class="ae-tag accent">${ICONS.BOLT}<span>${escapeHtml(t('queued'))}</span></span>`
          : `<span class="ae-tag">${ICONS.CIRCLE}<span>${escapeHtml(t('not_applied'))}</span></span>`));
    return `
      <div class="ae-tweak-row ${isOn ? 'is-on' : ''} ${isQueuedApply ? 'selected' : ''} ${isQueuedRevert ? 'queued-revert' : ''} ${insp ? 'inspecting' : ''}" data-id="${escapeHtml(x.id)}" tabindex="0" role="switch" aria-checked="${isOn}" aria-label="${escapeHtml(title)}">
        <div class="ae-tweak-left">
          <span class="ae-icon-box">${getCatIcon(x.categoryEn)}</span>
          <div class="ae-tweak-body">
            <div class="ae-tweak-head">
              <span class="ae-tweak-title">${escapeHtml(title)}</span>
              ${riskPill(x.risk)}
            </div>
            <div class="ae-tweak-desc">${escapeHtml(desc)}</div>
            <div class="ae-tweak-meta">
              ${statusTag}
              <span>${escapeHtml(catName)}</span>
            </div>
          </div>
        </div>
        <div class="ae-switch" aria-hidden="true"><svg viewBox="0 0 24 24"><polyline points="20 6 9 17 4 12"/></svg></div>
      </div>`;
  }).join('');

  list.querySelectorAll('.ae-tweak-row').forEach(row => {
    const item = state.data.tweaks.find(x => x.id === row.dataset.id);
    const focusInspect = () => {
      state.inspectedId = item.id;
      list.querySelectorAll('.ae-tweak-row.inspecting').forEach(el => el.classList.remove('inspecting'));
      row.classList.add('inspecting');
      showInspector(item);
    };
    row.addEventListener('mouseenter', focusInspect);
    row.addEventListener('focus', focusInspect);
    row.addEventListener('click', () => toggleSelection(item.id));
    row.addEventListener('keydown', e => {
      if (e.key === ' ' || e.key === 'Enter') { e.preventDefault(); toggleSelection(item.id, true); }
    });
  });

  const target = filtered.find(x => x.id === state.inspectedId) || filtered[0];
  state.inspectedId = target.id;
  showInspector(target);
}

async function runBatch(action, ids) {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  if (!ids.length) return;
  const es = state.lang !== 'en';
  if (action === 'apply') {
    const warnings = collectBatchWarnings(ids);
    if (warnings.length) {
      const okGo = await askConfirm({
        eyebrow: es ? 'REVISIÓN ANTES DE APLICAR' : 'REVIEW BEFORE APPLYING',
        title: es
          ? `¿Aplicar ${ids.length} ajuste(s) con cambios sensibles?`
          : `Apply ${ids.length} tweak(s) with sensitive changes?`,
        body: es
          ? 'Todos los cambios quedan registrados en Journal.json para revertirse en 1 clic, pero conviene revisar estos efectos:'
          : 'All changes are logged in Journal.json for 1-click rollback, but please review these trade-offs first:',
        bullets: warnings,
        confirmLabel: es ? `Aplicar ${ids.length}` : `Apply ${ids.length}`,
        danger: warnings.some(w => /Peligro|Danger|VBS/i.test(w))
      });
      if (!okGo) return;
    }
  }
  setBusy(true);
  showToast(action === 'apply'
    ? (es ? `Aplicando ${ids.length}...` : `Applying ${ids.length}...`)
    : (es ? `Revirtiendo ${ids.length}...` : `Reverting ${ids.length}...`));
  try {
    const cmd = action === 'apply' ? 'apply_tweaks' : 'revert_tweaks';
    const r = await invoke(cmd, { payload: { ids } });
    const okCount = action === 'apply' ? (r.applied || 0) : (r.reverted ?? r.applied ?? 0);
    const errMsg = Array.isArray(r.messages)
      ? (r.messages.find(m => /^(Error|Bloqueado)/i.test(String(m))) || r.messages[r.messages.length - 1] || '')
      : '';
    const detail = r.failed && errMsg ? ` — ${errMsg}` : '';
    showToast(`OK: ${okCount} · ${es ? 'Fallos' : 'Failed'}: ${r.failed || 0}${detail}`);
    await refreshData();
    // Clear from selection any ID whose live state now reflects the completed action
    const liveById = new Map((state.data?.tweaks || []).map(x => [x.id, x]));
    ids.forEach(id => {
      const live = liveById.get(id);
      if (r.ok || (action === 'apply' && live?.applied) || (action === 'revert' && !live?.applied)) {
        state.selected.delete(id);
      }
    });
    renderTweaks();
    renderActionBar();
  } catch (e) { showToast(String(e)); }
  finally { setBusy(false); }
}

function showInspector(item) {
  const ins = document.getElementById('inspector');
  const title = state.lang === 'en' ? item.nameEn : item.name;
  const why = state.lang === 'en' ? item.whyEn : item.why;
  const sel = state.selected.has(item.id);
  ins.innerHTML = `
    <div class="ae-card-head ae-mb-0">
      <span class="ae-eyebrow accent">${escapeHtml(t('inspector_eyebrow'))}</span>
      ${riskPill(item.risk)}
    </div>
    <h3>${escapeHtml(title)}</h3>
    <p class="ae-sub">${escapeHtml(why)}</p>
    <div class="ae-impact-box">
      <span class="ae-eyebrow">${escapeHtml(t('impact_title'))}</span>
      <div class="ae-impact-row ${item.applied ? 'ae-impact-accent' : 'ae-impact-default'}">
        ${item.applied ? ICONS.CHECK : ICONS.CIRCLE}
        <span>${escapeHtml(item.applied ? t('already_active') : t('will_apply'))}</span>
      </div>
      <div class="ae-impact-row ae-impact-accent">
        ${ICONS.UNDO}
        <span>${escapeHtml(t('rollback_txt'))}</span>
      </div>
    </div>
    <div class="ae-meta-box">
      <span><strong>ID:</strong> ${escapeHtml(item.id)}</span>
      <span><strong>Hardware:</strong> ${escapeHtml(item.hardware)}</span>
      <span><strong>${escapeHtml(state.lang === 'en' ? 'Status' : 'Estado')}:</strong> <strong class="${item.applied ? 'ae-impact-accent' : 'ae-impact-default'}">${escapeHtml(item.applied ? t('applied') : t('not_applied'))}</strong></span>
    </div>
    ${item.informational ? '' : `
    <div class="ae-insp-actions">
      <button class="ae-btn ${sel ? 'tonal' : 'filled'} sm" id="insp-queue">${escapeHtml(item.applied
        ? (sel ? (state.lang === 'en' ? 'Cancel revert' : 'Cancelar reversión') : (state.lang === 'en' ? 'Queue to revert' : 'Marcar para revertir'))
        : (sel ? t('remove_queue') : t('add_queue')))}</button>
      <button class="ae-btn ${item.applied ? 'danger-tonal' : 'tonal'} sm" id="insp-direct">${escapeHtml(item.applied ? t('revert_one') : t('apply_one'))}</button>
    </div>`}
  `;
  const qBtn = document.getElementById('insp-queue');
  if (qBtn) qBtn.onclick = () => toggleSelection(item.id);
  const dBtn = document.getElementById('insp-direct');
  if (dBtn) dBtn.onclick = () => runBatch(item.applied ? 'revert' : 'apply', [item.id]);
}

function renderActionBar() {
  const bar = document.getElementById('action-bar');
  const applyBtn = document.getElementById('btn-apply-sel');
  const revertBtn = document.getElementById('btn-revert-sel');
  const n = state.selected.size;
  let toApply = 0, toRevert = 0;
  state.selected.forEach(id => {
    const it = state.data?.tweaks?.find(x => x.id === id);
    if (it?.applied) toRevert++; else toApply++;
  });
  const parts = [];
  if (toApply > 0) parts.push(state.lang === 'en' ? `${toApply} to apply` : `${toApply} por aplicar`);
  if (toRevert > 0) parts.push(state.lang === 'en' ? `${toRevert} to revert` : `${toRevert} por revertir`);
  document.getElementById('selection-count').textContent = parts.join(' · ') || `0 ${t('selected_lbl')}`;
  if (applyBtn) applyBtn.hidden = toApply === 0;
  if (revertBtn) revertBtn.hidden = toRevert === 0;
  bar.classList.toggle('show', n > 0);
}

/* Ctrl+K Command Palette */
function getCmdkItems(query) {
  const q = query.toLowerCase().trim();
  const items = [];
  MISSIONS.forEach(m => items.push({
    type: 'Misión', title: state.lang === 'en' ? m.en : m.es, sub: `${getValidMissionIds(m.key).length} ajustes`,
    run: () => { state.activeMission = m.key; switchView('home'); renderMissions(); }
  }));
  POWER_FORGE_MODES.forEach(pm => items.push({
    type: 'Power Forge', title: state.lang === 'en' ? pm.en : pm.es, sub: 'ISOMETRY POWER FORGE (powercfg)',
    run: () => { state.pwrForgeMode = pm.id; switchView('power'); renderPowerPlans(); }
  }));
  (state.data?.tweaks || []).forEach(x => items.push({
    type: state.lang === 'en' ? x.categoryEn : x.category,
    title: state.lang === 'en' ? x.nameEn : x.name,
    sub: x.id,
    run: () => { state.inspectedId = x.id; state.cat = 'ALL'; state.risk = 'ALL'; state.search = ''; document.getElementById('tweaks-search').value = ''; switchView('tweaks'); renderChips(); renderTweaks(); }
  }));
  WIN_SETTINGS.forEach(w => items.push({
    type: 'Windows', title: state.lang === 'en' ? w.en : w.es, sub: w.uri,
    run: () => {
      switchView('system');
      if (invoke) invoke('open_win_setting', { uri: w.uri }).catch(e => showToast(String(e)));
    }
  }));
  return items.filter(it => !q || it.title.toLowerCase().includes(q) || it.sub.toLowerCase().includes(q) || it.type.toLowerCase().includes(q)).slice(0, 10);
}

function renderCmdk() {
  const input = document.getElementById('cmdk-input');
  const list = document.getElementById('cmdk-results');
  const items = getCmdkItems(input.value);
  state.cmdkIndex = Math.min(state.cmdkIndex, Math.max(0, items.length - 1));
  list.innerHTML = items.map((it, idx) => `
    <button class="ae-cmdk-item ${idx === state.cmdkIndex ? 'active' : ''}" data-idx="${idx}">
      <div><div class="ae-cmdk-title">${escapeHtml(it.title)}</div><small>${escapeHtml(it.sub)}</small></div>
      <span class="ae-tag">${escapeHtml(it.type)}</span>
    </button>`).join('');
  list.querySelectorAll('.ae-cmdk-item').forEach(b => {
    b.onclick = () => { items[Number(b.dataset.idx)].run(); closeCmdk(); };
  });
  window._cmdkItems = items;
}

function openCmdk() {
  const bd = document.getElementById('cmdk-backdrop');
  bd.hidden = false;
  const inp = document.getElementById('cmdk-input');
  inp.value = '';
  state.cmdkIndex = 0;
  renderCmdk();
  inp.focus();
}
function closeCmdk() { document.getElementById('cmdk-backdrop').hidden = true; }

function renderAll() {
  renderWinSettings();
  if (!state.data) {
    renderPowerPlans();
    return;
  }
  renderHardwareIntelligence();
  renderPowerPlans();
  renderMissions();
  renderGames();
  renderNips();
  renderChips();
  renderTweaks();
  renderActionBar();
}

async function refreshData() {
  const errBanner = document.getElementById('load-error-banner');
  if (!invoke) {
    if (errBanner) errBanner.hidden = true;
    state.data = DEV_PREVIEW_DATA;
    renderAll();
    return true;
  }
  try {
    state.data = await invoke('load_initial_data');
    if (errBanner) errBanner.hidden = true;
    state.optimizedGames = new Set(
      (state.data.games || []).filter(g => g.optimized).map(g => g.key || g.name)
    );
    renderAll();
    return true;
  } catch (e) {
    if (errBanner) {
      document.getElementById('load-error-title').textContent = t('load_err_title');
      document.getElementById('load-error-detail').textContent = `${t('load_err_hint')} (${String(e)})`;
      document.getElementById('load-error-retry').textContent = t('load_err_retry');
      errBanner.hidden = false;
    }
    showToast('Error: ' + e);
    return false;
  }
}

function closePopovers() {
  document.getElementById('palette-popover').classList.remove('open');
  document.getElementById('lang-popover').classList.remove('open');
}

// Event Wiring
const brandHome = document.getElementById('brand-home');
if (brandHome) {
  brandHome.addEventListener('click', () => switchView('home'));
  brandHome.addEventListener('keydown', e => {
    if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); switchView('home'); }
  });
}
document.querySelectorAll('.ae-nav-pill[data-view]').forEach(b => b.addEventListener('click', () => switchView(b.dataset.view)));
document.getElementById('home-go-nvidia').addEventListener('click', () => switchView('nvidia'));
document.querySelectorAll('#pwr-form-tabs [data-pform]').forEach(b => b.addEventListener('click', () => {
  state.pwrForgeForm = b.dataset.pform;
  renderPowerPlans();
}));
document.querySelectorAll('#pwr-boost-tabs [data-pboost]').forEach(b => b.addEventListener('click', () => {
  state.pwrForgeBoost = b.dataset.pboost;
  renderPowerForge();
}));
document.querySelectorAll('#pwr-epp-tabs [data-pepp]').forEach(b => b.addEventListener('click', () => {
  state.pwrForgeEpp = b.dataset.pepp;
  renderPowerForge();
}));
document.querySelectorAll('#pwr-parking-tabs [data-ppark]').forEach(b => b.addEventListener('click', () => {
  state.pwrForgeParking = b.dataset.ppark;
  renderPowerForge();
}));
const runPowerForge = async (exportPow) => {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  setBusy(true);
  showToast(exportPow
    ? (state.lang === 'en' ? 'Forging & exporting .pow plan...' : 'Forjando y exportando plan .pow...')
    : (state.lang === 'en' ? 'Forging & activating power plan...' : 'Forjando y activando plan de energía...'));
  try {
    const hw = state.data?.hardware || {};
    const cpuVendor = (hw.isAmdCpu || /ryzen|amd/i.test(hw.cpu || ''))
      ? 'amd'
      : ((hw.isIntelCpu || /intel/i.test(hw.cpu || '')) ? 'intel' : 'auto');
    const res = await invoke('forge_and_apply_power_plan', {
      payload: {
        mode: state.pwrForgeMode,
        boostMode: state.pwrForgeBoost,
        eppProfile: state.pwrForgeEpp,
        coreParking: state.pwrForgeParking,
        cpuVendor,
        isLaptop: state.pwrForgeForm === 'laptop',
        exportPow
      }
    });
    if (state.data) {
      if (res.activePowerPlan?.name) state.data.activePowerPlan = res.activePowerPlan;
      if (Array.isArray(res.installedPowerPlans)) state.data.installedPowerPlans = res.installedPowerPlans;
      renderPowerForge();
    }
    if (res.ok) {
      const msg = res.exportedPath
        ? `OK: ${res.name} · ${res.exportedPath}`
        : (res.message || `OK: ${res.name} (${res.settingCount} params)`);
      showToast(msg);
    } else {
      showToast(res.message || 'Error');
    }
  } catch (e) { showToast(String(e)); }
  finally { setBusy(false); }
};
const pwrApplyBtn = document.getElementById('btn-pwr-forge-apply');
if (pwrApplyBtn) pwrApplyBtn.addEventListener('click', () => runPowerForge(false));
const pwrExportBtn = document.getElementById('btn-pwr-forge-export');
if (pwrExportBtn) pwrExportBtn.addEventListener('click', () => runPowerForge(true));
const pwrRestoreBtn = document.getElementById('btn-restore-power');
if (pwrRestoreBtn) pwrRestoreBtn.addEventListener('click', async () => {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  setBusy(true);
  showToast(state.lang === 'en' ? 'Restoring Windows Balanced...' : 'Restaurando Windows Equilibrado...');
  try {
    const res = await invoke('apply_power_plan', { planId: 'win-balanced' });
    if (state.data) {
      if (res.activePowerPlan?.name) state.data.activePowerPlan = res.activePowerPlan;
      if (Array.isArray(res.installedPowerPlans)) state.data.installedPowerPlans = res.installedPowerPlans;
      renderPowerForge();
    }
    showToast(res.message || (res.ok ? (state.lang === 'en' ? 'Windows Balanced' : 'Windows Equilibrado') : 'Error'));
  } catch (e) { showToast(String(e)); }
  finally { setBusy(false); }
});
document.querySelectorAll('#gpu-vendor-tabs [data-vendor]').forEach(b => b.addEventListener('click', () => {
  state.gpuVendor = b.dataset.vendor;
  syncPowerAndGpuTabs();
}));
const amdBtn = document.getElementById('btn-apply-amd-safe');
if (amdBtn) amdBtn.addEventListener('click', () => runBatch('apply', ['amd-safe-tweaks']));
document.getElementById('open-cmdk').addEventListener('click', openCmdk);
document.getElementById('cmdk-backdrop').addEventListener('click', e => { if (e.target.id === 'cmdk-backdrop') closeCmdk(); });
document.getElementById('cmdk-input').addEventListener('input', () => { state.cmdkIndex = 0; renderCmdk(); });
document.getElementById('cmdk-input').addEventListener('keydown', e => {
  const items = window._cmdkItems || [];
  if (e.key === 'Escape') { closeCmdk(); return; }
  if (e.key === 'ArrowDown') { e.preventDefault(); state.cmdkIndex = (state.cmdkIndex + 1) % Math.max(1, items.length); renderCmdk(); }
  if (e.key === 'ArrowUp') { e.preventDefault(); state.cmdkIndex = (state.cmdkIndex - 1 + Math.max(1, items.length)) % Math.max(1, items.length); renderCmdk(); }
  if (e.key === 'Enter' && items[state.cmdkIndex]) { e.preventDefault(); items[state.cmdkIndex].run(); closeCmdk(); }
});
document.getElementById('confirm-cancel')?.addEventListener('click', () => closeConfirm(false));
document.getElementById('confirm-ok')?.addEventListener('click', () => closeConfirm(true));
document.getElementById('confirm-backdrop')?.addEventListener('click', e => {
  if (e.target.id === 'confirm-backdrop') closeConfirm(false);
});
document.getElementById('load-error-retry')?.addEventListener('click', async () => {
  if (state.isBusy) return;
  setBusy(true);
  try { await refreshData(); } finally { setBusy(false); }
});
document.addEventListener('keydown', e => {
  const resultOpen = !document.getElementById('bs-result-backdrop')?.hidden;
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
    e.preventDefault();
    if (!_confirmResolver && !resultOpen) openCmdk();
  } else if (e.key === 'Escape') {
    const anyPopoverOpen = Boolean(
      document.getElementById('palette-popover')?.classList.contains('open') ||
      document.getElementById('lang-popover')?.classList.contains('open')
    );
    if (!document.getElementById('confirm-backdrop')?.hidden) closeConfirm(false);
    else if (resultOpen) closeResultModal();
    else if (anyPopoverOpen) closePopovers();
    else closeCmdk();
  }
});

document.getElementById('palette-btn').addEventListener('click', e => {
  e.stopPropagation();
  const pop = document.getElementById('palette-popover');
  const open = pop.classList.contains('open');
  closePopovers();
  if (!open) pop.classList.add('open');
});
document.querySelectorAll('#palette-popover [data-seed]').forEach(s => s.addEventListener('click', () => {
  state.seed = s.dataset.seed; applyAppearance(); closePopovers();
}));
document.getElementById('lang-btn').addEventListener('click', e => {
  e.stopPropagation();
  const pop = document.getElementById('lang-popover');
  const open = pop.classList.contains('open');
  closePopovers();
  if (!open) pop.classList.add('open');
});
document.querySelectorAll('#lang-popover [data-lang]').forEach(b => b.addEventListener('click', () => {
  applyLang(b.dataset.lang); closePopovers();
}));
document.addEventListener('click', closePopovers);
document.getElementById('mode-toggle').addEventListener('click', () => { state.mode = state.mode === 'dark' ? 'light' : 'dark'; applyAppearance(); });

document.getElementById('tweaks-search').addEventListener('input', e => { state.search = e.target.value; renderTweaks(); });
document.getElementById('btn-mission-review').addEventListener('click', () => {
  const ids = getValidMissionIds(state.activeMission);
  const byId = new Map((state.data?.tweaks || []).map(x => [x.id, x]));
  const pendingIds = ids.filter(id => !byId.get(id)?.applied);
  const activeCnt = ids.length - pendingIds.length;
  state.selected = new Set(pendingIds);
  switchView('tweaks');
  renderTweaks();
  renderActionBar();
  showToast(state.lang === 'en'
    ? `${pendingIds.length} new queued · ${activeCnt} already active`
    : `${pendingIds.length} nuevos en cola · ${activeCnt} ya activos`);
});
document.getElementById('btn-mission-apply').addEventListener('click', () => {
  const ids = getValidMissionIds(state.activeMission);
  const byId = new Map((state.data?.tweaks || []).map(x => [x.id, x]));
  const pendingIds = ids.filter(id => !byId.get(id)?.applied);
  if (!pendingIds.length) {
    showToast(state.lang === 'en' ? 'All tweaks in this mission are already active.' : 'Todos los ajustes de esta misión ya están activos.');
    return;
  }
  runBatch('apply', pendingIds);
});

const triggerRestore = async () => {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  setBusy(true);
  showToast(state.lang === 'en' ? 'Creating restore point...' : 'Creando punto de restauración...');
  try { const r = await invoke('create_restore_point'); showToast(r.message || (state.lang === 'en' ? 'Done' : 'Listo')); }
  catch (e) { showToast(String(e)); }
  finally { setBusy(false); }
};
document.getElementById('home-restore-pt').addEventListener('click', triggerRestore);
document.getElementById('vault-restore-pt').addEventListener('click', triggerRestore);
document.getElementById('vault-select-applied').addEventListener('click', () => {
  const ids = (state.data?.tweaks || []).filter(x => x.applied && !x.informational).map(x => x.id);
  state.selected = new Set(ids);
  switchView('tweaks');
  renderTweaks();
  renderActionBar();
  showToast(`${ids.length} ${t('selected_lbl')}`);
});

document.getElementById('home-refresh').addEventListener('click', async () => {
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  setBusy(true);
  try { const ok = await refreshData(); showToast(ok ? t('toast_refreshed') : t('toast_refresh_failed')); }
  finally { setBusy(false); }
});
document.getElementById('btn-open-npi').addEventListener('click', () => {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  invoke('open_npi').catch(e => showToast(String(e)));
});
document.getElementById('btn-restore-nvidia').addEventListener('click', async () => {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  setBusy(true);
  showToast(state.lang === 'en' ? 'Restoring NVIDIA defaults (NVAPI)...' : 'Restaurando defaults de NVIDIA (NVAPI)...');
  try {
    const res = await invoke('restore_nvidia_defaults');
    showToast(res.message || (res.ok ? 'OK' : 'Error'));
  } catch (e) { showToast(String(e)); }
  finally { setBusy(false); }
});
document.querySelectorAll('#forge-fps-tabs [data-fps-mode]').forEach(b => b.addEventListener('click', () => {
  state.forgeFpsMode = b.dataset.fpsMode;
  renderNipForge();
}));
document.querySelectorAll('#forge-ull-tabs [data-ull]').forEach(b => b.addEventListener('click', () => {
  state.forgeUll = b.dataset.ull;
  renderNipForge();
}));
document.querySelectorAll('#forge-power-tabs [data-nvpwr]').forEach(b => b.addEventListener('click', () => {
  state.forgePower = b.dataset.nvpwr;
  renderNipForge();
}));
document.querySelectorAll('#forge-vsync-tabs [data-vsync]').forEach(b => b.addEventListener('click', () => {
  state.forgeVsync = b.dataset.vsync;
  renderNipForge();
}));
document.querySelectorAll('#forge-shader-tabs [data-shader]').forEach(b => b.addEventListener('click', () => {
  state.forgeShader = b.dataset.shader;
  renderNipForge();
}));
document.querySelectorAll('#forge-tex-tabs [data-tex]').forEach(b => b.addEventListener('click', () => {
  state.forgeTex = b.dataset.tex;
  renderNipForge();
}));
document.querySelectorAll('#forge-prefgpu-tabs [data-prefgpu]').forEach(b => b.addEventListener('click', () => {
  state.forgePrefGpu = b.dataset.prefgpu;
  renderNipForge();
}));
const forgeHzInputEl = document.getElementById('forge-hz-input');
if (forgeHzInputEl) forgeHzInputEl.addEventListener('input', e => {
  const v = Number(e.target.value);
  if (Number.isFinite(v) && v >= 30 && v <= 540) {
    state.forgeHz = Math.round(v);
    renderNipForge();
  }
});
const forgeCustomFpsInputEl = document.getElementById('forge-custom-fps-input');
if (forgeCustomFpsInputEl) forgeCustomFpsInputEl.addEventListener('input', e => {
  const v = Number(e.target.value);
  if (Number.isFinite(v) && v >= 20 && v <= 1000) {
    state.forgeCustomFps = Math.round(v);
    renderNipForge();
  }
});
document.getElementById('btn-forge-apply').addEventListener('click', async () => {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  setBusy(true);
  const hz = Math.max(30, Math.min(540, Number(state.forgeHz) || Number(state.data?.hardware?.refreshHz) || 60));
  showToast(state.lang === 'en' ? 'Forging & importing adaptive .nip...' : 'Forjando e importando perfil .nip...');
  try {
    const res = await invoke('forge_and_import_nip', {
      payload: {
        mode: state.forgeMode,
        refreshHz: hz,
        fpsCapMode: state.forgeFpsMode,
        customFps: state.forgeFpsMode === 'custom' ? Math.max(20, Math.min(1000, Number(state.forgeCustomFps) || hz)) : null,
        lowLatency: state.forgeUll,
        powerMode: state.forgePower,
        vsyncMode: state.forgeVsync,
        shaderCache: state.forgeShader,
        textureQuality: state.forgeTex,
        preferredGpu: state.forgePrefGpu
      }
    });
    if (res.ok) {
      const capTxt = res.appliedFpsCap ? `${res.appliedFpsCap} FPS` : (state.lang === 'en' ? 'Uncapped' : 'Sin límite');
      showToast(`OK: ${res.file} (${res.settingCount} flags · ${capTxt})`);
      await refreshData();
    } else {
      showToast(`Error (${res.code})`);
    }
  } catch (e) { showToast(String(e)); }
  finally { setBusy(false); }
});
document.getElementById('btn-clear-sel').addEventListener('click', () => { state.selected.clear(); renderTweaks(); renderActionBar(); });
document.getElementById('btn-apply-sel').addEventListener('click', () => {
  const byId = new Map((state.data?.tweaks || []).map(x => [x.id, x]));
  const toApply = [...state.selected].filter(id => !byId.get(id)?.applied);
  if (toApply.length) runBatch('apply', toApply);
});
document.getElementById('btn-revert-sel').addEventListener('click', () => {
  const byId = new Map((state.data?.tweaks || []).map(x => [x.id, x]));
  const toRevert = [...state.selected].filter(id => byId.get(id)?.applied);
  if (toRevert.length) runBatch('revert', toRevert);
});

applyAppearance();
applyLang(state.lang);
refreshData();

/* ==========================================================================
   BoostSpeed Suite UI (Salud & Mantenimiento)
   ========================================================================== */
const bsState = {
  scan: null,
  cleanCats: [],
  cleanFilter: 'all',
  startupItems: [],
  startupFilter: 'all',
  startupQuery: '',
  lastPrivacyBackupId: '',
  selectedClean: new Set(),
  selectedPrivacy: new Set(),
  activityTimer: null,
  activityHideTimer: null
};

const BS_TAB_META = {
  health: { label: 'Salud', desc: 'Diagnóstico bajo demanda; no se queda abierto en segundo plano' },
  clean: { label: 'Limpieza profunda', desc: 'Libera temporales y cachés protegiendo tus archivos del sistema' },
  startup: { label: 'Inicio', desc: 'Activa o desactiva apps que arrancan con Windows (100% reversible)' },
  disk: { label: 'Disco y sistema', desc: 'Telemetría S.M.A.R.T., espacio libre, TRIM, DISM/SFC y buscador rápido' },
  apps: { label: 'Apps y updates', desc: 'Actualizaciones vía winget, posibles restos y reparación de Windows Update' },
  privacy: { label: 'Privacidad y registro', desc: 'Limpia historiales y respalda claves antes de borrar' }
};

let bsResultUndoFn = null;
function showResultModal({ eyebrow = 'COMPLETADO', title = 'Operación completada', subtitle = '', stats = [], warn = false, onUndo = null }) {
  const bd = document.getElementById('bs-result-backdrop');
  const icon = document.getElementById('bs-result-icon');
  const eb = document.getElementById('bs-result-eyebrow');
  const ti = document.getElementById('bs-result-title');
  const sub = document.getElementById('bs-result-sub');
  const st = document.getElementById('bs-result-stats');
  const undoBtn = document.getElementById('bs-result-undo');
  if (!bd) { showToast(title); return; }
  if (icon) {
    icon.classList.toggle('is-warn', Boolean(warn));
    icon.innerHTML = warn
      ? '<svg viewBox="0 0 24 24"><path d="M12 9v4M12 17h.01M10.3 3.9 1.8 18.5A2 2 0 0 0 3.5 21.5h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z"/></svg>'
      : '<svg viewBox="0 0 24 24"><polyline points="20 6 9 17 4 12"/></svg>';
  }
  if (eb) eb.textContent = eyebrow;
  if (ti) ti.textContent = title;
  if (sub) sub.textContent = subtitle;
  if (st) {
    st.innerHTML = (stats || []).map(x => `<div class="bs-rstat"><span>${escapeHtml(x.label)}</span><strong>${escapeHtml(x.value)}</strong></div>`).join('');
  }
  bsResultUndoFn = typeof onUndo === 'function' ? onUndo : null;
  if (undoBtn) undoBtn.hidden = !bsResultUndoFn;
  setModalBackgroundInert(true);
  bd.hidden = false;
  document.getElementById('bs-result-close')?.focus();
}

function closeResultModal() {
  const bd = document.getElementById('bs-result-backdrop');
  if (bd) bd.hidden = true;
  bsResultUndoFn = null;
  if (!_confirmResolver) setModalBackgroundInert(false);
}

function markBsScanBtnDone(id) {
  const btn = document.getElementById(id);
  if (!btn) return;
  btn.classList.remove('filled');
  btn.classList.add('tonal');
  btn.textContent = 'Re-escanear';
}

function updateBsPrivacyCleanBtn() {
  const cbtn = document.getElementById('bs-priv-clean');
  const rbtn = document.getElementById('bs-priv-rescan');
  const hasPrivScanned = (bsState.privacyTargets || []).length > 0;
  if (rbtn) rbtn.hidden = !hasPrivScanned;
  if (!cbtn) return;
  const canClean = hasPrivScanned && bsState.selectedPrivacy.size > 0;
  cbtn.hidden = !hasPrivScanned;
  cbtn.disabled = !canClean;
  cbtn.title = canClean ? '' : 'Selecciona al menos un elemento para limpiar';
  cbtn.classList.toggle('filled', canClean);
  cbtn.classList.toggle('ghost', !canClean);
  cbtn.textContent = canClean ? `Limpiar (${bsState.selectedPrivacy.size})` : 'Limpiar seleccionados';
}

function clearBsPrivacyBackupUi() {
  bsState.lastPrivacyBackupId = '';
  const rb = document.getElementById('bs-priv-restore');
  if (rb) rb.hidden = true;
}

document.getElementById('bs-result-close')?.addEventListener('click', closeResultModal);
document.getElementById('bs-result-backdrop')?.addEventListener('click', (e) => {
  if (e.target.id === 'bs-result-backdrop') closeResultModal();
});
document.getElementById('bs-result-undo')?.addEventListener('click', async () => {
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  const fn = bsResultUndoFn;
  closeResultModal();
  if (!fn) return;
  setBusy(true);
  try {
    await fn();
  } catch (e) {
    showToast(String(e));
  } finally {
    setBusy(false);
  }
});

function switchBsTab(target) {
  document.querySelectorAll('.bs-tab').forEach(tbtn => {
    const act = tbtn.dataset.bsTab === target;
    tbtn.classList.toggle('active', act);
    tbtn.classList.toggle('tonal', act);
    tbtn.classList.toggle('ghost', !act);
    tbtn.setAttribute('aria-selected', act ? 'true' : 'false');
  });
  document.querySelectorAll('.bs-panel').forEach(pnl => pnl.classList.toggle('active', pnl.id === `bs-panel-${target}`));
  const meta = BS_TAB_META[target];
  if (meta) {
    const cur = document.getElementById('bs-bc-cur');
    const desc = document.getElementById('bs-bc-desc');
    if (cur) cur.textContent = meta.label;
    if (desc) desc.textContent = `· ${meta.desc}`;
  }
}

function setActivityProgress(percent, detailText) {
  const bar = document.getElementById('ae-activity-bar');
  const pctEl = document.getElementById('ae-activity-pct');
  const txt = document.getElementById('ae-activity-text');
  const p = Math.max(0, Math.min(100, Math.round(Number(percent) || 0)));
  if (bar) { bar.classList.add('is-determinate'); bar.style.width = `${p}%`; }
  if (pctEl) { pctEl.hidden = false; pctEl.textContent = `${p}%`; }
  if (txt && detailText) txt.textContent = detailText;
}

function resetActivityProgress() {
  const bar = document.getElementById('ae-activity-bar');
  const pctEl = document.getElementById('ae-activity-pct');
  if (bar) { bar.classList.remove('is-determinate'); bar.style.width = ''; }
  if (pctEl) { pctEl.hidden = true; pctEl.textContent = '0%'; }
}

if (window.__TAURI__?.event?.listen) {
  window.__TAURI__.event.listen('deep-clean-progress', (ev) => {
    const d = ev?.payload || {};
    const done = Number(d.done) || 0;
    const total = Number(d.total) || 0;
    const freed = fmtBytes(d.freedBytes || 0);
    setActivityProgress(d.percent || 0, `Limpiando ${done.toLocaleString('es-MX')} / ${total.toLocaleString('es-MX')} archivos · ${freed} liberados`);
  });
}

function startActivityHud(label) {
  const hud = document.getElementById('ae-activity-hud');
  const txt = document.getElementById('ae-activity-text');
  const timeEl = document.getElementById('ae-activity-time');
  resetActivityProgress();
  if (bsState.activityHideTimer) { clearTimeout(bsState.activityHideTimer); bsState.activityHideTimer = null; }
  if (bsState.activityTimer) { clearInterval(bsState.activityTimer); bsState.activityTimer = null; }
  const t0 = performance.now();
  if (hud) { hud.hidden = false; hud.classList.remove('is-done'); }
  if (txt) txt.textContent = label;
  if (timeEl) timeEl.textContent = '0.0s';
  bsState.activityTimer = setInterval(() => {
    const s = (performance.now() - t0) / 1000;
    if (timeEl) timeEl.textContent = s.toFixed(1) + 's';
  }, 100);
  return t0;
}

function stopActivityHud(t0, doneLabel, failed = false) {
  if (bsState.activityTimer) { clearInterval(bsState.activityTimer); bsState.activityTimer = null; }
  const elapsed = ((performance.now() - t0) / 1000).toFixed(2) + 's';
  const hud = document.getElementById('ae-activity-hud');
  const txt = document.getElementById('ae-activity-text');
  const timeEl = document.getElementById('ae-activity-time');
  const lastRun = document.getElementById('bs-last-run');
  if (hud && !failed) hud.classList.add('is-done');
  if (txt && doneLabel) txt.textContent = doneLabel;
  if (timeEl) timeEl.textContent = elapsed;
  if (lastRun) { lastRun.hidden = false; lastRun.textContent = `Última acción: ${elapsed}`; }
  bsState.activityHideTimer = setTimeout(() => {
    if (hud) { hud.hidden = true; hud.classList.remove('is-done'); }
  }, failed ? 4000 : 2400);
  return elapsed;
}

async function withActivity(label, fn) {
  const t0 = startActivityHud(label);
  try {
    const out = await fn();
    const ok = !(out && typeof out === 'object' && out.Ok === false);
    stopActivityHud(t0, ok ? `${label} · completado` : `${label} · con errores`, !ok);
    return out;
  } catch (e) {
    stopActivityHud(t0, `${label} · error`, true);
    throw e;
  }
}

function fmtBytes(b) {
  const n = Number(b) || 0;
  if (n >= 1024 ** 3) return (n / 1024 ** 3).toFixed(2) + ' GB';
  if (n >= 1024 ** 2) return (n / 1024 ** 2).toFixed(1) + ' MB';
  if (n >= 1024) return (n / 1024).toFixed(0) + ' KB';
  return n + ' B';
}

function renderBoostScan(scan) {
  bsState.scan = scan;
  if (!scan) return;
  const arc = document.getElementById('bs-score-arc');
  const heroCard = document.querySelector('.bs-hero-card');
  const circ = 2 * Math.PI * 41;
  const scoreNum = Math.max(0, Math.min(100, Number(scan.Score) || 0));
  if (heroCard) {
    heroCard.dataset.healthTone = scoreNum >= 80 ? 'safe' : scoreNum >= 60 ? 'med' : 'high';
  }
  if (arc) {
    arc.style.strokeDasharray = `${circ}`;
    arc.style.transition = 'none';
    arc.style.strokeDashoffset = `${circ}`;
    requestAnimationFrame(() => {
      requestAnimationFrame(() => {
        arc.style.transition = 'stroke-dashoffset 0.9s cubic-bezier(0.22, 1, 0.36, 1), stroke 0.35s var(--ease-m3)';
        arc.style.strokeDashoffset = `${circ * (1 - scoreNum / 100)}`;
      });
    });
  }
  const setTxt = (id, v) => { const el = document.getElementById(id); if (el) el.textContent = v; };
  animateCounter(document.getElementById('bs-score-val'), scoreNum, 740);
  setTxt('bs-score-grade', `GRADO ${scan.Grade}`);
  const warnSuffix = (scan.Partial && Array.isArray(scan.Warnings) && scan.Warnings.length)
    ? ` · Aviso parcial: ${scan.Warnings.join('; ')}`
    : '';
  setTxt('bs-scan-status', `Escaneo completado · ${(Number(scan.Summary.JunkFiles) || 0).toLocaleString('es-MX')} archivos limpiables · ${scan.Summary.StartupHighCount} apps de inicio de alto impacto · ${scan.Summary.PrivacyTraceCount} rastros de privacidad.${warnSuffix}`);
  setTxt('bs-stat-junk', fmtBytes(scan.Summary.JunkBytes));
  setTxt('bs-stat-junk-sub', `${(Number(scan.Summary.JunkFiles) || 0).toLocaleString('es-MX')} archivos > 24 h`);
  setTxt('bs-stat-startup', String(scan.Summary.StartupEnabledCount));
  setTxt('bs-stat-startup-sub', `${scan.Summary.StartupHighCount} de alto impacto`);
  const diskPhysOk = Boolean(scan.DiskHealth && !scan.DiskHealth.PhysicalDisksError && (scan.DiskHealth.PhysicalDisks || []).length > 0);
  const diskLabel = (scan.DiskHealth && !scan.DiskHealth.Ok)
    ? 'Desconocido'
    : (scan.Summary.DiskUnhealthyCount > 0 ? 'Revisar' : (diskPhysOk ? 'Saludable' : 'Parcial'));
  const diskSub = (scan.DiskHealth && !scan.DiskHealth.Ok)
    ? 'No se pudo consultar el estado de discos'
    : (diskPhysOk ? `${scan.Summary.DiskLowSpaceCount} volúmenes con poco espacio` : 'Estado SMART no disponible; revisa volúmenes');
  setTxt('bs-stat-disk', diskLabel);
  setTxt('bs-stat-disk-sub', diskSub);
  setTxt('bs-stat-priv', String(scan.Summary.PrivacyTraceCount + scan.Summary.RegistryIssueCount));
  setTxt('bs-stat-priv-sub', `${scan.Summary.RegistryIssueCount} entradas huérfanas de registro`);

  bsState.selectedClean = new Set(scan.RecommendedCleanIds || []);
  bsState.selectedPrivacy = new Set(scan.RecommendedPrivacyIds || []);
  updateBsFixBtn();
  setTxt('bs-btn-scan', 'Re-analizar');

  renderBsClean(scan.DeepClean?.Categories || []);
  renderBsStartup(scan.Startup || []);
  renderBsDisk(scan.DiskHealth || { PhysicalDisks: [], Volumes: [] });
  renderBsPrivacy(scan.Privacy?.Targets || [], scan.RegistryIssues?.Issues || []);

  // Reveal Disk & Privacy wrappers so Quick Repair preselections are always inspectable
  const diskEmpty = document.getElementById('bs-disk-empty');
  const diskBox = document.getElementById('bs-disk-results');
  if (diskEmpty) diskEmpty.hidden = true;
  if (diskBox) diskBox.hidden = false;
  markBsScanBtnDone('bs-disk-scan');

  const privEmpty = document.getElementById('bs-priv-empty');
  const privBox = document.getElementById('bs-priv-results');
  if (privEmpty) privEmpty.hidden = true;
  if (privBox) privBox.hidden = false;
  markBsScanBtnDone('bs-priv-rescan');
  setTxt('bs-priv-kpi-traces', scan.Privacy?.TotalItems || 0);
  setTxt('bs-priv-kpi-sel', bsState.selectedPrivacy.size);
  setTxt('bs-priv-kpi-reg', (scan.RegistryIssues?.Issues || []).length);
  updateBsPrivacyCleanBtn();
}

function updateBsFixBtn() {
  const fixBtn = document.getElementById('bs-btn-fix');
  const scanBtn = document.getElementById('bs-btn-scan');
  if (!fixBtn) return;
  const hasSel = bsState.selectedClean.size > 0 || bsState.selectedPrivacy.size > 0;
  fixBtn.disabled = !hasSel;
  fixBtn.hidden = !hasSel;
  fixBtn.classList.toggle('filled', hasSel);
  fixBtn.classList.toggle('tonal', !hasSel);
  if (scanBtn) {
    const done = Boolean(bsState.scan);
    scanBtn.textContent = done ? 'Re-analizar' : 'Analizar ahora';
    scanBtn.classList.toggle('tonal', done && hasSel);
    scanBtn.classList.toggle('filled', !(done && hasSel));
  }
}

function updateBsCleanKpis() {
  const cats = bsState.cleanCats || [];
  let totalBytes = 0, selBytes = 0, totalFiles = 0;
  for (const c of cats) {
    totalBytes += Number(c.Bytes) || 0;
    totalFiles += Number(c.FileCount) || 0;
    if (bsState.selectedClean.has(c.Id)) selBytes += Number(c.Bytes) || 0;
  }
  const setTxt = (id, v) => { const el = document.getElementById(id); if (el) el.textContent = v; };
  setTxt('bs-kpi-total', fmtBytes(totalBytes));
  setTxt('bs-kpi-selected', fmtBytes(selBytes));
  setTxt('bs-kpi-files', totalFiles.toLocaleString('es-MX'));

  // 2-stage hierarchy: Scan primary before results; Clean primary with live MB/GB after scan
  const hasScanned = cats.length > 0;
  const emptyEl = document.getElementById('bs-clean-empty');
  const resultsEl = document.getElementById('bs-clean-results');
  const scanBtn = document.getElementById('bs-clean-rescan');
  const applyBtn = document.getElementById('bs-clean-apply');
  if (emptyEl) emptyEl.hidden = hasScanned;
  if (resultsEl) resultsEl.hidden = !hasScanned;
  if (scanBtn) {
    scanBtn.hidden = !hasScanned;
    scanBtn.textContent = hasScanned ? 'Re-escanear' : 'Escanear ahora';
    scanBtn.classList.toggle('filled', !hasScanned);
    scanBtn.classList.toggle('tonal', hasScanned);
  }
  if (applyBtn) {
    const canClean = hasScanned && bsState.selectedClean.size > 0;
    applyBtn.hidden = !hasScanned;
    applyBtn.disabled = !canClean;
    applyBtn.title = canClean ? '' : 'Selecciona al menos una categoría para limpiar';
    applyBtn.classList.toggle('filled', canClean);
    applyBtn.classList.toggle('ghost', !canClean);
    applyBtn.textContent = canClean ? `Limpiar ${fmtBytes(selBytes)}` : 'Limpiar seleccionados';
  }
}

function renderBsClean(cats) {
  if (Array.isArray(cats)) bsState.cleanCats = cats;
  const allCats = bsState.cleanCats || [];
  const el = document.getElementById('bs-clean-list');
  if (!el) return;
  updateBsCleanKpis();
  const maxBytes = Math.max(1, ...allCats.map(c => Number(c.Bytes) || 0));
  const flt = bsState.cleanFilter || 'all';
  const filtered = allCats
    .filter(c => {
      if (flt === 'nonempty') return (Number(c.Bytes) || 0) > 0 || (Number(c.FileCount) || 0) > 0;
      if (flt !== 'all') return c.Group === flt;
      return true;
    })
    .slice()
    .sort((a, b) => (Number(b.Bytes) || 0) - (Number(a.Bytes) || 0) || (Number(b.FileCount) || 0) - (Number(a.FileCount) || 0));

  if (!filtered.length) {
    el.innerHTML = '<p class="ae-sub small">No hay categorías con archivos en este filtro.</p>';
    return;
  }
  el.innerHTML = filtered.map(c => {
    const chk = bsState.selectedClean.has(c.Id);
    const dis = c.ReadOnly ? 'disabled' : '';
    const empty = !c.ReadOnly && (Number(c.Bytes) || 0) === 0 && (Number(c.FileCount) || 0) === 0;
    const pct = empty ? 0 : Math.max(3, Math.round(((Number(c.Bytes) || 0) / maxBytes) * 100));
    const sub = c.ReadOnly ? escapeHtml(c.Note || 'Solo lectura') : `${(Number(c.FileCount) || 0).toLocaleString('es-MX')} archivos${c.Note ? ' · ' + escapeHtml(c.Note) : ''}`;
    const sizeTxt = c.ReadOnly ? (c.FileCount ? 'Detectado' : 'Limpio') : fmtBytes(c.Bytes);
    const cls = `bs-row bs-clean-card${empty ? ' is-empty' : ''}${chk ? ' is-checked' : ''}`;
    const riskLabel = c.Risk === 'Safe' ? 'Seguro' : c.Risk === 'Low' ? 'Bajo' : c.Risk === 'Medium' ? 'Medio' : c.Risk === 'High' ? 'Avanzado' : c.Risk;
    return `<label class="${cls}"><div class="bs-clean-top"><span class="bs-row-main"><input type="checkbox" class="bs-chk bs-clean-chk" data-id="${escapeHtml(c.Id)}" ${chk ? 'checked' : ''} ${dis}><span class="bs-row-meta"><span class="bs-row-title">${escapeHtml(state.lang === 'en' ? c.NameEn : c.Name)}</span><span class="bs-row-sub">${sub}</span></span></span><span class="bs-clean-right"><span class="bs-size">${sizeTxt}</span><span class="bs-badge ${c.ReadOnly ? '' : 'safe'}">${escapeHtml(riskLabel)}</span></span></div><div class="bs-clean-bar"><span style="width:${pct}%"></span></div></label>`;
  }).join('');
  el.querySelectorAll('.bs-clean-chk').forEach(cb => cb.addEventListener('change', () => {
    const card = cb.closest('.bs-clean-card');
    if (cb.checked) bsState.selectedClean.add(cb.dataset.id); else bsState.selectedClean.delete(cb.dataset.id);
    if (card) card.classList.toggle('is-checked', cb.checked);
    updateBsCleanKpis();
    updateBsFixBtn();
  }));
}

async function runBsFastCleanScan(fromBusy = false) {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (!fromBusy && state.isBusy) { showToast(t('toast_busy')); return; }
  const btn = document.getElementById('bs-clean-rescan');
  const heroBtn = document.getElementById('bs-clean-hero-scan');
  if (!fromBusy) setBusy(true);
  if (btn) btn.disabled = true;
  if (heroBtn) { heroBtn.disabled = true; heroBtn.textContent = 'Escaneando...'; }
  try {
    const res = await withActivity('Buscando archivos temporales y cachés', () => invoke('run_deep_clean_scan'));
    if (res && res.Ok) {
      const cats = res.Categories || [];
      bsState.selectedClean = new Set(cats.filter(c => !c.ReadOnly && c.DefaultChecked && ((Number(c.Bytes) || 0) > 0 || (Number(c.FileCount) || 0) > 0)).map(c => c.Id));
      renderBsClean(cats);
      updateBsFixBtn();
      showToast(`Escaneo listo · ${fmtBytes(res.TotalBytes)} detectados`);
    }
  } catch (e) { showToast(String(e)); }
  finally {
    if (btn) btn.disabled = false;
    if (heroBtn) { heroBtn.disabled = false; heroBtn.textContent = 'Escanear equipo ahora'; }
    if (!fromBusy) setBusy(false);
  }
}

function updateBsStartupKpis() {
  const items = bsState.startupItems || [];
  const onCount = items.filter(i => i.Enabled).length;
  const offCount = items.length - onCount;
  const highCount = items.filter(i => i.Enabled && i.Impact === 'High').length;
  const setTxt = (id, v) => { const el = document.getElementById(id); if (el) el.textContent = String(v); };
  setTxt('bs-st-kpi-total', items.length);
  setTxt('bs-st-kpi-on', onCount);
  setTxt('bs-st-kpi-high', highCount);
  setTxt('bs-st-kpi-off', offCount);
  const emptyEl = document.getElementById('bs-startup-empty');
  const resEl = document.getElementById('bs-startup-results');
  const hasLoaded = Boolean(bsState.startupScanned) || items.length > 0;
  if (emptyEl) emptyEl.hidden = hasLoaded;
  if (resEl) resEl.hidden = !hasLoaded;
}

function renderBsStartup(items) {
  if (Array.isArray(items)) { bsState.startupItems = items; bsState.startupScanned = true; }
  const all = bsState.startupItems || [];
  updateBsStartupKpis();
  const el = document.getElementById('bs-startup-list');
  if (!el) return;
  const q = (bsState.startupQuery || '').trim().toLowerCase();
  const flt = bsState.startupFilter || 'all';
  const filtered = all.filter(it => {
    if (flt === 'on' && !it.Enabled) return false;
    if (flt === 'off' && it.Enabled) return false;
    if (flt === 'high' && it.Impact !== 'High') return false;
    if (flt === 'protected' && !it.IsCritical) return false;
    if (q && !(`${it.Name} ${it.Command} ${it.Source}`.toLowerCase().includes(q))) return false;
    return true;
  });
  if (!filtered.length) {
    el.innerHTML = '<p class="ae-sub small">No hay apps de inicio que coincidan con este filtro.</p>';
    return;
  }
  el.innerHTML = filtered.map((it, idx) => {
    const cls = it.Impact === 'High' ? 'high' : it.Impact === 'Medium' ? 'med' : 'safe';
    const impactLabel = it.Impact === 'High' ? 'Alto' : it.Impact === 'Medium' ? 'Medio' : 'Bajo';
    const stateTxt = it.IsCritical
      ? 'Sistema (protegido)'
      : (it.Enabled ? 'Activo al arrancar' : 'Desactivado · reversible');
    const control = it.IsCritical
      ? '<span class="bs-badge">Protegido</span>'
      : `<label class="bs-switch" title="${it.Enabled ? 'Desactivar al inicio' : 'Activar al inicio'}"><input type="checkbox" class="bs-st-chk" data-id="${escapeHtml(it.Id)}" data-name="${escapeHtml(it.Name)}" ${it.Enabled ? 'checked' : ''}><span class="bs-switch-track"><span class="bs-switch-thumb"></span></span></label>`;
    const srcLabel = it.Source === 'HKCU_RUN' ? 'Tu usuario (Registro)' : it.Source === 'HKLM_RUN' || it.Source === 'HKLM_RUN32' ? 'Todos los usuarios' : it.Source === 'FOLDER_USER' ? 'Carpeta de inicio (usuario)' : it.Source === 'FOLDER_COMMON' ? 'Carpeta de inicio (común)' : it.Source;
    return `<div class="bs-row bs-st-card${it.Enabled ? '' : ' is-off'}" style="animation-delay:${Math.min(idx * 20, 180)}ms"><div class="bs-st-top"><div class="bs-row-meta"><span class="bs-row-title" title="${escapeHtml(it.Name)}">${escapeHtml(it.Name)}</span></div><div class="bs-st-actions"><span class="bs-badge ${cls}">${impactLabel}</span>${control}</div></div><span class="bs-st-cmd" title="${escapeHtml(it.Command)}">${escapeHtml(it.Command)}</span><div class="bs-st-foot"><span>${escapeHtml(srcLabel)}</span><span>${stateTxt}</span></div></div>`;
  }).join('');
  el.querySelectorAll('.bs-st-chk').forEach(chk => chk.addEventListener('change', async () => {
    if (!invoke) { chk.checked = !chk.checked; showToast(t('toast_preview_only')); return; }
    if (state.isBusy) { chk.checked = !chk.checked; showToast(t('toast_busy')); return; }
    const wantEnable = chk.checked;
    const sw = chk.closest('.bs-switch');
    if (sw) sw.classList.add('is-busy');
    setBusy(true);
    try {
      const label = wantEnable ? `Activando ${chk.dataset.name}` : `Desactivando ${chk.dataset.name}`;
      const res = await withActivity(label, () => invoke('toggle_startup_item', { id: chk.dataset.id, enable: wantEnable }));
      if (res && res.Ok) {
        showToast(`${res.Name}: ${wantEnable ? 'activado al inicio' : 'desactivado (reversible)'}`);
        await runBsStartupScan(true, true);
      } else {
        chk.checked = !wantEnable;
        showToast(res?.Error || 'No se pudo cambiar el elemento');
      }
    } catch (e) {
      chk.checked = !wantEnable;
      showToast(String(e));
    } finally {
      if (sw) sw.classList.remove('is-busy');
      setBusy(false);
    }
  }));
}

async function runBsStartupScan(silent = false, fromBusy = false) {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (!fromBusy && state.isBusy) { showToast(t('toast_busy')); return; }
  const btn = document.getElementById('bs-startup-refresh');
  const heroBtn = document.getElementById('bs-startup-hero-scan');
  if (!fromBusy) setBusy(true);
  if (btn) btn.disabled = true;
  if (heroBtn) { heroBtn.disabled = true; heroBtn.textContent = 'Analizando...'; }
  try {
    const res = silent
      ? await invoke('get_startup_items')
      : await withActivity('Analizando apps de inicio', () => invoke('get_startup_items'));
    if (res && res.Ok) {
      renderBsStartup(res.Items || []);
      if (!silent) showToast(`Inicio listo · ${(res.Items || []).length} elementos detectados`);
    }
  } catch (e) { showToast(String(e)); }
  finally {
    if (btn) btn.disabled = false;
    if (heroBtn) { heroBtn.disabled = false; heroBtn.textContent = 'Analizar inicio ahora'; }
    if (!fromBusy) setBusy(false);
  }
}

function renderBsDisk(disk) {
  const el = document.getElementById('bs-disk-list');
  if (!el) return;
  const parts = [];
  let hasSmartTelemetry = false;
  const phys = disk.PhysicalDisks || [];
  for (const p of phys) {
    const smartBits = [];
    if (p.TemperatureC !== null && p.TemperatureC !== undefined) { smartBits.push(`${p.TemperatureC} °C`); hasSmartTelemetry = true; }
    if (p.WearPercent !== null && p.WearPercent !== undefined) { smartBits.push(`Desgaste ${p.WearPercent}%`); hasSmartTelemetry = true; }
    if (p.PowerOnHours !== null && p.PowerOnHours !== undefined) { smartBits.push(`${p.PowerOnHours} h`); hasSmartTelemetry = true; }
    if ((p.ReadErrors || 0) + (p.WriteErrors || 0) > 0) smartBits.push(`Errores ${(p.ReadErrors || 0) + (p.WriteErrors || 0)}`);
    const smartTxt = smartBits.length ? ` · ${smartBits.join(' · ')}` : '';
    const healthTxt = p.HealthStatus === 'Healthy' ? 'Buen estado' : (p.HealthStatus || 'Revisar');
    parts.push(`<div class="bs-row"><div class="bs-row-meta"><span class="bs-row-title">${escapeHtml(p.FriendlyName)}</span><span class="bs-row-sub">${escapeHtml(p.MediaType)} · ${escapeHtml(p.BusType)} · ${p.SizeGB} GB${escapeHtml(smartTxt)}</span></div><span class="bs-badge ${p.HealthStatus === 'Healthy' ? 'safe' : 'high'}">${escapeHtml(healthTxt)}</span></div>`);
  }
  if (phys.length > 0 && !hasSmartTelemetry) {
    parts.push('<p class="ae-sub small">Ejecuta ISOMETRY como Administrador para leer temperatura y desgaste S.M.A.R.T.</p>');
  }
  if (disk.PhysicalDisksError) {
    parts.push(`<p class="ae-sub small">Aviso discos físicos: ${escapeHtml(disk.PhysicalDisksError)}</p>`);
  }
  for (const v of (disk.Volumes || [])) {
    const letter = (v.Drive || '').replace(':', '');
    parts.push(`<div class="bs-row"><div class="bs-row-meta ae-flex-1"><span class="bs-row-title">${escapeHtml(v.Drive)} ${escapeHtml(v.Label || '')} (${v.FreeGB} GB libres de ${v.TotalGB} GB)</span><div class="bs-bar ${v.LowSpace ? 'low' : ''}"><span style="width:${Math.min(100, v.UsedPercent)}%"></span></div></div><button class="ae-btn tonal sm bs-trim-btn" title="Mantiene la velocidad del disco SSD" data-drive="${escapeHtml(letter)}">Optimizar SSD</button></div>`);
  }
  if (disk.VolumesError) {
    parts.push(`<p class="ae-sub small">Aviso volúmenes: ${escapeHtml(disk.VolumesError)}</p>`);
  }
  el.innerHTML = parts.length ? parts.join('') : '<p class="ae-sub small">Sin datos de disco.</p>';
  el.querySelectorAll('.bs-trim-btn').forEach(btn => btn.addEventListener('click', async () => {
    if (!invoke) { showToast(t('toast_preview_only')); return; }
    if (state.isBusy) { showToast(t('toast_busy')); return; }
    const statusEl = document.getElementById('bs-disk-status');
    setBusy(true);
    if (statusEl) { statusEl.hidden = false; statusEl.textContent = `Ejecutando TRIM en ${btn.dataset.drive}: ...`; }
    showToast(`Ejecutando TRIM en ${btn.dataset.drive}: ...`);
    try {
      const res = await withActivity(`Ejecutando TRIM en ${btn.dataset.drive}:`, () => invoke('run_volume_trim', { driveLetter: btn.dataset.drive }));
      const msg = res.Ok ? `TRIM completado en ${btn.dataset.drive}:` : (res.Output || 'Error TRIM');
      if (statusEl) statusEl.textContent = msg;
      showToast(msg);
    } catch (e) {
      if (statusEl) statusEl.textContent = String(e);
      showToast(String(e));
    } finally { setBusy(false); }
  }));
}

function renderBsPrivacy(targets, issues) {
  const el = document.getElementById('bs-priv-list');
  if (!el) return;
  bsState.privacyTargets = targets || [];
  const privCards = (targets || []).map(tg => {
    const chk = bsState.selectedPrivacy.has(tg.Id);
    const isRev = tg.Id === 'run-mru' || tg.Id === 'typed-paths';
    const badge = isRev ? '<span class="bs-badge safe">Con respaldo</span>' : '<span class="bs-badge">Sin deshacer</span>';
    const hint = isRev ? 'Se guarda copia para deshacer' : 'Borra el historial de forma permanente';
    return `<label class="bs-row bs-clean-card${chk ? ' is-checked' : ''}"><div class="bs-clean-top"><span class="bs-row-main"><input type="checkbox" class="bs-chk bs-priv-chk" data-id="${escapeHtml(tg.Id)}" ${chk ? 'checked' : ''}><span class="bs-row-meta"><span class="bs-row-title">${escapeHtml(state.lang === 'en' ? tg.NameEn : tg.Name)}</span><span class="bs-row-sub">${tg.Count} elementos · ${hint}</span></span></span>${badge}</div></label>`;
  });
  const orphanCards = (issues || []).map(iss =>
    `<div class="bs-row bs-orphan-card"><div class="bs-clean-top"><div class="bs-row-meta"><span class="bs-row-title" title="${escapeHtml(iss.DisplayName)}">${escapeHtml(iss.DisplayName)}</span><span class="bs-row-sub" title="${escapeHtml(iss.Reason)}">${escapeHtml(iss.Reason)}</span></div><span class="bs-badge med">Informativo</span></div></div>`
  );

  el.innerHTML = `
    <div class="bs-section-block">
      <div class="bs-section-head">
        <span class="bs-section-title">Rastros de privacidad <span class="bs-badge">${privCards.length}</span></span>
        <div class="bs-section-actions">
          <button type="button" class="bs-chip" id="bs-priv-sel-rec">Recomendados</button>
          <button type="button" class="bs-chip" id="bs-priv-sel-none">Ninguno</button>
        </div>
      </div>
      <div class="bs-grid-2">${privCards.length ? privCards.join('') : '<p class="ae-sub small">Sin rastros de privacidad detectados.</p>'}</div>
    </div>
    <div class="bs-section-block">
      <div class="bs-section-head">
        <span class="bs-section-title">Entradas antiguas de programas desinstalados (solo informativo) <span class="bs-badge">${orphanCards.length}</span></span>
      </div>
      <div class="bs-grid-2">${orphanCards.length ? orphanCards.join('') : '<p class="ae-sub small">No se detectaron entradas antiguas en unidades conectadas.</p>'}</div>
    </div>
  `;

  const syncPrivSelectionUi = () => {
    const selEl = document.getElementById('bs-priv-kpi-sel');
    if (selEl) selEl.textContent = String(bsState.selectedPrivacy.size);
    updateBsPrivacyCleanBtn();
    updateBsFixBtn();
  };
  syncPrivSelectionUi();

  el.querySelectorAll('.bs-priv-chk').forEach(cb => cb.addEventListener('change', () => {
    if (cb.checked) bsState.selectedPrivacy.add(cb.dataset.id); else bsState.selectedPrivacy.delete(cb.dataset.id);
    const card = cb.closest('.bs-clean-card');
    if (card) card.classList.toggle('is-checked', cb.checked);
    syncPrivSelectionUi();
  }));

  document.getElementById('bs-priv-sel-rec')?.addEventListener('click', () => {
    bsState.selectedPrivacy = new Set((bsState.privacyTargets || []).filter(tg => tg.DefaultChecked && (Number(tg.Count) || 0) > 0).map(tg => tg.Id));
    el.querySelectorAll('.bs-priv-chk').forEach(cb => {
      cb.checked = bsState.selectedPrivacy.has(cb.dataset.id);
      cb.closest('.bs-clean-card')?.classList.toggle('is-checked', cb.checked);
    });
    syncPrivSelectionUi();
  });

  document.getElementById('bs-priv-sel-none')?.addEventListener('click', () => {
    bsState.selectedPrivacy.clear();
    el.querySelectorAll('.bs-priv-chk').forEach(cb => {
      cb.checked = false;
      cb.closest('.bs-clean-card')?.classList.remove('is-checked');
    });
    syncPrivSelectionUi();
  });
}

async function runBsHealthScan(fromBusy = false) {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (!fromBusy && state.isBusy) { showToast(t('toast_busy')); return; }
  const btn = document.getElementById('bs-btn-scan');
  if (!fromBusy) setBusy(true);
  if (btn) { btn.disabled = true; btn.textContent = 'Analizando...'; }
  try {
    const [cleanRes, res, diagRes] = await withActivity('Escaneo integral de salud (Rust + Windows)', () =>
      Promise.all([
        invoke('run_deep_clean_scan'),
        invoke('run_health_scan', { skipDeepClean: true }),
        invoke('get_root_cause_diagnostics', { days: 30 }).catch(() => null)
      ])
    );
    if (res && res.Ok) {
      if (cleanRes && cleanRes.Ok) {
        const cats = cleanRes.Categories || [];
        const junkMB = Math.round(((Number(cleanRes.TotalBytes) || 0) / (1024 * 1024)) * 10) / 10;
        let junkPen = Math.min(30, Math.floor(junkMB / 100) * 3);
        if (junkMB > 20 && junkPen < 4) junkPen = 4;
        const pen = res.Penalties || {};
        const score = Math.max(0, 100 - junkPen - (pen.Startup || 0) - (pen.Disk || 0) - (pen.Privacy || 0));
        res.Score = score;
        res.Grade = score >= 90 ? 'A' : score >= 75 ? 'B' : score >= 55 ? 'C' : 'D';
        res.Penalties = { ...pen, Junk: junkPen };
        res.DeepClean = cleanRes;
        res.Summary = { ...(res.Summary || {}), JunkBytes: cleanRes.TotalBytes, JunkMB: junkMB, JunkFiles: cleanRes.TotalFiles };
        res.RecommendedCleanIds = cats.filter(c => !c.ReadOnly && c.DefaultChecked && ((Number(c.Bytes) || 0) > 0 || (Number(c.FileCount) || 0) > 0)).map(c => c.Id);
      }
      renderBoostScan(res);
      if (diagRes && diagRes.Ok) renderRootCauseDiagnostics(diagRes);
      showToast(`Salud del PC: ${res.Score}/100 (Grado ${res.Grade})`);
    } else if (diagRes && diagRes.Ok) {
      renderRootCauseDiagnostics(diagRes);
    }
  } catch (e) { showToast(String(e)); }
  finally {
    if (btn) { btn.disabled = false; btn.textContent = 'Analizar ahora'; }
    if (!fromBusy) setBusy(false);
  }
}

document.getElementById('bs-btn-scan')?.addEventListener('click', () => runBsHealthScan(false));
document.getElementById('bs-clean-rescan')?.addEventListener('click', () => runBsFastCleanScan(false));
document.getElementById('bs-clean-hero-scan')?.addEventListener('click', () => runBsFastCleanScan(false));
document.getElementById('bs-startup-refresh')?.addEventListener('click', () => runBsStartupScan(false, false));
document.getElementById('bs-startup-hero-scan')?.addEventListener('click', () => runBsStartupScan(false, false));

document.querySelectorAll('#bs-startup-filters .bs-chip').forEach(ch => {
  ch.addEventListener('click', () => {
    bsState.startupFilter = ch.dataset.bsSt || 'all';
    document.querySelectorAll('#bs-startup-filters .bs-chip').forEach(x => x.classList.toggle('active', x === ch));
    renderBsStartup();
  });
});

document.getElementById('bs-startup-search')?.addEventListener('input', e => {
  bsState.startupQuery = e.target.value || '';
  renderBsStartup();
});

document.querySelectorAll('#bs-clean-filters .bs-chip').forEach(ch => {
  ch.addEventListener('click', () => {
    bsState.cleanFilter = ch.dataset.bsGrp || 'all';
    document.querySelectorAll('#bs-clean-filters .bs-chip').forEach(x => x.classList.toggle('active', x === ch));
    renderBsClean();
  });
});

document.getElementById('bs-clean-apply')?.addEventListener('click', async () => {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  const ids = [...bsState.selectedClean];
  if (!ids.length) { showToast('Marca al menos una categoría.'); return; }
  let selBytes = 0;
  for (const c of (bsState.cleanCats || [])) {
    if (bsState.selectedClean.has(c.Id)) selBytes += Number(c.Bytes) || 0;
  }
  const hasRecycle = ids.includes('win-recycle');
  const recycleNote = hasRecycle
    ? ' Incluye Papelera de reciclaje: se vaciará por completo, sin filtro de 24 h (incluyendo archivos eliminados recientemente).'
    : '';
  const ok = typeof askConfirm === 'function'
    ? await askConfirm({
        eyebrow: 'CONFIRMAR LIMPIEZA',
        title: `¿Limpiar ${fmtBytes(selBytes)} ahora?`,
        body: `Se eliminarán archivos temporales mayores a 24 h en ${ids.length} categoría(s). Los archivos en uso se omiten de forma segura.${recycleNote}`,
        okLabel: `Limpiar ${fmtBytes(selBytes)}`
      })
    : true;
  if (!ok) return;
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  setBusy(true);
  let modalCfg = null;
  try {
    const t0 = performance.now();
    const res = await withActivity(`Limpiando ${fmtBytes(selBytes)}`, () => invoke('run_deep_clean', { categories: ids }));
    const secs = ((performance.now() - t0) / 1000).toFixed(2) + 's';
    const inUseTxt = (res.InUse || 0) > 0 ? ` · ${res.InUse} en uso (omitidos)` : '';
    const recycleErrTxt = res.RecycleError ? ` · Papelera: ${res.RecycleError}` : '';
    modalCfg = {
      eyebrow: res.Ok ? 'LIMPIEZA COMPLETADA' : 'LIMPIEZA PARCIAL',
      title: res.Ok ? `${fmtBytes(res.FreedBytes)} liberados` : 'Limpieza finalizada con avisos',
      subtitle: res.Ok
        ? `Tu equipo está más ligero. Los archivos en uso se omitieron de forma segura${inUseTxt}.`
        : `Se completaron la mayoría de tareas${inUseTxt}${recycleErrTxt}.`,
      warn: !res.Ok,
      stats: [
        { label: 'Eliminados', value: (Number(res.Deleted) || 0).toLocaleString('es-MX') },
        { label: 'En uso (omitidos)', value: (Number(res.InUse) || 0).toLocaleString('es-MX') },
        { label: 'Fallos', value: String(Number(res.Failed) || 0) },
        { label: 'Tiempo', value: secs }
      ]
    };
    await runBsFastCleanScan(true);
  } catch (e) { showToast(String(e)); }
  finally { setBusy(false); }
  if (modalCfg) showResultModal(modalCfg);
});

document.getElementById('bs-priv-clean')?.addEventListener('click', async () => {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  const ids = [...bsState.selectedPrivacy];
  if (!ids.length) { showToast('Marca al menos una opción de privacidad.'); return; }
  const directIds = ids.filter(id => id !== 'run-mru' && id !== 'typed-paths');
  const directNote = directIds.length
    ? ` Incluye ${directIds.length} categoría(s) de limpieza directa (no reversible).`
    : ' Todos los valores de registro seleccionados se respaldan antes de borrarse.';
  const ok = typeof askConfirm === 'function'
    ? await askConfirm({
        eyebrow: 'CONFIRMAR PRIVACIDAD',
        title: `¿Limpiar ${ids.length} categoría(s) de privacidad?`,
        body: `Se limpiarán los rastros marcados en tu sesión.${directNote}`,
        okLabel: `Limpiar (${ids.length})`
      })
    : true;
  if (!ok) return;
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  setBusy(true);
  let modalCfg = null;
  try {
    const t0 = performance.now();
    const res = await withActivity('Limpiando rastros de privacidad', () => invoke('run_privacy_clean', { targets: ids }));
    const secs = ((performance.now() - t0) / 1000).toFixed(2) + 's';
    if (res.BackupId) {
      bsState.lastPrivacyBackupId = res.BackupId;
      const rb = document.getElementById('bs-priv-restore');
      if (rb) rb.hidden = false;
    }
    modalCfg = {
      eyebrow: res.Ok ? 'PRIVACIDAD LIMPIA' : 'LIMPIEZA PARCIAL',
      title: `${Number(res.Cleaned) || 0} elementos limpiados`,
      subtitle: res.BackupId ? 'Se guardó un respaldo automático de tus valores de registro.' : 'Limpieza directa completada.',
      warn: !res.Ok,
      stats: [
        { label: 'Limpiados', value: String(Number(res.Cleaned) || 0) },
        { label: 'Fallos', value: String(Number(res.Failed) || 0) },
        { label: 'Respaldo', value: res.BackupId ? 'Sí' : 'No' },
        { label: 'Tiempo', value: secs }
      ],
      onUndo: res.BackupId ? async () => {
        const rr = await withActivity('Restaurando respaldo de privacidad', () => invoke('restore_privacy_backup', { backupId: res.BackupId }));
        if (rr.Ok) clearBsPrivacyBackupUi();
        showToast(rr.Ok ? `Respaldo restaurado (${rr.Restored} valores)` : (rr.Error || 'Error al restaurar'));
        await runBsPrivacyScan(true);
      } : null
    };
    await runBsPrivacyScan(true);
  } catch (e) { showToast(String(e)); }
  finally { setBusy(false); }
  if (modalCfg) showResultModal(modalCfg);
});

document.getElementById('bs-priv-restore')?.addEventListener('click', async () => {
  if (!invoke || !bsState.lastPrivacyBackupId) return;
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  setBusy(true);
  try {
    const res = await withActivity('Restaurando respaldo de privacidad', () => invoke('restore_privacy_backup', { backupId: bsState.lastPrivacyBackupId }));
    if (res.Ok) {
      clearBsPrivacyBackupUi();
      await runBsPrivacyScan(true);
    }
    showToast(res.Ok ? `Respaldo restaurado (${res.Restored} valores)` : (res.Error || 'Error al restaurar'));
  } catch (e) { showToast(String(e)); }
  finally { setBusy(false); }
});

document.getElementById('bs-btn-fix')?.addEventListener('click', async () => {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  const cleanIds = [...bsState.selectedClean];
  const privIds = [...bsState.selectedPrivacy];
  if (!cleanIds.length && !privIds.length) return;
  const hasRecycleFix = cleanIds.includes('win-recycle');
  const recycleNoteFix = hasRecycleFix
    ? ' Incluye Papelera de reciclaje: se vaciará por completo, sin filtro de 24 h (incluyendo archivos eliminados recientemente).'
    : '';
  const ok = typeof askConfirm === 'function'
    ? await askConfirm({
        eyebrow: 'REPARACIÓN RÁPIDA',
        title: `¿Aplicar ${cleanIds.length + privIds.length} categoría(s)?`,
        body: `Se limpiarán temporales seleccionados (>24 h) y rastros de privacidad. Los valores de registro se respaldan automáticamente antes de borrarse.${recycleNoteFix}`,
        okLabel: 'Aplicar reparación'
      })
    : true;
  if (!ok) return;
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  setBusy(true);
  const t0 = performance.now();
  let errors = 0;
  let freedBytes = 0;
  let deleted = 0;
  let inUse = 0;
  let privCleaned = 0;
  let backupId = '';
  try {
    if (cleanIds.length) {
      try {
        const res = await withActivity('Reparación rápida: limpiando temporales', () => invoke('run_deep_clean', { categories: cleanIds }));
        freedBytes = Number(res?.FreedBytes) || 0;
        deleted = Number(res?.Deleted) || 0;
        inUse = Number(res?.InUse) || 0;
        if (!res || !res.Ok) errors++;
      } catch (e) { errors++; showToast(String(e)); }
    }
    if (privIds.length) {
      try {
        const res = await withActivity('Reparación rápida: limpiando privacidad', () => invoke('run_privacy_clean', { targets: privIds }));
        privCleaned = Number(res?.Cleaned) || 0;
        if (res && res.BackupId) {
          backupId = res.BackupId;
          bsState.lastPrivacyBackupId = res.BackupId;
          const rb = document.getElementById('bs-priv-restore');
          if (rb) rb.hidden = false;
        }
        if (!res || !res.Ok) errors++;
      } catch (e) { errors++; showToast(String(e)); }
    }
    const secs = ((performance.now() - t0) / 1000).toFixed(2) + 's';
    const modalCfg = {
      eyebrow: errors === 0 ? 'REPARACIÓN COMPLETADA' : 'REPARACIÓN PARCIAL',
      title: errors === 0 ? `${fmtBytes(freedBytes)} liberados` : `Completado con ${errors} aviso(s)`,
      subtitle: 'Tu equipo fue analizado y limpiado de forma segura.',
      warn: errors > 0,
      stats: [
        { label: 'Eliminados', value: deleted.toLocaleString('es-MX') },
        { label: 'Privacidad', value: String(privCleaned) },
        { label: 'En uso', value: inUse.toLocaleString('es-MX') },
        { label: 'Tiempo', value: secs }
      ],
      onUndo: backupId ? async () => {
        const rr = await withActivity('Restaurando respaldo de privacidad', () => invoke('restore_privacy_backup', { backupId }));
        if (rr.Ok) clearBsPrivacyBackupUi();
        showToast(rr.Ok ? `Respaldo restaurado (${rr.Restored} valores)` : (rr.Error || 'Error al restaurar'));
        await runBsHealthScan(true);
      } : null
    };
    await runBsHealthScan(true);
    setBusy(false);
    showResultModal(modalCfg);
    return;
  } finally { setBusy(false); }
});

document.getElementById('bs-dism-check')?.addEventListener('click', async () => {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  const statusEl = document.getElementById('bs-disk-status');
  setBusy(true);
  if (statusEl) { statusEl.hidden = false; statusEl.textContent = 'Ejecutando DISM /CheckHealth... no cierres esta ventana.'; }
  showToast('Ejecutando DISM /CheckHealth...');
  try {
    const t0 = performance.now();
    const res = await withActivity('DISM /CheckHealth', () => invoke('run_integrity_check', { mode: 'CheckHealth' }));
    const secs = ((performance.now() - t0) / 1000).toFixed(2) + 's';
    const rawOut = String(res.Output || '').trim();
    const shortOut = rawOut.length > 320 ? rawOut.slice(0, 320) + '...' : (rawOut || `Código de salida: ${res.ExitCode ?? 0}`);
    if (statusEl) statusEl.textContent = shortOut;
    showResultModal({
      eyebrow: res.Ok ? 'DISM FINALIZADO' : 'DISM CON ERROR',
      title: res.Ok ? 'DISM /CheckHealth finalizado' : 'DISM terminó con error',
      subtitle: shortOut,
      warn: !res.Ok,
      stats: [{ label: 'Herramienta', value: 'DISM' }, { label: 'Código', value: String(res.ExitCode ?? 0) }, { label: 'Tiempo', value: secs }]
    });
  } catch (e) {
    if (statusEl) statusEl.textContent = String(e);
    showToast(String(e));
  } finally { setBusy(false); }
});

document.getElementById('bs-sfc-scan')?.addEventListener('click', async () => {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  const statusEl = document.getElementById('bs-disk-status');
  setBusy(true);
  if (statusEl) { statusEl.hidden = false; statusEl.textContent = 'Ejecutando SFC /scannow (puede tardar varios minutos)... no cierres esta ventana.'; }
  showToast('Ejecutando SFC /scannow (puede tardar)...');
  try {
    const t0 = performance.now();
    const res = await withActivity('SFC /scannow (sistema)', () => invoke('run_integrity_check', { mode: 'SfcScan' }));
    const secs = ((performance.now() - t0) / 1000).toFixed(2) + 's';
    const rawOut = String(res.Output || '').trim();
    const shortOut = rawOut.length > 320 ? '...' + rawOut.slice(-320) : (rawOut || `Código de salida: ${res.ExitCode ?? 0}`);
    if (statusEl) statusEl.textContent = shortOut;
    showResultModal({
      eyebrow: res.Ok ? 'SFC FINALIZADO' : 'SFC CON ERROR',
      title: res.Ok ? 'SFC /scannow finalizado' : 'SFC terminó con error',
      subtitle: shortOut,
      warn: !res.Ok,
      stats: [{ label: 'Herramienta', value: 'SFC' }, { label: 'Código', value: String(res.ExitCode ?? 0) }, { label: 'Tiempo', value: secs }]
    });
  } catch (e) {
    if (statusEl) statusEl.textContent = String(e);
    showToast(String(e));
  } finally { setBusy(false); }
});

async function runFolderScan(mode) {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  const p = (document.getElementById('bs-folder-input')?.value || '').trim();
  if (!p) { showToast('Introduce una ruta de carpeta válida.'); return; }
  const out = document.getElementById('bs-folder-results');
  const smBar = document.getElementById('bs-spacemap-bar');
  const btnMap = document.getElementById('bs-scan-spacemap');
  const btnLarge = document.getElementById('bs-scan-large');
  const btnDups = document.getElementById('bs-scan-dups');
  setBusy(true);
  if (smBar) smBar.hidden = true;
  if (btnMap) btnMap.disabled = true;
  if (btnLarge) btnLarge.disabled = true;
  if (btnDups) btnDups.disabled = true;
  if (out) out.innerHTML = '<p class="ae-sub small">Escaneando carpeta con motor nativo Rust...</p>';
  try {
    const label = mode === 'large' ? 'Buscando archivos grandes (Rust)' : 'Buscando duplicados exactos (Rust)';
    const res = await withActivity(label, () => invoke('scan_disk_folder', { path: p, mode }));
    if (!res.Ok) { if (out) out.innerHTML = `<p class="ae-sub small">${escapeHtml(res.Error || 'Error')}</p>`; return; }
    const truncNote = res.Truncated
      ? `<p class="ae-sub small">Límite alcanzado: se analizaron los primeros ${(Number(res.FilesScanned) || 25000).toLocaleString('es-MX')} archivos.</p>`
      : '';
    if (mode === 'large') {
      const files = res.Files || [];
      if (out) out.innerHTML = truncNote + (files.length
        ? files.map(f => `<div class="bs-row"><div class="bs-row-meta"><span class="bs-row-title">${escapeHtml(f.Name)}</span><span class="bs-row-sub">${escapeHtml(f.Path)}</span></div><span class="bs-badge">${f.SizeMB} MB</span></div>`).join('')
        : '<p class="ae-sub small">No se hallaron archivos mayores a 50 MB.</p>');
    } else {
      const groups = res.Groups || [];
      const skipNote = (Number(res.SkippedErrors) || 0) > 0
        ? `<p class="ae-sub small">Aviso: ${(Number(res.SkippedErrors) || 0).toLocaleString('es-MX')} archivos o carpetas inaccesibles omitidos.</p>`
        : '';
      if (out) out.innerHTML = truncNote + skipNote + (groups.length
        ? groups.map(g => `<div class="bs-row"><div class="bs-row-meta"><span class="bs-row-title">${g.Count} copias (${g.SizeKB} KB c/u)</span><span class="bs-row-sub">${escapeHtml((g.Paths || []).join(' · '))}</span></div><span class="bs-badge med">${fmtBytes(g.ReclaimableBytes)}</span></div>`).join('')
        : '<p class="ae-sub small">Sin duplicados detectados.</p>');
    }
  } catch (e) {
    if (out) out.innerHTML = `<p class="ae-sub small">${escapeHtml(String(e))}</p>`;
    showToast(String(e));
  } finally {
    if (btnMap) btnMap.disabled = false;
    if (btnLarge) btnLarge.disabled = false;
    if (btnDups) btnDups.disabled = false;
    setBusy(false);
  }
}

let bsSpaceMapParent = '';
async function runSpaceMap(overridePath = null) {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  const input = document.getElementById('bs-folder-input');
  const target = overridePath !== null ? String(overridePath).trim() : (input?.value || '').trim();
  const out = document.getElementById('bs-folder-results');
  const smBar = document.getElementById('bs-spacemap-bar');
  const btnMap = document.getElementById('bs-scan-spacemap');
  const btnLarge = document.getElementById('bs-scan-large');
  const btnDups = document.getElementById('bs-scan-dups');
  setBusy(true);
  if (btnMap) btnMap.disabled = true;
  if (btnLarge) btnLarge.disabled = true;
  if (btnDups) btnDups.disabled = true;
  if (out) out.innerHTML = '<p class="ae-sub small">Calculando mapa de espacio en Rust...</p>';
  try {
    const res = await withActivity('Calculando mapa de espacio (Rust)', () =>
      invoke('scan_space_map', { path: target || null })
    );
    if (!res || !res.Ok) {
      if (out) out.innerHTML = `<p class="ae-sub small">${escapeHtml(res?.Error || 'Error al calcular mapa')}</p>`;
      return;
    }
    if (input && res.RootPath) input.value = res.RootPath;
    bsSpaceMapParent = res.ParentPath || '';
    const pathEl = document.getElementById('bs-spacemap-path');
    const totEl = document.getElementById('bs-spacemap-total');
    const upBtn = document.getElementById('bs-spacemap-up');
    if (pathEl) pathEl.textContent = res.RootPath || '';
    if (totEl) totEl.textContent = `${fmtBytes(res.TotalBytes)} · ${(Number(res.FilesScanned) || 0).toLocaleString('es-MX')} archivos`;
    if (upBtn) upBtn.disabled = !bsSpaceMapParent;
    if (smBar) smBar.hidden = false;

    const truncNote = res.Truncated
      ? `<p class="ae-sub small">Tope de seguridad alcanzado (${(Number(res.FilesScanned) || 120000).toLocaleString('es-MX')} archivos). Entra en una carpeta para ver su desglose exacto.</p>`
      : '';
    const skipCount = Number(res.SkippedErrors) || 0;
    const skipNote = skipCount > 0
      ? `<p class="ae-sub small">Se omitieron ${skipCount.toLocaleString('es-MX')} carpetas o archivos sin acceso; los totales son parciales.</p>`
      : '';
    const entries = res.Entries || [];
    if (out) {
      out.innerHTML = truncNote + skipNote + (entries.length
        ? entries.map(e => {
            const rawPct = Math.max(0, Math.min(100, Number(e.Percent) || 0));
            const barPct = rawPct > 0 ? Math.max(2, rawPct) : 0;
            const arrow = e.IsDir ? ' →' : '';
            return `<button type="button" class="bs-row bs-spacemap-row" data-sm-path="${escapeHtml(e.Path)}" ${e.IsDir ? '' : 'disabled'}><div class="bs-spacemap-top"><span class="bs-row-meta"><span class="bs-row-title">${escapeHtml(e.Name)}${arrow}</span><span class="bs-row-sub">${(Number(e.FileCount) || 0).toLocaleString('es-MX')} archivos</span></span><span class="bs-clean-right"><span class="bs-size">${fmtBytes(e.Bytes)}</span><span class="bs-badge">${rawPct.toFixed(1)}%</span></span></div><div class="bs-bar"><span style="width:${barPct}%"></span></div></button>`;
          }).join('')
        : '<p class="ae-sub small">Carpeta vacía o sin archivos accesibles.</p>');
      out.querySelectorAll('.bs-spacemap-row:not(:disabled)').forEach(btn => {
        btn.addEventListener('click', () => {
          if (btn.dataset.smPath) runSpaceMap(btn.dataset.smPath);
        });
      });
    }
  } catch (e) {
    if (out) out.innerHTML = `<p class="ae-sub small">${escapeHtml(String(e))}</p>`;
    showToast(String(e));
  } finally {
    if (btnMap) btnMap.disabled = false;
    if (btnLarge) btnLarge.disabled = false;
    if (btnDups) btnDups.disabled = false;
    setBusy(false);
  }
}

function renderRootCauseDiagnostics(diag) {
  if (!diag || !diag.Ok) return;
  const body = document.getElementById('bs-diag-body');
  const headline = document.getElementById('bs-diag-headline');
  if (body) body.hidden = false;
  if (headline && diag.Headline) headline.textContent = diag.Headline;

  const boot = diag.Boot || {};
  const bootBadge = document.getElementById('bs-diag-boot-badge');
  const bootMetrics = document.getElementById('bs-diag-boot-metrics');
  const bootNote = document.getElementById('bs-diag-boot-note');
  const slowList = document.getElementById('bs-diag-slow-list');
  if (bootBadge) {
    const bSec = boot.OsBootSeconds ?? boot.BiosPostSeconds;
    bootBadge.textContent = bSec !== null && bSec !== undefined ? `${bSec} s` : 'Sin datos';
    bootBadge.className = `bs-badge ${bSec && bSec > 45 ? 'high' : bSec && bSec > 20 ? 'med' : 'safe'}`;
  }
  if (bootMetrics) {
    const cards = [];
    cards.push(`<div class="bs-diag-metric"><span>Tiempo BIOS</span><strong>${boot.BiosPostSeconds !== null && boot.BiosPostSeconds !== undefined ? `${boot.BiosPostSeconds} s` : 'N/D'}</strong></div>`);
    if (boot.PerfLogAvailable && boot.OsBootSeconds !== null && boot.OsBootSeconds !== undefined) {
      cards.push(`<div class="bs-diag-metric"><span>Arranque Windows</span><strong>${boot.OsBootSeconds} s</strong></div>`);
    }
    cards.push(`<div class="bs-diag-metric"><span>Encendido</span><strong>${boot.UptimeHours !== null && boot.UptimeHours !== undefined ? `${boot.UptimeHours} h` : 'N/D'}</strong></div>`);
    bootMetrics.innerHTML = cards.join('');
  }
  if (bootNote) bootNote.textContent = boot.Note || '';
  if (slowList) {
    const slow = boot.SlowStartupApps || [];
    const enabledCount = (bsState.startupItems || []).filter(i => i.Enabled && !i.IsCritical).length;
    const highCount = (bsState.startupItems || []).filter(i => i.Enabled && i.Impact === 'High').length;
    slowList.innerHTML = slow.length
      ? slow.map(s => `<div class="bs-diag-item"><div class="bs-diag-item-copy"><strong>${escapeHtml(s.Name)}</strong><span>Retrasó el arranque${s.DelaySeconds ? ` en ${s.DelaySeconds} s` : ''}.</span></div><button type="button" class="ae-btn ghost sm bs-diag-jump" data-jump="startup">Ver Inicio</button></div>`).join('')
      : `<div class="bs-diag-item"><div class="bs-diag-item-copy"><strong>Apps activas al encender</strong><span>${enabledCount ? `${enabledCount} apps activas (${highCount} de alto impacto). Desactiva las que no uses diario para acelerar el arranque.` : 'Revisa qué aplicaciones arrancan con Windows para reducir el tiempo de inicio.'}</span></div><button type="button" class="ae-btn tonal sm bs-diag-jump" data-jump="startup">Gestionar inicio</button></div>`;
  }

  const stab = diag.Stability || {};
  const counts = stab.Counts || {};
  const stabBadge = document.getElementById('bs-diag-stab-badge');
  const stabMetrics = document.getElementById('bs-diag-stab-metrics');
  const findingsEl = document.getElementById('bs-diag-findings');
  if (stabBadge) {
    const st = stab.Status || 'Healthy';
    stabBadge.textContent = st === 'Critical' ? 'Crítico' : st === 'Warning' ? 'Avisos' : st === 'Partial' ? 'Parcial' : 'Estable';
    stabBadge.className = `bs-badge ${st === 'Critical' ? 'high' : (st === 'Warning' || st === 'Partial') ? 'med' : 'safe'}`;
  }
  if (stabMetrics) {
    stabMetrics.innerHTML = [
      `<div class="bs-diag-metric"><span>Pantallazos azules</span><strong>${Number(counts.BugChecks) || 0}</strong></div>`,
      `<div class="bs-diag-metric"><span>Reinicios</span><strong>${Number(counts.UnexpectedShutdowns) || 0}</strong></div>`,
      `<div class="bs-diag-metric"><span>Disco / HW</span><strong>${(Number(counts.DiskErrors) || 0) + (Number(counts.HardwareErrors) || 0)}</strong></div>`,
      `<div class="bs-diag-metric"><span>Cierres de apps</span><strong>${Number(counts.AppCrashes) || 0}</strong></div>`
    ].join('');
  }
  if (findingsEl) {
    const items = stab.Findings || [];
    const notes = [];
    if (stab.SystemLogError) notes.push(`<p class="ae-sub small">No se pudo leer el registro Sistema: ${escapeHtml(stab.SystemLogError)}</p>`);
    if (stab.ApplicationLogError) notes.push(`<p class="ae-sub small">No se pudo leer el registro Aplicación: ${escapeHtml(stab.ApplicationLogError)}</p>`);
    if (stab.Truncated) notes.push('<p class="ae-sub small">Se alcanzó el tope de 60 eventos recientes por registro; los conteos pueden ser mayores.</p>');
    const hasLogErr = Boolean(stab.SystemLogError || stab.ApplicationLogError);
    findingsEl.innerHTML = notes.join('') + (items.length
      ? items.map(f => {
          const btn = f.ActionTab ? `<button type="button" class="ae-btn tonal sm bs-diag-jump" data-jump="${escapeHtml(f.ActionTab)}">${escapeHtml(f.ActionLabel || 'Revisar')}</button>` : '';
          return `<div class="bs-diag-item"><div class="bs-diag-item-copy"><strong>${escapeHtml(f.Title)}</strong><span>${escapeHtml(f.Detail)}</span></div>${btn}</div>`;
        }).join('')
      : (hasLogErr ? '' : '<p class="ae-sub small">No se detectaron incidentes críticos en los últimos 30 días.</p>'));
  }
  document.querySelectorAll('.bs-diag-jump').forEach(btn => {
    btn.addEventListener('click', () => {
      if (btn.dataset.jump) switchBsTab(btn.dataset.jump);
    });
  });
}

async function runRootCauseDiagnostics() {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  const btn = document.getElementById('bs-diag-scan');
  setBusy(true);
  if (btn) { btn.disabled = true; btn.textContent = 'Analizando...'; }
  try {
    const res = await withActivity('Analizando arranque y estabilidad (30 d)', () =>
      invoke('get_root_cause_diagnostics', { days: 30 })
    );
    if (res && res.Ok) {
      renderRootCauseDiagnostics(res);
      showToast(res.Headline || 'Diagnóstico de causa raíz listo');
    } else {
      showToast(res?.Error || 'No se pudo completar el diagnóstico de causa raíz');
    }
  } catch (e) { showToast(String(e)); }
  finally {
    if (btn) { btn.disabled = false; btn.textContent = 'Re-diagnosticar'; }
    setBusy(false);
  }
}

document.getElementById('bs-diag-scan')?.addEventListener('click', runRootCauseDiagnostics);
document.getElementById('bs-scan-spacemap')?.addEventListener('click', () => runSpaceMap(null));
document.getElementById('bs-spacemap-up')?.addEventListener('click', () => {
  if (bsSpaceMapParent) runSpaceMap(bsSpaceMapParent);
});
document.getElementById('bs-scan-large')?.addEventListener('click', () => runFolderScan('large'));
document.getElementById('bs-scan-dups')?.addEventListener('click', () => runFolderScan('duplicates'));

async function runAppsHealthScan(fromBusy = false) {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (!fromBusy && state.isBusy) { showToast(t('toast_busy')); return; }
  const out = document.getElementById('bs-apps-list');
  const heroBtn = document.getElementById('bs-apps-hero-scan');
  if (heroBtn) { heroBtn.disabled = true; heroBtn.textContent = 'Buscando...'; }
  if (!fromBusy) setBusy(true);
  try {
    const res = await withActivity('Consultando winget e inventario de apps', () => invoke('get_software_health'));
    const updates = res?.Updates?.Apps || [];
    const installed = res?.Installed?.Apps || [];
    const orphans = installed.filter(a => a.PossibleOrphan);
    const empty = document.getElementById('bs-apps-empty');
    const box = document.getElementById('bs-apps-results');
    if (empty) empty.hidden = true;
    if (box) box.hidden = false;
    const setTxt = (id, v) => { const el = document.getElementById(id); if (el) el.textContent = String(v); };
    setTxt('bs-apps-kpi-upd', updates.length);
    setTxt('bs-apps-kpi-inst', installed.length);
    setTxt('bs-apps-kpi-orph', orphans.length);
    const rows = [];
    if (res?.Updates && !res.Updates.Available) {
      rows.push('<p class="ae-sub small">winget no está disponible en este equipo.</p>');
    } else if (res?.Updates && res.Updates.Available && !res.Updates.Ok) {
      rows.push(`<p class="ae-sub small">No se pudo consultar winget: ${escapeHtml(res.Updates.Error || 'error desconocido')}</p>`);
    } else if (updates.length) {
      for (const u of updates) {
        rows.push(`<div class="bs-row bs-st-card"><div class="bs-st-top"><div class="bs-row-meta"><span class="bs-row-title">${escapeHtml(u.Name)}</span><span class="bs-row-sub">${escapeHtml(u.Id)} · ${escapeHtml(u.CurrentVersion)} → ${escapeHtml(u.AvailableVersion)}</span></div><button type="button" class="ae-btn tonal sm bs-wg-upd" data-id="${escapeHtml(u.Id)}">Actualizar</button></div></div>`);
      }
    } else {
      rows.push('<p class="ae-sub small">Todas las apps gestionadas por winget están al día.</p>');
    }
    for (const o of orphans) {
      rows.push(`<div class="bs-row bs-st-card"><div class="bs-st-top"><div class="bs-row-meta"><span class="bs-row-title">${escapeHtml(o.Name)}</span><span class="bs-row-sub">${escapeHtml(o.InstallLocation)}</span></div><span class="bs-badge med">Resto</span></div></div>`);
    }
    if (out) {
      out.innerHTML = rows.join('');
      out.querySelectorAll('.bs-wg-upd').forEach(btn => btn.addEventListener('click', async () => {
        if (state.isBusy) { showToast(t('toast_busy')); return; }
        setBusy(true);
        try {
          const r = await withActivity(`Actualizando ${btn.dataset.id}`, () => invoke('update_winget_app', { id: btn.dataset.id }));
          showResultModal({
            eyebrow: r.Ok ? 'ACTUALIZACIÓN COMPLETA' : 'REVISIÓN NECESARIA',
            title: r.Ok ? `${btn.dataset.id} actualizado` : `No se pudo actualizar ${btn.dataset.id}`,
            subtitle: r.Ok ? 'El paquete se instaló mediante winget sin errores.' : (r.Output || 'Revisa los permisos o si la app está abierta.'),
            warn: !r.Ok,
            stats: [{ label: 'Paquete', value: btn.dataset.id }, { label: 'Código', value: String(r.ExitCode ?? 0) }]
          });
          if (r.Ok) await runAppsHealthScan(true);
        } catch (e) { showToast(String(e)); }
        finally { setBusy(false); }
      }));
    }
  } catch (e) {
    if (out) out.innerHTML = `<p class="ae-sub small">${escapeHtml(String(e))}</p>`;
  } finally {
    if (heroBtn) { heroBtn.disabled = false; heroBtn.textContent = 'Buscar actualizaciones ahora'; }
    if (!fromBusy) setBusy(false);
  }
}

document.getElementById('bs-apps-scan')?.addEventListener('click', () => runAppsHealthScan(false));
document.getElementById('bs-wu-repair')?.addEventListener('click', async () => {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  const ok = typeof askConfirm === 'function'
    ? await askConfirm({
        eyebrow: 'REPARAR WINDOWS UPDATE',
        title: '¿Reiniciar componentes de Windows Update?',
        body: 'Se reiniciará el sistema de actualizaciones de Windows y se limpiará su caché temporal (con copia de seguridad por si hace falta revertir).',
        okLabel: 'Reparar ahora'
      })
    : true;
  if (!ok) return;
  if (state.isBusy) { showToast(t('toast_busy')); return; }
  setBusy(true);
  try {
    const res = await withActivity('Reparando Windows Update', () => invoke('repair_windows_update'));
    showResultModal({
      eyebrow: res.Ok ? 'WINDOWS UPDATE REPARADO' : 'REVISIÓN NECESARIA',
      title: res.Ok ? 'Componentes reiniciados' : 'Error reparando Windows Update',
      subtitle: res.Message || '',
      warn: !res.Ok,
      stats: [{ label: 'Respaldo', value: res.BackupPath ? 'Guardado' : 'No requerido' }]
    });
  } catch (e) { showToast(String(e)); }
  finally { setBusy(false); }
});

async function runBsDiskScan(fromBusy = false) {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (!fromBusy && state.isBusy) { showToast(t('toast_busy')); return; }
  const btn = document.getElementById('bs-disk-scan');
  const heroBtn = document.getElementById('bs-disk-hero-scan');
  if (!fromBusy) setBusy(true);
  if (btn) btn.disabled = true;
  if (heroBtn) { heroBtn.disabled = true; heroBtn.textContent = 'Analizando...'; }
  try {
    const res = await withActivity('Analizando salud S.M.A.R.T. y volúmenes', () => invoke('get_disk_health'));
    if (res) {
      renderBsDisk(res);
      const empty = document.getElementById('bs-disk-empty');
      const box = document.getElementById('bs-disk-results');
      if (empty) empty.hidden = true;
      if (box) box.hidden = false;
      markBsScanBtnDone('bs-disk-scan');
    }
  } catch (e) { showToast(String(e)); }
  finally {
    if (btn) btn.disabled = false;
    if (heroBtn) { heroBtn.disabled = false; heroBtn.textContent = 'Analizar discos ahora'; }
    if (!fromBusy) setBusy(false);
  }
}

async function runBsPrivacyScan(fromBusy = false) {
  if (!invoke) { showToast(t('toast_preview_only')); return; }
  if (!fromBusy && state.isBusy) { showToast(t('toast_busy')); return; }
  const btn = document.getElementById('bs-priv-rescan');
  const heroBtn = document.getElementById('bs-priv-hero-scan');
  if (!fromBusy) setBusy(true);
  if (btn) btn.disabled = true;
  if (heroBtn) { heroBtn.disabled = true; heroBtn.textContent = 'Escaneando...'; }
  try {
    const res = await withActivity('Escaneando privacidad y registro', () => invoke('get_privacy_scan'));
    if (res && res.Ok) {
      const targets = res.Privacy?.Targets || [];
      const issues = res.RegistryIssues?.Issues || [];
      bsState.selectedPrivacy = new Set(targets.filter(tg => tg.DefaultChecked && (Number(tg.Count) || 0) > 0).map(tg => tg.Id));
      renderBsPrivacy(targets, issues);
      const empty = document.getElementById('bs-priv-empty');
      const box = document.getElementById('bs-priv-results');
      if (empty) empty.hidden = true;
      if (box) box.hidden = false;
      const setTxt = (id, v) => { const el = document.getElementById(id); if (el) el.textContent = String(v); };
      setTxt('bs-priv-kpi-traces', res.Privacy?.TotalItems || 0);
      setTxt('bs-priv-kpi-sel', bsState.selectedPrivacy.size);
      setTxt('bs-priv-kpi-reg', issues.length);
      markBsScanBtnDone('bs-priv-rescan');
      updateBsPrivacyCleanBtn();
    }
  } catch (e) { showToast(String(e)); }
  finally {
    if (btn) btn.disabled = false;
    if (heroBtn) { heroBtn.disabled = false; heroBtn.textContent = 'Escanear privacidad ahora'; }
    if (!fromBusy) setBusy(false);
  }
}

document.getElementById('bs-disk-scan')?.addEventListener('click', () => runBsDiskScan(false));
document.getElementById('bs-disk-hero-scan')?.addEventListener('click', () => runBsDiskScan(false));
document.getElementById('bs-priv-rescan')?.addEventListener('click', () => runBsPrivacyScan(false));

// Delegated pointer-tracking specular spotlight (rAF-throttled, zero layout thrash)
(() => {
  if (window.matchMedia?.('(prefers-reduced-motion: reduce)').matches) return;
  const SPOTLIGHT_SEL = '.ae-mission-card, .bs-stat-link, .bs-st-card, .bs-clean-card, .ae-forge-card, .ae-vault-card';
  let rafPending = false;
  let lastEv = null;
  document.addEventListener('pointermove', (e) => {
    lastEv = e;
    if (rafPending) return;
    rafPending = true;
    requestAnimationFrame(() => {
      rafPending = false;
      const ev = lastEv;
      if (!ev || !ev.target?.closest) return;
      const card = ev.target.closest(SPOTLIGHT_SEL);
      if (!card) return;
      const r = card.getBoundingClientRect();
      card.style.setProperty('--mx', `${Math.round(ev.clientX - r.left)}px`);
      card.style.setProperty('--my', `${Math.round(ev.clientY - r.top)}px`);
    });
  }, { passive: true });
})();
document.getElementById('bs-priv-hero-scan')?.addEventListener('click', () => runBsPrivacyScan(false));
document.getElementById('bs-apps-hero-scan')?.addEventListener('click', () => runAppsHealthScan(false));

document.querySelectorAll('.bs-stat-link').forEach(btn => {
  btn.addEventListener('click', () => {
    const t = btn.dataset.jumpTab;
    if (t) switchBsTab(t);
  });
});

document.querySelectorAll('.bs-tab').forEach(tab => {
  tab.addEventListener('click', () => switchBsTab(tab.dataset.bsTab));
});
