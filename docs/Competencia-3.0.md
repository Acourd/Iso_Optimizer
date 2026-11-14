# Patrón de la competencia y dirección de producto
Inspección de documentación y páginas oficiales: 28 de octubre de 2026. No se ejecutaron los productos competidores ni se comparó su rendimiento.

| Referencia | Patrón publicado | Respuesta en ISOMETRY 3.0 | Brecha que sigue abierta |
| --- | --- | --- | --- |
| [Razer Cortex](https://www.razer.com/cortex) | Launcher y ajustes visuales para juegos compatibles mediante Booster Prime. | Biblioteca Steam/Epic/local; preparación y apertura desde la ficha del juego; adaptadores iniciales. | Más tiendas, gestión completa de biblioteca y catálogo amplio de juegos validado. |
| [Hone](https://hone.gg/) | Agrupa ajustes de Windows y juegos, gestiona carga de fondo y ofrece recuperación de cambios compatibles. | Objetivos diferenciados, recomendaciones según lecturas, sesión temporal y ajustes gráficos revisables. | Más recomendaciones y pruebas por combinación de juego, hardware y versión. |
| [Process Lasso](https://bitsum.com/bhp/) | Modo de rendimiento y perfiles de energía asociados a aplicaciones. | Cambio temporal opcional de energía y prioridades de aplicaciones seleccionadas, con recuperación. | No se implementan sus algoritmos adaptativos, afinidades ni CPU Sets; no se afirma equivalencia. |
| [WinUtil](https://winutil.christitus.com/) | Panel de ajustes, instalación de aplicaciones y reparación de Windows. | Catálogo, perfiles, red, mantenimiento, historial y vista previa. | No incluye gestión de paquetes ni administración completa de actualizaciones de Windows. |

La inferencia de diseño es un recorrido común: elegir contexto, preparar recursos, jugar, comprobar el resultado y recuperar el estado. La versión anterior concentraba casi toda la experiencia en seleccionar ajustes. La 3.0 implementa las primeras piezas del recorrido completo.

El objetivo de ir más allá es convertir cada recomendación en una hipótesis comprobable en el propio equipo. ISOMETRY incorpora captura e importación, condiciones declaradas, repeticiones y métricas de tiempos de cuadro. Eso permite rechazar una comparación insuficiente; no demuestra superioridad frente a competidores ni atribuye una mejora a un ajuste específico.

## Orden de las siguientes inversiones
1. Validar una partida completa en equipos reales: apertura, preparación, captura, cierre y recuperación; registrar errores y coste del capturador.
2. Ampliar adaptadores únicamente después de comprobar lectura, aplicación, arranque y restauración en la versión concreta del juego.
3. Añadir historial visual por juego: métricas por sesión, cambios presentes, tendencias y acceso a recuperación.
4. Incorporar GPU, temperatura y uso de CPU durante la prueba para distinguir carga, variación térmica y límites del equipo.
5. Publicar instalador y actualizaciones firmadas, con recuperación ante actualización fallida.

No se copian cifras de marketing ni se presenta como resultado propio el número de títulos que anuncia un competidor. El criterio de avance es que un usuario pueda completar y repetir el flujo con su juego. [Alcance implementado y verificación](Producto-3.0.md).
