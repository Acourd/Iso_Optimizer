> **Nota histórica:** Describe la interfaz WPF v3.1 (`IsometryProtocol.ps1`). Para la app actual **ISOMETRY AETHER v5** (Rust + Tauri v2), consulta [README.es.md](../README.es.md) o [README.md](../README.md).

# ISOMETRY 3.1 — Windows y Doctor de red
28 de octubre de 2026. Iteración de desarrollo.

## Navegación y presentación
«Optimizar Windows» muestra primero Favoritos y después All Tweaks / Todos los ajustes. El resto de categorías mantiene su orden. Las etiquetas principales y secundarias usan 12 px con pesos distintos para expresar jerarquía. Favoritos e Historial dejan de aparecer íntegramente en mayúsculas. Se conserva la estructura de Biblioteca, Sesión, Rendimiento y Mantenimiento.

El inicio da prioridad a Windows: el botón principal abre su catálogo y las tarjetas reúnen seis paneles actuales del sistema. Gráficos permite revisar GPU por aplicación y optimizaciones para juegos en ventana; Pantalla permite localizar frecuencia y modos admitidos; también hay accesos a aplicaciones al iniciar, descargas de Windows, Modo Juego y energía. Las tarjetas abren Configuración de Windows; no aplican esos cambios automáticamente ni los registran como ajustes propios. Algunas opciones dependen de la versión y del hardware.

Microsoft documenta las [optimizaciones para juegos en ventana de Windows 11](https://support.microsoft.com/en-us/windows/hardware/display-graphics/optimizations-for-windowed-games-in-windows-11) para títulos compatibles de DirectX 10/11. Los accesos usan su [referencia oficial de URI de Configuración](https://learn.microsoft.com/en-us/windows/apps/develop/launch/launch-settings). En Windows 11, la frecuencia avanzada se busca dentro de Pantalla; no se promete abrir directamente una subpágina que carece de URI independiente.

## Diagnóstico de red
«Leer configuración» consulta adaptadores activos, enlace negociado, DNS IPv4, MTU, RSS cuando está disponible y nivel local de TCP Auto-Tuning. El enlace no representa la velocidad de Internet. Los campos que Windows no permite consultar se muestran como no disponibles.

La comprobación de latencia usa un destino IPv4 escrito por el usuario y consulta la ruta efectiva con Find-NetRoute. Si obtiene una puerta de enlace válida, realiza diez sondeos al router y diez al destino, con tiempo límite de 700 ms por sondeo. Si no puede confirmar la ruta, no inventa el adaptador o router usados. Se muestran mediana, p95 por rango más próximo, variación media absoluta entre respuestas consecutivas válidas y porcentaje sin respuesta ICMP. Las muestras ausentes no se convierten en latencia cero ni se unen saltando fallos para calcular variación.

La aplicación señala variación para repetir la prueba; no diagnostica automáticamente al ISP. Un router o servidor puede filtrar ICMP sin impedir el juego. La prueba usa la ruta que seleccione Windows y no fuerza una interfaz distinta. Cancelar detiene el trabajo entre sondeos; un sondeo en curso termina dentro de su límite.

El informe se exporta únicamente si el usuario lo pide. Incluye destino, marcas de tiempo, datos de la ruta y muestras; puede contener datos identificativos de la red. No se envía a un servicio.

## DNS: medir, elegir y recuperar
El comparador envía consultas A reales por UDP/53, sin ejecutar herramientas de consola. Usa dos dominios públicos y dos repeticiones por proveedor, orden inicial rotativo y un límite de 900 ms por consulta. Contrasta Cloudflare, Google, Quad9 y hasta dos servidores IPv4 actuales del adaptador seleccionado. Se mide el servidor principal de cada proveedor; al aplicar se configura también el secundario publicado por ese proveedor.

Se comprueban transacción, pregunta, flags, respuesta no truncada, límites de registros y presencia de una respuesta A completa. El formato sigue [RFC 1035](https://www.rfc-editor.org/info/rfc1035/). No se implementa validación DNSSEC ni fallback TCP en este comparador. Una respuesta truncada, negativa, inválida o sin respuesta se cuenta como no utilizable.

La caché y la ruta influyen en los tiempos; no son medidas de ping del juego. Los resolutores pueden tener políticas distintas de filtrado. Las direcciones provienen de [Cloudflare](https://developers.cloudflare.com/1.1.1.1/ip-addresses/), [Google](https://developers.google.com/speed/public-dns) y [Quad9](https://docs.quad9.net/services/).

No se selecciona automáticamente un proveedor. Solo se ofrece para aplicar si completó sus cuatro consultas. La confirmación muestra adaptador y servidores; la ejecución vuelve a obtener el adaptador activo y limita el cambio a ese adaptador. Antes se cambiaban todos los activos. El journal conserva la configuración previa, incluido DHCP; «Restaurar cambios DNS» recupera los cambios propios registrados. En redes administradas o VPN deben conservarse los resolutores requeridos por la organización.

La reparación de conectividad existente permanece dentro de un apartado avanzado. El pie de ajustes de Windows ya no ocupa espacio en esta página.

## Auto-Tuning y explicaciones del catálogo
Se añade «TCP Auto-Tuning: nivel normal» al catálogo con revisión, journal y comprobación posterior. Captura el nivel anterior para poder restaurarlo. El plan impide seleccionar a la vez normal y desactivado. No se aplica por defecto.

La lectura anterior buscaba el primer texto disabled/normal en netsh y podía confundir RSS con Auto-Tuning. Ahora consulta expresamente AutoTuningLevelLocal del perfil Internet con [Get-NetTCPSetting](https://learn.microsoft.com/en-us/powershell/module/nettcpip/get-nettcpsetting). Un valor desconocido impide inferir un nivel.

Se revisan las explicaciones de DSCP para CS2, QoS reservable, MTU 1420, Nagle/TCP y desactivación de Auto-Tuning. Ya no prometen eliminar colas, recuperar universalmente un porcentaje de ancho de banda ni reducir el lag de paquetes UDP. No se añade una receta universal para RSS, offloads o moderación de interrupciones: Microsoft describe [compromisos entre carga de CPU, transferencia y respuesta](https://learn.microsoft.com/en-us/windows-hardware/drivers/network/performance-in-network-adapters).

## Comprobaciones y límites
Las pruebas nuevas incluyen métricas con respuestas ausentes, cancelación, ruta desconocida, DNS malformado, elección explícita, cambio limitado a un adaptador, transacción TCP y recuperación exacta. Usan configuraciones y comandos simulados, además de un servidor DNS real de prueba en 127.0.0.1 con puerto efímero y un sondeo ICMP local.

La construcción WPF comprueba el orden Favoritos → All Tweaks, escala tipográfica, botones de diagnóstico, elección DNS y destinos permitidos de Configuración con operaciones simuladas. La misma interfaz se ejercita desde el consolidado. El build rechaza errores de sintaxis del consolidado antes de compilar y verifica que los textos Unicode se recuperen íntegros.

También se comprobaron dos consultas DNS reales a resolutores públicos y la disponibilidad de la ruta estructurada del equipo. Son pruebas de conectividad del cliente, no comparativas concluyentes entre proveedores. No se cambió DNS, TCP, energía ni ningún ajuste real del anfitrión. Siguen pendientes la aplicación/reinicio/restauración en VM y la medición repetida en juegos. El EXE de desarrollo sigue sin firma Authenticode.
