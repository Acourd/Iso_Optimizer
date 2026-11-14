# Laboratorio de aplicación, reinicio y reversión

Estado en esta entrega: **preparado y probado con fixtures; no ejecutado en una VM real**. El equipo disponible tiene Windows 11 Home y no dispone de una VM Windows controlable. La presencia de un hipervisor para otras funciones de Windows no equivale a tener un invitado listo para estas pruebas.

## Qué comprueba

El piloto contiene cinco ajustes de registro, servicios y energía. Cada caso se ejecuta sobre una VM Hyper-V desechable, con credenciales de administrador del invitado, y sigue esta secuencia:

1. Crear y comprobar un checkpoint propio, identificado por VM y ejecución.
2. Copiar un paquete limpio que excluye journals, claves, historial y copias personales.
3. Comprobar la construcción de la interfaz y el comportamiento headless del EXE y de las fuentes dentro del invitado.
4. Capturar el estado original y aplicar un solo ajuste mediante el motor transaccional.
5. Reiniciar el invitado y exigir una identidad de arranque distinta antes de comprobar persistencia. Esa identidad combina el registro y la fecha del evento Kernel-General 12; no depende solo de la hora de arranque de WMI, que puede variar al sincronizar NTP.
6. Revertir y comparar valores, tipos, claves y configuración nativa capturada con la línea base.
7. Reiniciar de nuevo y comprobar la configuración persistente restaurada. El estado transitorio de ejecución de servicios se registra y se comprueba inmediatamente al revertir, pero no se confunde con su tipo de inicio tras el reinicio.
8. Guardar evidencia en el host antes de restaurar el checkpoint.

La línea base se restaura entre casos y al finalizar, también cuando una prueba falla. Si falla la restauración, se bloquea la continuación y se registra el error. El checkpoint creado se conserva para inspección; no se eliminan checkpoints existentes del usuario. La restauración de la VM descarta todos los cambios hechos desde ese checkpoint, por lo que el invitado debe ser desechable.

## Protección del Windows principal

Run-GuestCase.ps1 verifica fabricante/modelo de VM Hyper-V, UUID esperado, identidad de ejecución y permisos de administrador antes de cargar el motor o crear carpetas. No contiene una opción para saltarse esa guarda. El controlador usa un nombre exacto de VM, fija su ID y comprueba que cada checkpoint le pertenece. Los reinicios se solicitan dentro de la sesión de PowerShell Direct del invitado; no se ejecuta Restart-Computer en el host.

Los parámetros de verificación se validan y las acciones deben coincidir con el contrato y las entradas firmadas del ajuste. Se comprueba que no falte ninguna entrada del journal después del arranque. Un fallo de persistencia no se oculta porque la reversión posterior haya funcionado. Un estado que ya coincidía se registra como NoOp, no como prueba de una modificación real.

## Requisitos para ejecutar

- Host con módulo Hyper-V y Windows PowerShell 5.1 elevados.
- VM Windows 10/11 desechable, iniciada, con integración de PowerShell Direct y un usuario administrador.
- Capacidad de crear/restaurar checkpoints y espacio para conservar uno.
- Copia del proyecto en el host del laboratorio. No se necesitan credenciales de la VM en este chat.

En el host correcto:

~~~powershell
$vmCredential = Get-Credential   # administrador del invitado
.\lab\Run-HyperV.ps1 -VMName 'ISOMETRY-LAB-W11' -Credential $vmCredential -OutputRoot 'D:\LabResults'
~~~

Para elegir casos explícitos, usa CaseIds con identificadores del catálogo. Las opciones High y Danger requieren IncludeHighRisk. Las entradas informativas y la purga de memoria sin reversión persistente están excluidas de la matriz. El adaptador de hipervisor implementado en esta entrega es Hyper-V; otros hipervisores necesitan su propio adaptador y validación de integración.

## Resultados y alcance

summary.json y case-<id>.json guardan ejecución, hashes, fases, identidad de arranque y estados. Las credenciales permanecen en memoria y no se escriben en los informes.

| Resultado | Significado |
|---|---|
| Passed | Las cuatro fases del caso se comprobaron en esa ejecución |
| NoOp | No se observó una modificación de estado |
| Skipped / Unsupported | Falta hardware, un requisito o una captura fiable |
| Failed | Falló una comprobación o ejecución |
| NotRun | No llegó a ejecutarse |
| Blocked | El lote no pudo comenzar o perdió una condición necesaria |

El resumen conserva Execution=HyperV para una ejecución del controlador real y los tests usan FixtureOnly-NoVM. Un aprobado con cobertura parcial se etiqueta PassedWithCoverageLimits. Una VM con GPU virtual no certifica controladores NVIDIA/AMD físicos, USB, MSI ni latencia real. La reversión compara los objetivos declarados/capturados; no es una comparación completa de cada archivo y configuración de Windows. Los cambios concurrentes de Windows pueden producir diferencias que deben investigarse.

Las esperas de fase y arranque tienen límites; el establecimiento de PowerShell Direct también está sujeto al timeout de su proveedor. Un fallo de restauración deja el lote bloqueado y el checkpoint retenido para recuperación manual. El reinicio real y las llamadas del proveedor Hyper-V siguen pendientes de una prueba de integración con una VM disponible.

## Evidencia de esta sesión

- 25 comprobaciones del harness con fixtures: guardas del host, identidad, checkpoint, ambos reinicios lógicos, orden de fases, evidencia antes de restaurar, fallos y clasificación sin falsos aprobados.
- Casos reales en VM: **0**. No se aplicaron optimizaciones ni reinicios al Windows principal.
- Get-HostReadiness.ps1 documenta la falta de invitado controlable sin habilitar características ni instalar programas.

## Referencias

- [Microsoft: PowerShell Direct](https://learn.microsoft.com/en-us/windows-server/virtualization/hyper-v/powershell-direct).
- [Microsoft: checkpoints de Hyper-V](https://learn.microsoft.com/en-us/windows-server/virtualization/hyper-v/checkpoints).
- [Microsoft: Windows Sandbox no está soportado en Home](https://learn.microsoft.com/en-us/windows/security/application-security/application-isolation/windows-sandbox/).
