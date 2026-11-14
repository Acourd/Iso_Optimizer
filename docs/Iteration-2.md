# ISOMETRY 2.2 — Segunda iteración

28 de octubre de 2026.

## Decisión de producto

El optimizador se desarrolla como un centro de cambios de Windows verificables y recuperables. Las prioridades son fiabilidad, claridad y control del usuario. Un perfil prepara una selección; no implica que esas opciones ya estén aplicadas ni promete una mejora universal de FPS.

## Cambios entregados

### Operaciones en segundo plano

Aplicar, revertir, crear copias, limpiar, mantener la aplicación, reparar red, configurar DNS y purgar memoria se ejecutan en un runspace separado de WPF. Una cola comunica los resultados al hilo de interfaz; el motor no accede a controles. Se impiden operaciones simultáneas y se liberan los recursos al finalizar, incluso si falla la inicialización. El ejecutable incluye el mismo código del worker que la versión desde fuentes. Las rutas se transmiten como argumentos, sin interpolarlas como código.

El indicador muestra progreso y permite solicitar detención. La operación termina el paso actual antes de detenerse. Los cambios completados permanecen aplicados y conservan su recuperación. Las entradas todavía no revertidas se mantienen en el journal; no se reportan como éxitos. Cerrar la ventana durante una operación solicita detención y espera al final del paso; no fuerza la interrupción de una escritura.

### Comprobación del estado

Las 18 acciones nativas reversibles incorporan comprobaciones de aplicación y de reversión. Cubren planes e índices de energía, hibernación, tareas programadas, RSS, energía de NIC, MTU, DNS, configuración NTP, certificados, BCD, autotuning TCP, compresión de memoria y NTFS. El código de salida sigue siendo obligatorio: una lectura posterior no oculta un error del comando. Si el comando termina bien pero el estado no coincide, se trata como fallo y se intenta compensar. Una reversión sin comprobar conserva su entrada para reintento.

Estas lecturas comprueban la configuración visible del sistema; no prueban el efecto físico de un controlador ni el rendimiento tras reiniciar. Winsock continúa identificado como una acción sin reversión automática. El detector periódico de desvíos del panel sigue limitado a valores de registro y servicios registrados.

### Corrección NTFS y perfiles

La captura anterior consultaba DisableLastAccess, aunque fsutil modifica NtfsDisableLastAccessUpdate. La nueva implementación consulta y restaura el índice real mediante fsutil behavior query/set disablelastaccess. Un journal antiguo que no capturó ese estado no permite reconstruirlo con certeza: se conserva para recuperación manual, sin inventar un valor original. El ajuste pasa a riesgo medio y sale de los perfiles de uso general y streaming. [Referencia de Microsoft](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/fsutil-behavior).

### Mantenimiento

Se conserva history.jsonl y la copia más reciente. Solo se consideran sesiones antiguas y copias con el formato conocido, sin recorrer enlaces ni estructuras inesperadas. Las eliminaciones usan rutas literales y solo se contabilizan al confirmarse. Los errores por archivos bloqueados aparecen en los resultados. La cancelación conserva los archivos pendientes.

## Validación

La entrega incluye el registro completo de validate.ps1:

| Suite | Resultado |
|---|---|
| Seguridad del journal | 38 comprobaciones |
| Transacciones originales | 19 comprobaciones |
| Endurecimiento | 22 comprobaciones |
| Operaciones y cancelación | 8 comprobaciones |
| Verificación y mantenimiento | 21 comprobaciones |
| Catálogo | 74 ejecuciones simuladas |

Además se comprueba la construcción WPF, los clics de perfiles, navegación, inspector y una operación sintética con el ciclo de eventos de WPF activo. La prueba pulsa detener y comprueba progreso, recepción del resultado, liberación del worker y recuperación de los controles. El ejecutable se recompila y se compara su recurso consolidado contra las fuentes.

No se aplicaron optimizaciones reales en el equipo. Las escrituras de prueba utilizan datos temporales y claves HKCU sintéticas que se eliminan al terminar. La captura del indicador de progreso es una vista previa sin cambios del sistema.

## Límites pendientes

El EXE no tiene firma Authenticode. La validación no dispone de un token elevado para ejecutar el EXE con manifiesto UAC: comprueba el contenido embebido y ejecuta la interfaz desde las fuentes. Sigue pendiente una matriz de aplicación, reinicio y reversión en sistemas desechables con distintas versiones de Windows y controladores. La importación y exportación de archivos siguen siendo operaciones locales síncronas.

## Siguientes prioridades

1. Validar en máquinas virtuales desechables la aplicación y reversión reales, incluyendo interrupciones y reinicios, antes de habilitar más opciones agresivas.
2. Incorporar comprobaciones de compatibilidad por ajuste y motivos de indisponibilidad visibles, además del filtro de hardware.
3. Extender el seguimiento de desvíos a las acciones nativas verificables y mejorar los diagnósticos exportables.
4. Mejorar la comparación antes/después con condiciones de medición claras; evitar atribuir mejoras a una selección sin evidencia.
5. Preparar instalación y actualización, separar datos de usuario de los binarios y firmar las distribuciones cuando exista un certificado de firma.

Toda iteración debe incluir una hipótesis concreta, un cambio acotado, regresiones relevantes, compilación y evidencia de validación. Las optimizaciones nuevas no se añaden por popularidad; deben explicar qué cambian, cuándo son compatibles y cómo se recuperan.
