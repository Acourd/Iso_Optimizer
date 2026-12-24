> **Nota histórica:** Describe la interfaz WPF v3.0 (`IsometryProtocol.ps1`). Para la app actual **ISOMETRY AETHER v5** (Rust + Tauri v2), consulta [README.es.md](../README.es.md) o [README.md](../README.md).

# ISOMETRY 3.0 — Del catálogo a la sesión de juego
28 de octubre de 2026. Iteración de desarrollo.

## Qué cambió
El inicio ahora organiza el uso alrededor de los juegos instalados: analizar equipo, elegir objetivo, preparar un juego, capturar una partida y recuperar la sesión. El catálogo avanzado de Windows sigue disponible en «Optimizar Windows».

La biblioteca descubre instalaciones locales de Steam y Epic, filtra manifiestos incompletos y permite añadir ejecutables locales. Usa carátulas que ya están en la caché de Steam y un sustituto visual cuando no existen. No descarga ilustraciones ni modifica los launchers. El lanzamiento se delega al Explorer del escritorio; si no está disponible, se pide abrir el juego desde su launcher.

Equilibrado selecciona navegadores detectados para ceder prioridad de CPU. Competitivo añade Spotify y Teams y propone Alto rendimiento si existe y el portátil está conectado. Streaming no preselecciona aplicaciones y omite la recomendación de desactivar Game DVR. Se pueden cambiar estas opciones antes de preparar la sesión; se guardan por juego.

«Preparar y jugar» reduce a BelowNormal la prioridad de procesos seleccionados del usuario y, opcionalmente, cambia el plan de energía durante esa sesión. No libera ni reserva una cantidad de RAM, no suspende aplicaciones y no aumenta la prioridad del juego. La mejora depende de la carga real. Cada cambio se registra con su estado previo. «Terminar y restaurar» recupera los valores que siguen bajo control de ISOMETRY; conserva cambios externos y no toca un PID reutilizado.

La aplicación observa procesos dentro de la instalación del juego cada dos segundos. Después de observar el juego, espera 30 segundos sin procesos para iniciar la recuperación. Si el juego nunca llegó a abrirse, se termina manualmente. Cerrar ISOMETRY con una sesión activa solicita recuperación antes del cierre. Tras un cierre inesperado, el journal mantiene la recuperación pendiente para el siguiente inicio. Se guarda un resumen local de la sesión.

«Captura tu partida» usa PresentMon 2.6.0 x64 incluido en tools/PresentMon. Se verifica su SHA-256 oficial antes de ejecutarlo; se distribuye como archivo separado con su licencia. La captura apunta a un proceso concreto y dura 15–120 segundos. Cancelar espera a que finalice el segmento acotado: conserva el CSV sin añadirlo a la comparación. La aplicación nunca termina el juego. Las capturas se importan al comparador existente de FPS, 1% bajo y p99; si hay varias series se elige una explícitamente. No hay overlay en pantalla.

«Ajustes del juego» incorpora adaptadores iniciales para archivos compatibles de KovaaK's y Fortnite. Ofrece tres niveles de calidad, VSync y límite de FPS, con vista previa exacta, respaldo y recuperación por clave. Requiere juego cerrado y archivo reconocido; no crea configuraciones supuestas. El hash de la vista previa debe coincidir al aplicar. Se preservan otras claves, comentarios, codificación y cambios externos. Estos adaptadores se probaron con archivos de prueba, no con partidas reales. Si la ruta o la sección del juego difieren, la interfaz indica que ese formato aún no está soportado.

## Qué se verificó
La validación completa cubre sintaxis, construcción WPF, eventos de interfaz, operaciones asíncronas, journal y contratos, regresiones del motor y paridad del ejecutable. Los 26 casos nuevos usan bibliotecas, configuraciones, procesos y capturas de prueba. Comprueban transacciones de prioridad, cancelación con compensación, recuperación desde journal, preservación de cambios externos y el flujo que ejecuta un capturador sintético e importa su CSV. Ese capturador no registra eventos del anfitrión.

Las pantallas se renderizaron con datos locales leídos del equipo, incluida la biblioteca real. Esas imágenes muestran la interfaz, no resultados de rendimiento. No se aplicaron ajustes al anfitrión, no se editaron archivos reales de juegos y no se lanzó ninguna partida. La captura real con PresentMon, los ciclos de reinicio de VM y la compatibilidad con anticheat siguen pendientes.

## Archivos y distribución
- Gaming.ps1: biblioteca, launchers, recomendaciones y preparación por juego.
- GameSession.ps1: cambios temporales, identidad de procesos y recuperación.
- Capture.ps1: ejecución acotada del PresentMon oficial verificado.
- GameConfig.ps1: adaptadores, lectura/escritura de INI, respaldo y recuperación.
- ExperienceUI.ps1: inicio, biblioteca y sesión.
- Profiles/library_local.json y preparation_local.json: preferencias creadas al guardar.
- Profiles/Captures, Sessions y GameBackups: datos locales creados al usar las funciones.

Conservar la carpeta tools junto al EXE para capturar partidas. La interfaz, los presets y el motor están consolidados en el EXE; PresentMon es una dependencia externa incluida en el ZIP. El EXE de desarrollo continúa sin firma Authenticode.

## Para acercarse a los productos consolidados
La base funcional del recorrido ya existe. Faltan más tiendas y adaptadores de juegos probados, mediciones reales repetidas, observación de temperatura y GPU, un historial visual de sesiones y un instalador con actualizaciones firmadas. Las reglas adaptativas deben basarse en esas mediciones antes de automatizar más decisiones. [Comparación y prioridades](Competencia-3.0.md).
