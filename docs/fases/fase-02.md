# Fase 2 — Territorio, mapas y padrón

**Fecha de cierre:** 26/12/2026. **Estado:** cerrada y aprobada. Implementación, regresiones, persistencia, privacidad y cartografía real verificadas en API, portal web y APK corregido en el emulador Android API 37.

**Línea base:** `Dengue360_Alcance_y_Plan_de_Desarrollo.docx`, sección 5.2, RF-T01–T07, RNF-02/03/04/08, TP-03 y TP-13; `AGENTS.md` y prompt maestro. Fase 1 conservada (`fase-01-cerrada`).

## Matriz de alcance y aceptación

| Requisito | Implementación y comprobación | Estado |
|---|---|---|
| RF-T01 | Sectores jerárquicos configurables; editor visual de perímetro, validación de polígonos, pertenencia y solapamientos. Impide desactivar/reducir un sector dejando inmuebles activos fuera. Dos sectores ficticios creados mediante semilla y edición real de perímetro en portal. | Aprobado |
| RF-T02 | Mapa Mercator con teselas configurables, zoom, desplazamiento, agrupación, GPS, centrado, filtros, perímetro y capas padrón/resumen. Atribución visible. Portal y APK corregido con proveedor real: centrado por sector, ficha exacta desde marcador, capa resumen, vuelta al padrón y actualización. El defecto de actualización de filtros en debug fue reproducido y corregido con regresión automatizada y recorrido real. | Aprobado |
| RF-T03 | Registro por ciudadano, trabajador y administrador autorizado; dirección/referencia, coordenadas GPS o manual, tipo y código único. API y APK real: inmueble manual por trabajador e inmueble GPS por ciudadano; mismo registro visible para roles autorizados. | Aprobado |
| RF-T04 | Ficha, pisos y espacios configurables; edición, fecha/actor, conservación lógica e historial. API verificó cambios y versiones; portal mostró dos espacios de diferentes pisos; APK guardó dos pisos y un espacio personalizado. | Aprobado |
| RF-T05 | Coincidencias por distancia/dirección sin datos privados; solicitudes de vínculo mediante código o coincidencia; aprobación/rechazo/revocación y resolución administrativa de duplicados. API real y pruebas de integración comprobaron acceso permitido y denegado. | Aprobado |
| RF-T06 | Padrón con búsqueda, paginación, filtros, ficha, estados activo/inactivo/archivado y cambio de sector controlado. API y pruebas de integración verificaron archivo lógico, conflictos, versiones y conservación de espacios/historial. Las referencias de inspección y campaña se probarán al existir esos módulos en sus fases. | Aprobado en alcance de Fase 2 |
| RF-T07 | Mapa ciudadano limitado a sectores vinculados; vivienda propia exacta, vecinos únicamente mediante consentimiento explícito revocable, marcador sin identificación, agregado registrado/evaluado (prevención llegará en Fase 3). API verifica coordenadas no autorizadas ausentes, acceso directo denegado y revocación. APK mostró únicamente ficha propia y agregado del sector. | Aprobado |
| RNF-02 | Mínimo privilegio, ámbito por sector, consentimiento revocable, retiro al mover inmueble/cambiar responsable, no exposición de identidad ni historial vecino. Pruebas API de accesos directos, listas y mapas. Datos ficticios de QA aislados. | Aprobado en alcance de Fase 2 |
| RNF-03 | Transacciones, restricciones de unicidad/idempotencia, versión de edición, validación de coordenadas/geometrías, archivo lógico, auditoría sin secretos. Pruebas de duplicidad concurrente, edición y geometría inválida. | Aprobado |
| RNF-04 | Interfaz responsive con formularios guiados, etiquetas, leyenda texto/icono, mensajes de carga/error y contingencia. Recorrido Android y web; regresiones de tamaño estrecho y actualización; repetición real con APK corregido aprobada. | Aprobado |
| RNF-08 | Atribución OSM visible, proveedor HTTPS configurable, caché acotada de Android según cabeceras, caché de navegador, vista sin teselas; recursos y licencias descritos abajo. Las teselas se visualizaron en portal y APK corregido; se comprobó ocultación y restauración en Android. | Aprobado |

## Escenarios de aceptación

### TP-03 — Padrón territorial, ubicación y privacidad

- Migración desde Fase 1 a Fase 2 con conservación de registros previos; dos sectores de Ica ficticios y dos inmuebles sembrados, con semilla idempotente. Se dibujó y guardó un perímetro de cuatro vértices desde el portal compilado. Las posiciones son sintéticas y no representan domicilios reales.
- Trabajador registra inmueble manual `INM-60213C66CF7B4933`, dos pisos y espacios Patio QA/Azotea QA. El administrador abrió la ficha exacta desde el padrón y desde el marcador del mapa en el portal conectado al backend real; la ficha mostró las mismas coordenadas y el historial con actor y fecha.
- Ciudadano registra `INM-799FE074F0E94E91` desde el APK real, mediante GPS simulado en el emulador API 37, con dos pisos y un espacio Patio GPS QA. PostgreSQL/API confirmó la misma ubicación y código para los tres roles autorizados. El ciudadano abrió su propia ficha desde el marcador al centrar por GPS; el agregado del sector mostró tres registros y cero evaluados.
- API contra servidor HTTP real: detección de duplicados, solicitud/aprobación/revocación de vínculo, consentimiento revocable, trabajador no accede a otro sector, ciudadano no accede directamente a la ficha de otro propietario. Las pruebas de integración complementan rechazo de vínculo, concurrencia, validación, archivo, límites, cambio de responsable y privacidad.
- Portal: selección de capa resumen sin marcadores particulares y filtro de sector A. El APK debug reveló una aserción de Flutter al actualizar algunas pantallas (`setState` devolvía un `Future`); se corrigió en mapa, vínculos, reintentos del registro/padrón y pantallas de configuración existentes. La regresión automatizada demuestra centrado en un sector distante del centro institucional, cambio de capa y refresco sin excepción. Tras recompilar el portal, se volvió a comprobar la ficha del inmueble GPS creado en Android con las mismas coordenadas, espacio e historial.

- Tras reinicio del backend el 26/12/2026, los tres roles conservaron el registro GPS, coordenadas, dos pisos, espacio e historial; el manual también persistió, el trabajador mantuvo acceso y el ciudadano ajeno recibió HTTP 404. En el portal actualizado, con OSM habilitado, se filtró por el sector A, se centró al zoom 16 y se mostraron sus tres inmuebles; el marcador GPS abrió su ficha exacta.

- En el APK corregido instalado el 26/12/2026, el mapa ciudadano pasó del centro institucional (zoom 15, -14.0460, -75.6760) al sector A (zoom 16, -14.0460, -75.6860). Se renderizaron calles y elementos cartográficos reales y apareció el marcador propio `INM-799FE074F0E94E91`. Al pulsarlo se abrió la ficha correcta: GPS, coordenadas -14.047 y -75.686998, dos pisos y Patio GPS QA. Al volver, el filtro se mantuvo. La capa resumen ocultó el marcador particular; actualizar conservó capa y centro. Volver al padrón restituyó el marcador sin excepción.

**Resultado:** aprobado. Flujos de datos, privacidad, persistencia, filtro, centrado, capas y ficha desde marcador verificados en portal y APK corregido.

### TP-13 — Contingencia de GPS y proveedor

- Permiso de ubicación solicitado solamente al pulsar GPS. En el APK real se denegó; la interfaz informó que GPS no estaba disponible y sostuvo selección manual/coordenadas. Se permitió después y se obtuvo la posición ficticia en Ica. Registro manual comprobado en API y test de formulario Flutter.
- Proveedor desactivado de forma intencional (`MAP_TILES_ENABLED=false`) para simular no disponibilidad: el mapa mostró cuadrícula, perímetros, marcadores, controles y atribución, y fue posible consultar ficha/listado y guardar inmueble. Portal y APK real verificados. No se anuncia modo completamente offline: el backend y PostgreSQL deben estar disponibles para guardar/consultar datos.
- Proveedor configurado por defecto `https://tile.openstreetmap.org/{z}/{x}/{y}.png`; pantalla de cartografía y atribución implementadas. Se comprobó el 26/12/2026 que el portal descarga/renderiza las teselas reales: calles, caminos y toponimia visibles, con perímetros, marcadores y atribución. Los datos e historial se conservaron tras reinicio del backend. El APK actualizado también mostró teselas reales con atribución. Al ocultar la cartografía, mantuvo marcador y controles e informó de la vista de contingencia; al restaurarla recuperó la cartografía, conservando inmueble, sector y centro.

**Resultado:** aprobado. Contingencias de permiso y mapa verificadas en móvil y web; servicio cartográfico real comprobado en ambas interfaces.

## Verificaciones y evidencias

| Comprobación | Resultado |
|---|---|
| PostgreSQL real / Alembic | Migración `d23b6d68853d` aplicada; migración desde esquema anterior y datos conservados; `alembic check` correcto. |
| API | 15 pruebas pytest (7 regresiones de Fase 1 + 8 nuevas), Ruff sin incidencias. |
| Flutter | 10 pruebas aprobadas (5 regresiones de Fase 1 + 5 de territorio, incluida regresión del centrado). Analizador Dart sin incidencias. |
| Portal web | Build release compilado y recorrido real con Uvicorn local y PostgreSQL QA. Recompilación tras corrección exitosa, portal actualizado consultó la ficha GPS de Android correctamente. |
| Android | APK inicial y corregido compilados, ZIP/CRC y firma v2 válidos; ambos instalados y ejecutados en emulador API 37. ADB recuperado tras reiniciar emulador; recorrido final del APK corregido superado con proveedor habilitado, datos persistentes, filtro, centrado, ficha, capas, actualización y contingencia. |
| TP-03 por HTTP | Registro manual, validación, aislamiento, vínculo y consentimiento, aprobado. |
| TP-13 | Contingencia de GPS/mapa comprobada en móvil y web; proveedor real comprobado en portal y APK corregido. |

**Evidencias locales:** `docs/evidence/local/fase-02/` (excluidas de Git). Solo datos ficticios; se utilizó esquema QA aislado, separado de los registros locales ordinarios. No se versionan credenciales, capturas privadas, bases ni APK.

| Archivos | Contenido |
|---|---|
| `01-web-admin.png`–`06-web-poligono-dibujado.png` | Portal, sectores, perímetro, padrón, alta y editor de polígono. |
| `10-android-ciudadano-inicio.png`–`18-android-gps-ficha.png` | Ciudadano, registro, permiso denegado, GPS, espacios, guardado y ficha. |
| `19-android-mapa-ciudadano.png`–`24-android-sector-centro-verificacion.png` | Mapa comunitario sin proveedor, filtro y ficha desde marcador GPS. La prueba de centrado detectó el defecto de actualización corregido posteriormente. |
| `tp-03-api-http.txt` | Escenario de aceptación sobre servidor local y datos sintéticos. |
| `25-final-persistencia-apk.txt` | Persistencia de ambos inmuebles y permisos tras reinicio, integridad/firma APK corregido y verificación visual del proveedor real en portal. |
| `26-android-final-inicio.png`-`32-android-final-cartografia-restaurada.png` | APK corregido instalado: sesión ciudadana, mapa inicial, sector centrado con cartografía real, ficha desde marcador, capa resumen, contingencia y restauración. |
| `33-final-android.txt` | Resultado del recorrido de aceptación del APK corregido y verificación visual de teselas reales. |

APK inicial verificado (anterior a la última corrección): `frontend/build/app/outputs/flutter-apk/app-debug.apk`, compilado el 25/12/2026 19:42:55, 182 320 128 bytes, SHA-256 `288B228AB340E11166BF75F236AEE7E28B55C3E2C7017A9CFB77A2DAAD3C335C`. ID `pe.dengue360.dengue360`; versión 0.1.0+1; min SDK 24, target 36; arm64-v8a, armeabi-v7a, x86_64. **APK corregido:** compilado el 26/12/2026 10:58:09, 182 319 985 bytes, SHA-256 `AFC08B3CBBBF32992B52B7D694956A4CF54B0C41CF6A4C422382D31730DBDA51`. ZIP/CRC correcto, firma v2 válida (un firmante); ID, versión, SDK, ABIs y permisos GPS sin cambios. No es aún la distribución final release.

## Decisiones, recursos y licencias

1. Mapa ligero original con proyección Web Mercator y GeoJSON, sin servicio de geocodificación requerido; se evita incorporar SDK cartográfico pesado. La API valida límites/contención y conserva la autoridad sobre los permisos. Se permite dirección/referencia manual.
2. Se usa cartografía de OpenStreetMap con atribución visible `© OpenStreetMap contributors`, [información de licencia](https://www.openstreetmap.org/copyright) y [política de teselas](https://operations.osmfoundation.org/policies/tiles/). La cartografía de fondo no integra el padrón privado. Se solicitan únicamente teselas visibles, sin descarga masiva ni precarga; caché de navegador y Android acotada con expiración/ETag. El proveedor es un servicio público externo, no garantiza disponibilidad; para un uso institucional se debe dimensionar/seleccionar un proveedor adecuado respetando su política. El sistema puede operar territorialmente cuando no se cargan las teselas, con conexión al backend.
3. La URL del proveedor se configura mediante `MAP_TILE_URL` y se habilita/deshabilita con `MAP_TILES_ENABLED`. El mapa no envía nombres, identificadores, direcciones, datos sanitarios ni credenciales al proveedor. Las solicitudes de teselas sí indican la región geográfica visualizada. GPS nativo solo en primer plano; no rastreo continuo. Los datos de otras viviendas se reservan, con marcadores de ubicación voluntarios sin datos privados.
4. Los recursos de interfaz mantienen Roboto y su licencia local `frontend/assets/fonts/roboto_license.txt`, e iconos de Material incluidos por Flutter. Sin fotografías de domicilios ni elementos gráficos de terceros añadidos en esta fase. Dependencias declaradas en `pubspec.yaml`, lockfile y requisitos Python.
5. Mejora de integridad: revocación de consentimientos al mover/cambiar responsable y control explícito de versiones en operaciones críticas. Mejora de calidad detectada durante pruebas reales: callbacks de actualización síncronos y regresión automatizada de filtros y capa.
6. El padrón muestra cero evaluados en Fase 2, no califica seguridad sanitaria ni cobertura total del territorio. Inventario de agua, inspecciones, casos de dengue y campañas se implementarán y probarán en sus fases previstas. No se ha desplegado ni usado información sanitaria real.

## Puerta de calidad

- [x] Dos sectores ficticios, perímetro dibujado y migración comprobada.
- [x] Alta manual y GPS, dos pisos/espacios, fichas e historial con actor y fecha.
- [x] Duplicidad, vínculo, validación territorial y privacidad comprobados.
- [x] Mapa abre ficha correcta, atribución visible; filtro y capa probados en portal y Android.
- [x] Contingencia de GPS y cartografía comprobada.
- [x] Corrección de actualización de filtros reproducida y probada automáticamente; regresión completa repetida: 25 pruebas, Ruff, analizador Dart y Alembic correctos. Portal final recompilado y verificado.
- [x] Persistencia tras reinicio y cartografía real de OSM en portal web.
- [x] Repetir verificación real del APK actualizado con proveedor habilitado: filtro, centrado, ficha, capa resumen, refresco, contingencia y restauración aprobados.
- [x] Cierre oficial y etiqueta `fase-02-cerrada` una vez superado lo anterior.

**Conclusión:** Fase 2 cerrada y aprobada. Todos los criterios obligatorios de su alcance superados, 25 pruebas automatizadas correctas, recorridos de aceptación de API, web y Android correctos, sin bloqueos pendientes. La Fase 3 (prevención e inventario de puntos de agua) queda habilitada, sin iniciarse en este cierre. El APK comprobado es debug de desarrollo; la distribución final y el despliegue pertenecen a fases posteriores.
