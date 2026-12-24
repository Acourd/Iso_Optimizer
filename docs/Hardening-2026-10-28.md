> **Nota histórica:** Este informe documenta la arquitectura WPF anterior a v5 (`ISO_Optimizer.exe` / 74 entradas). Para la versión actual **ISOMETRY AETHER v5** (Rust + Tauri v2, 77 ajustes · 81 contratos), consulta [README.es.md](../README.es.md) o [README.md](../README.md).
>
> Historical report for the first hardening iteration. For the current behavior and limits see [ISOMETRY 2.2](Iteration-2.md).

# ISOMETRY — Endurecimiento técnico y de interfaz

Fecha: 28 de octubre de 2026.

## Resultado

Se corrigieron fallos de ejecución, recuperación e interacción y se reconstruyó ISO_Optimizer.exe. El catálogo conserva 74 entradas visibles y contratos para dos utilidades adicionales. Las pruebas utilizan datos sintéticos; no se activaron optimizaciones sobre el equipo del usuario.

## Cambios principales

- Transacciones: los errores no terminantes provocan compensación; la salida incidental no contamina el objeto de resultado. Una acción sin cambios se informa como omitida. Reaplicar el mismo valor de registro no añade snapshots innecesarios.
- Recuperación: reversión global y de selecciones en orden inverso real, incluso con historial A-B-A. Se bloquea la reversión parcial si sobrescribiría un ajuste posterior. Una restauración fallida conserva las entradas dependientes para reintento.
- Registro: normalización de rutas nativas y del proveedor; rechazo de segmentos relativos; comparación exacta de cadenas y arrays; conservación de tipos y del contenido sin expandir de ExpandString. Revertir un valor que ya desapareció es idempotente.
- Servicios: traducción correcta entre Automatic y Auto; comprobación del inicio y del estado de ejecución al restaurar. Los estados originales desconocidos no se inventan.
- Energía: Ultimate Performance utiliza el GUID creado explícitamente y elimina el plan propio al revertir. USB y boost restauran el plan capturado aunque el usuario haya cambiado de plan. Core parking configura CPMinCores=100 en corriente alterna, en lugar de alterar ValueMax; se conserva el contrato antiguo para recuperar journals anteriores.
- MMCSS: SystemResponsiveness utiliza 10; el texto explica que Windows interpreta valores inferiores a 10 como 20.
- Red: la configuración de energía de NIC captura y restaura propiedades individuales compatibles; conserva la compatibilidad de journals antiguos. El rescate no impone MTU 1420 y avisa de la pérdida de reversibilidad de Winsock. Se completaron los campos de políticas QoS de Fortnite y The Finals. Las tareas programadas se capturan una sola vez y las ausentes se omiten.
- Limpieza: rutas literales, sin evaluación de cadenas; no recorre enlaces/junctions, conserva archivos de las últimas 24 horas y la propia instalación, elimina archivos sin borrado recursivo de carpetas y muestra cantidades confirmadas y errores. La papelera exige selección y confirmación.
- Memoria: purga automática desactivada al iniciar; se comprueba el resultado nativo y ya no se recortan los conjuntos de trabajo de otros procesos.
- Copias: se comprueban las exportaciones de registro y la creación efectiva de un nuevo punto de restauración. No se deja alterada la frecuencia de System Restore.
- Interfaz: se corrigieron los clics en perfiles, el filtro de catálogo y la distinción entre selección, cambio registrado y error. Los avisos informativos no son seleccionables; hay resumen de omitidos, inspector desplazable, navegación por teclado en botones y protección frente a operaciones simultáneas. Los errores se muestran y el progreso se limpia incluso tras una excepción.
- Compilación: genera contratos antes de crear el ejecutable y falla si no puede generarlos. Se eliminó una referencia a un tipo AST inexistente. La validación analiza todos los scripts e incorpora las nuevas suites.

## Verificación

La entrega incluye el registro completo de validación. Las comprobaciones cubren:

| Comprobación | Alcance |
|---|---|
| Seguridad del journal | 38 comprobaciones de contratos, firmas, manipulación, replay, pérdida de clave y bloqueo |
| Transacciones originales | 19 comprobaciones de fallo y compensación |
| Regresiones de endurecimiento | 22 casos sobre tipos, orden, dependencias, idempotencia, snapshots, energía y limpieza |
| Catálogo | 74 ejecuciones simuladas de Apply con hardware sintético y comprobación de contratos y sintaxis de comandos |
| Interfaz | Construcción WPF, clics en tres perfiles, navegación, catálogo visible, inspector y valores iniciales |
| Ejecutable | Recompilación y comparación exacta del recurso consolidado con las fuentes |
| Datos auxiliares | Perfiles, riesgos, traducciones ES/EN y contratos sincronizados |

## Límites de la validación

Las simulaciones comprueban las rutas de código y los contratos; no demuestran ganancias de FPS ni compatibilidad de cada controlador. No se ejecutaron cambios reales de BCD, certificados, red, servicios o energía. Las pruebas de escritura utilizan claves HKCU de prueba que se eliminan al terminar.

El ejecutable no tiene firma Authenticode. El proceso de validación no disponía de un token de administrador, por lo que la ejecución headless del EXE con su manifiesto UAC se omite; sí se ejecutó la interfaz desde las fuentes y se verificó el contenido embebido del EXE. Para distribuir una versión pública conviene completar pruebas de aplicación/reversión en máquinas virtuales desechables de las versiones de Windows admitidas y firmar el binario.

Los comandos nativos se comprueban por códigos de salida; la comprobación de desvíos en el panel cubre valores de registro y servicios registrados. No equivale a un diagnóstico integral del equipo. Algunas operaciones largas todavía se ejecutan en el hilo de interfaz; la protección evita solaparlas, pero pueden causar pausas mientras finalizan. La precisión de recuperación de journals antiguos sigue limitada por los datos que guardó aquella versión.

## Uso y archivos

Inicia con Start-ISOMETRY.cmd o ISO_Optimizer.exe. Seleccionar un perfil prepara la selección; revisa sus riesgos, crea una copia y pulsa Aplicar para cambiar Windows. Conserva Journal.json, sus archivos auxiliares y la clave DPAPI de la instalación original.

Los cambios se entregan con fuentes, ejecutable reconstruido, pruebas y documentación. Los datos de sesión, journals, copias personales y claves no forman parte del paquete limpio.

## Referencias técnicas

- [Microsoft: CPMinCores](https://learn.microsoft.com/en-us/windows-hardware/customize/power-settings/options-for-core-parking-cpmincores).
- [Microsoft: MMCSS y SystemResponsiveness](https://learn.microsoft.com/en-us/windows/win32/procthread/multimedia-class-scheduler-service).
- [Microsoft: opciones de powercfg](https://learn.microsoft.com/en-us/windows-hardware/design/device-experiences/powercfg-command-line-options).
- [Microsoft: configuración de energía de adaptadores](https://learn.microsoft.com/en-us/powershell/module/netadapter/set-netadapterpowermanagement).
- [Microsoft: campos de políticas QoS](https://learn.microsoft.com/en-us/microsoftteams/qos-in-teams-clients).
