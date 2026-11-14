# ISOMETRY 2.4 — Cambios revisables y mediciones
28 de octubre de 2026.

## Entregado
La aplicación inicia sin ajustes seleccionados. Los perfiles preparan únicamente opciones compatibles. La selección se distingue del estado registrado en el journal; si no hay registros, el inicio indica «Sin cambios registrados», sin presentar una comprobación general del equipo.

«Revisar y aplicar» abre una vista previa que enumera ajustes, nivel de riesgo, recursos afectados, lecturas disponibles y valores de destino conocidos. La extracción de valores literales usa el AST del catálogo, sin ejecutar Apply. Para destinos o valores dinámicos se muestra esa limitación. Las lecturas previas son informativas: el motor captura de nuevo el estado real al ejecutar. «Crear respaldo primero» inicia la copia y vuelve al flujo normal; no aplica automáticamente el plan.

El nuevo módulo Planning.ps1 comprueba detección disponible, build mínimo 19041, coincidencia de hardware y Windows 11 para la opción de timer global. En portátiles, Alto rendimiento, Ultimate, boost agresivo y CPU unpark requieren corriente conocida. La política se ejecuta también en el worker; la batería se consulta de nuevo justo antes de cada ajuste. Es una comprobación básica de aplicabilidad, no una certificación de todos los controladores o juegos.

Se bloquean dos planes activos incompatibles y escrituras literales contradictorias al mismo recurso. Los recursos compartidos sin conflicto resoluble se advierten y mantienen el orden del catálogo. Las opciones informativas no pueden aplicarse. El nivel de riesgo bajo se presenta como «BAJO»; todos los ajustes indican que su beneficio todavía no está medido en ese equipo.

«Mis juegos» permite asociar la selección a un ejecutable y recuperarla después. Solo guarda su nombre de archivo e IDs conocidos en Profiles/game_profiles.json. Cargar reevalúa compatibilidad. No inicia juegos, cambia procesos en tiempo real ni revierte automáticamente al cerrarlos.

«Medir rendimiento» importa CSV de PresentMon en segundo plano y permite elegir explícitamente una serie cuando hay varias. Compara FPS derivados de los intervalos de esa serie, 1% bajo y p99, con separación de métricas y condiciones. Exporta un informe JSON con repeticiones, duraciones, hashes y límites de interpretación. [Guía y fórmulas](Measurement-guide.md).

El menú incluye «Exportar diagnóstico»: versión, build, modelos de hardware, energía, IDs seleccionados y contadores de recuperación. Excluye valores y rutas del journal, claves, nombres de usuario, contenido de registros y rutas personales. No se envía a ningún servicio.

## Verificación
La validación completa incluye 164 casos de regresión aislados y 74 ajustes simulados. Desglose: seguridad 38, transacciones 19, endurecimiento 22, operaciones 12, verificación 21, laboratorio 25, presentación 7 y workflow 20.

La GUI sin mostrar comprueba selección inicial vacía, perfiles filtrados, plan bloqueado, clics nativos, comparación exploratoria, reinicio de la comparación y reanudación asíncrona tras elegir una serie. Este último caso usa un worker sintético; la importación real del módulo se prueba aparte con CSV sintéticos. Las mismas comprobaciones se ejecutan sobre el recurso consolidado sin Engine ni Profiles externos.

Las capturas WPF permiten inspeccionar inicio, medición, perfiles, plan de cambios y ventana pequeña en inglés. Son vistas de la aplicación, no resultados de una partida.

No se aplicaron optimizaciones reales al anfitrión. Casos de VM real ejecutados: 0. No se ha medido una mejora de FPS en juegos reales ni se certifica compatibilidad con anticheat o controladores.

## Distribución y trabajo pendiente
El ejecutable incorpora versión 2.4.0.0, conserva el mismo formato de journal y se compara byte a byte con las fuentes consolidadas. La actualización local conserva journals, claves, respaldos y preferencias existentes; los datos nuevos son opcionales y se crean al guardar.

El EXE de desarrollo sigue sin firma Authenticode. La infraestructura existente exige firma válida para releases. Faltan el certificado de publicación y la distribución con actualizaciones verificadas; no se añadió un descargador ni una actualización silenciosa.

Quedan pendientes las pruebas de aplicación/reinicio/reversión en una VM desechable y las de rendimiento, batería, temperaturas y compatibilidad en equipos reales. La captura integrada de partidas y las sesiones temporales por juego tampoco forman parte de esta versión. El importador permite analizar mediciones existentes mientras se prepara esa integración.

## Arquitectura
- Planning.ps1: política, planes de solo lectura, perfiles locales y diagnóstico con campos permitidos.
- Measurements.ps1: lectura acotada, separación de series, métricas y comparación.
- WorkflowUI.ps1: revisión del plan, medición y perfiles.
- Worker.ps1: prevalidación en el motor e importación de capturas fuera del hilo WPF.
