# Comparar sesiones con ISOMETRY 3.0
Puedes capturar desde Sesión de juego o importar archivos CSV existentes. La captura usa PresentMon 2.6.0 x64, incluido como ejecutable oficial separado en tools/PresentMon y verificado por SHA-256 antes de ejecutarlo. No necesita instalación de un servicio. Conserva esa carpeta junto al EXE.

## Captura integrada
Abre el juego, elige su proceso, declara la escena y los ajustes y selecciona 15–120 segundos. «Capturar referencia» y «Capturar sesión» agregan datos al comparador. Puedes capturar una referencia sin preparar una sesión. Repite al menos tres veces por grupo. Si hay varios swap chains, elige una serie del juego. «Nueva comparación», en Rendimiento, libera las condiciones para otra prueba. Cancelar espera el final del tramo, conserva el CSV y no lo agrega. Los CSV se guardan en Profiles/Captures. Esta integración se ha probado con un capturador sintético; la partida real sigue pendiente.

Para comparar cambios de Windows o prioridad, mantén los mismos gráficos. Cambiar resolución o calidad supone otro compromiso visual y no permite atribuir una diferencia de FPS a la sesión temporal. No se verifica automáticamente que hayas repetido la escena.

## Importar capturas

1. Genera capturas CSV con la herramienta oficial de [PresentMon](https://github.com/GameTechDev/PresentMon). Consulta sus [opciones y columnas](https://github.com/GameTechDev/PresentMon/blob/main/README-ConsoleApplication.md) y la [versión incluida 2.6](https://github.com/GameTechDev/PresentMon/blob/v2.6.0/README-ConsoleApplication.md).
2. Repite la misma escena, resolución, calidad y límite de FPS. Mantén equivalentes energía, temperatura, carga de fondo y calentamiento previo.
3. Completa juego, escena y condiciones declaradas en ISOMETRY. Estos datos se bloquean después de importar; «Nueva comparación» los habilita.
4. Añade al menos tres capturas base y tres posteriores, distintas. Cada grupo admite varias importaciones. Si hay varias series, elige el proceso y swap chain del juego para cada CSV.
5. Compara y exporta el informe. Conserva los CSV originales para revisar los hashes y repetir los cálculos.

## Formatos y límites
Columnas identificadoras: Application, ProcessID y SwapChainAddress. Se acepta MsBetweenPresents, FrameTime o CPUFrameTime en milisegundos. Cada comparación exige la misma columna; no se mezclan aunque sus unidades coincidan.

Límites por importación: 8 archivos. Por CSV: 20 MB, 250000 filas y 64 series. Cada captura seleccionada debe tener al menos 300 intervalos válidos y 10 segundos. Las duraciones comparadas deben mantenerse dentro de una razón de 0,8–1,25 respecto a la primera captura.

El primer intervalo cero, vacío o NA de una serie puede carecer de referencia previa: se omite exclusivamente esa primera fila y se registra BoundaryRowsOmitted. Otros valores inválidos, NaN, infinitos, ceros o intervalos superiores a 60 segundos impiden usar esa serie. No se recortan pausas ni se mezclan procesos o swap chains.

## Fórmulas
- FPS medios de la serie: 1000 × número de intervalos / suma de intervalos en ms.
- 1% bajo: 1000 / media del 1% de intervalos más lentos, redondeando su cantidad hacia arriba.
- p99: percentil por rango más próximo; índice ceil(0,99 × N).
- Agregación entre repeticiones: mediana de cada métrica.

Son tasas e intervalos derivados de la columna de origen. No equivalen a una medición física de latencia de entrada o del monitor. La interpretación de cada columna depende del formato de PresentMon.

## Interpretación
Con menos de tres capturas por grupo, el resultado es exploratorio. Para indicar mejora observada se exige que FPS y 1% bajo aumenten más del 3%, p99 disminuya más del 3% y los rangos de FPS entre repeticiones no se solapen. El empeoramiento usa las condiciones inversas. Los demás casos son mixtos o sin cambio claro.

El 3% es una regla descriptiva del producto, no una prueba estadística de significación. Las condiciones son declaradas por el usuario; la aplicación no verifica que se haya recorrido la misma escena ni que los valores gráficos sean idénticos. El informe mantiene CausalClaim=false y ConditionsSource=UserDeclared. No atribuye el cambio de rendimiento a un ajuste concreto.

Los hashes impiden contar el mismo archivo dos veces. El informe contiene las métricas de cada repetición y la columna usada, sin copiar rutas absolutas, procesos completos ni el CSV original.
