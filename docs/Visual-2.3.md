# ISOMETRY 2.3 — Interfaz y rendimiento
28 de octubre de 2026.

## Interfaz
- Paleta de carbón y azul neutro, acento dorado, contraste más claro y espaciado coherente.
- Inicio con resumen principal, contador de selección y cambios registrados; tarjetas de estado y perfiles que ocupan el ancho disponible.
- Catálogo adaptable a una o dos columnas. Los nombres largos pueden ocupar varias líneas.
- Filtros de todos, riesgo bajo, seleccionados y registrados; contador visible y estado vacío.
- Búsqueda con espera de 160 ms, navegación al catálogo desde las herramientas, Ctrl+K para enfocarla y F5 para actualizar el estado.
- Botones WPF nativos con foco visible, activación por teclado y estados deshabilitados. Interruptores coherentes desde su primer dibujo.
- Inspector con mejor legibilidad, acceso al enfocar controles y apertura al pulsar el nombre.
- Diálogos de confirmación y resultados con desplazamiento para mensajes largos.
- Ventana limitada al área de trabajo; navegación desplazable en pantallas pequeñas.
- Indicador RAM proporcional al ancho disponible, con porcentaje limitado a 0–100.

## Código
El nuevo módulo Engine/Presentation.ps1 contiene recursos visuales reutilizables e índices del estado mostrado. Los pinceles compartidos son inmutables; las animaciones usan una copia mutable para no modificar otros controles.

El journal se autentica al cargar o actualizar el estado. La interfaz conserva una instantánea indexada por ajuste; pasar el cursor por las tarjetas ya no vuelve a leerlo. El inspector tampoco se reconstruye al volver a entrar en el mismo ajuste sin una actualización. La actividad reciente se consulta al actualizar, no en cada cambio de selección.

Las mutaciones siguen leyendo y validando el journal en el motor. Las instantáneas visuales no autorizan aplicaciones ni reversiones. F5 y la finalización de las operaciones invalidan la caché de detalle y vuelven a consultar el estado.

La comprobación visual de desvíos acepta los registros ya leídos. La consulta de servicios se limita a los nombres permitidos presentes en esos registros y a sus propiedades Name/StartMode. La consulta de memoria solicita sus dos propiedades necesarias, y el sondeo periódico se omite si la vista está oculta o minimizada, salvo que el usuario active la purga automática.

Se eliminó el antiguo inspector de inicio, que estaba oculto. El empaquetado y el laboratorio incluyen el nuevo módulo. Los perfiles embebidos se decodifican como arrays planos en PowerShell 5.1; se corrigió la selección vacía al usar solamente el ejecutable. El ejecutable incorpora versión de archivo y producto 2.3.0.0.

## Validación
- build.ps1: compilación correcta.
- validate.ps1: PASS; sintaxis, interfaz sin mostrar, motor, contratos, perfiles y recurso embebido del EXE.
- 140 casos de regresión aislados: seguridad 38, transacciones 19, endurecimiento 22, operaciones 8, verificación 21, laboratorio 25 y presentación 7.
- Recurso consolidado ejecutado en una carpeta aislada, sin Engine ni perfiles externos: prueba los perfiles embebidos y las mismas interacciones de la GUI. La nueva prueba de arrays detecta y evita el anidamiento de ConvertFrom-Json en Windows PowerShell 5.1.
- 74 ajustes evaluados mediante simulación de sus operaciones.
- Interfaz: navegación, clics nativos, selección de perfiles, filtros, búsqueda sin resultados, reutilización del inspector, posición inicial del interruptor, foco de botones, estado inicial y valores predeterminados.
- Capturas de la interfaz real WPF: inicio, catálogo con inspector, progreso simulado, herramientas en vivo y ventana de 1000 × 700 en inglés.
- Las nuevas pruebas comprueban que un segundo hover no lee el journal ni reconstruye el inspector, que los recursos visuales se comparten sin alterar las animaciones, y que la consulta de servicios queda acotada.

No se ha medido una mejora de FPS ni de rendimiento de juegos. Las pruebas no aplicaron optimizaciones reales al equipo anfitrión. Casos de VM real ejecutados: 0. El EXE no tiene firma Authenticode; la ejecución de su lanzador con manifiesto UAC quedó omitida por falta de un token administrador. La paridad byte a byte de su recurso con las fuentes sí se comprobó.

## Reproducir capturas sin cambios de sistema
Desde la carpeta del proyecto, en Windows PowerShell 5.1:

```powershell
$env:ISOMETRIA_RENDER = Join-Path $env:TEMP 'isometry-preview.png'
$env:ISOMETRIA_RENDER_LANG = 'ES'
$env:ISOMETRIA_INITIAL_CAT = '__home'
powershell -NoProfile -ExecutionPolicy Bypass -File .\IsometryProtocol.ps1
Remove-Item Env:ISOMETRIA_RENDER,Env:ISOMETRIA_RENDER_LANG,Env:ISOMETRIA_INITIAL_CAT
```

ISOMETRIA_RENDER_WIDTH e ISOMETRIA_RENDER_HEIGHT permiten cambiar el tamaño. ISOMETRIA_RENDER_DETAIL=1 muestra el primer ajuste del catálogo. ISOMETRIA_RENDER_OPERATION=1 dibuja un estado de progreso de demostración; no inicia una operación real.
