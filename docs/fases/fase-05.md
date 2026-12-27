# Fase 5 — Casos de dengue y privacidad territorial

**Estado: cerrada y aprobada oficialmente.**
Fecha: 27/12/2026. Base: etiqueta `fase-04-cerrada`. Revisión Alembic: `56eb802dc0ed`.

## Diseño y control de cambios

Se revisaron AGENTS.md, alcance v1.0, prompt maestro y actas anteriores. Cobertura objetivo RF-D01–D07, RNF-01–04; TP-06 y TP-07. Se conservan las fases previas y las campañas pertenecen a Fase 6.

- Nuevas entidades CaseReport y CaseEvent con cantidades, fuente, declaración, responsable, fechas, estado y versión, seguimiento separado y eventos restringidos. Sin nombres de pacientes, DNI ni imágenes clínicas. Los reportes no diagnostican. FK para visita y acción preventiva; restricciones de cantidades/estado; revisión transaccional y UUID por actor para reintento. El mismo día/vivienda puede corresponder a personas distintas; se advierte y exige confirmar, no se fusiona automáticamente.
- Permisos separados: `case_access` para operar/detalle; `case_verify` explícito y dependiente de acceso. No se concede por rol. Cambio de permiso revoca sesiones. El backend controla casa vinculada o ámbito territorial, no solo menú. La corrección de cantidades validadas exige permiso de verificación y devuelve el reporte a revisión.
- Privacidad: capa de casos independiente. Los perfiles comunitarios (ciudadano, administrador sin habilitación) reciben solo sector/perímetro y un intervalo de cinco personas reportadas en trimestre calendario en curso cuando se cumple el umbral configurable >=5 viviendas distintas. Nunca identificadores, coordenadas de domicilios, verificados/pendientes complementarios, filtros temporales o exportación comunitaria. Por debajo, una respuesta idéntica de información insuficiente. Trabajador sin permiso: 403. Personal autorizado: detalle y mapa exacto de su alcance. Las cifras por intervalos son una medida conservadora adicional de diseño para RF-D06/07, aprobada en el marco de mejoras de privacidad; no garantizan anonimato ante conocimiento externo o cambios históricos. Revisar antes de datos reales. Se utiliza sector actual del inmueble para consultas territoriales y fecha comunicada para el período; cierre no equivale a recuperación.
- Seguimiento: asignación a trabajador activo con acceso y sector, plazo, vínculo opcional con visita y/o acción de la misma vivienda; cierre/reapertura no cambian los totales. Las visitas y puntos no muestran datos de casos. La auditoría general no registra cantidades, diagnósticos, notas ni ID de vivienda con reportes.
- Exportación: CSV agregado autorizado (copiable desde UI), sin filas domiciliarias. Auditoría del acto de exportación sin datos sanitarios; PDF/XLSX quedan en Fase 7.
- Interfaz: registro guiado, validación de cantidad, declaración y aviso, campo mínimo, aviso de duplicado, listado filtrado/historial/acciones, resumen, mapa y acceso desde Mi vivienda. Administrador con permiso puede gestionar; trabajador autorizado ve su territorio. Refresco cada 30 segundos en vistas de casos y manual. La aplicación no activa fumigaciones automáticamente.

## Matriz de aceptación definitiva

| ID | Implementación y verificación | Estado |
|---|---|---|
| RF-D01 | Autorreporte 1 y varios; declaración y privacidad requeridas; rechaza cantidad 0, booleano, DNI adicional, fecha futura. UI con formulario. | Aprobado (API, pruebas Flutter y aceptación de UI) |
| RF-D02 | Alta de personal autorizado y asignación; trabajador sin permiso y ciudadano ajeno rechazados. | Aprobado (API, pruebas Flutter y aceptación de UI) |
| RF-D03 | Reportado, revisión, corrección con motivo, verificación parcial/total, descarte e historial; cierre separado. | Aprobado (API, pruebas Flutter y aceptación de UI) |
| RF-D04 | Permiso de verificación independiente, cantidad <= declarada, fuente, fecha y responsable. | Aprobado (API, pruebas Flutter y aceptación de UI) |
| RF-D05 | Repetición idéntica, concurrencia, aviso de posible duplicado, asociación a visita; seguimiento con responsable/plazo. | Aprobado (API, pruebas Flutter y aceptación de UI) |
| RF-D06 | Ciudadano sin marcadores; umbral por viviendas distintas; intervalo por sector; trabajador sin permiso rechazado incluso vía mapa/exportación. | Aprobado (API, pruebas Flutter y aceptación de UI) |
| RF-D07 | Totales de vigentes/verificados/pendientes y viviendas; descarte/corrección; CSV restringido; mapa y mensajes generales. | Aprobado (API, pruebas Flutter y aceptación de UI) |
| RNF-01/02 | Aislamiento por rol, autorización y territorio; sin datos reales; sin ID de casos en mapa ciudadano. | Aprobado (API, pruebas Flutter y aceptación de UI) |
| RNF-03 | Migración desde fase 4, versión optimista, idempotencia concurrente, restricciones SQL, reintento. | Backend aprobado |
| RNF-04 | Formularios guiados, estados y errores; pruebas de componentes y recorrido. | Aprobado (análisis estático, pruebas, artefactos y UI) |

## Evidencia y pruebas ejecutadas

- PostgreSQL: `pytest -q` **27/27 aprobadas** (24 previas y 3 pruebas de escenarios de casos). Incluye concurrencia, permiso, revocación, aislamiento, conteos, comprobación de agregación por debajo/encima del umbral, exportación restringida, fecha futura, rechazo de permiso incompatible y mapa ordinario sin datos del módulo. Ruff sin errores.
- Migración reproducida en esquema desechable desde la revisión de fase 4 con usuario preexistente: verificación desactivada por defecto; downgrade/upgrade y `alembic check` sin diferencias. También aplicada en QA local aislado, revisión anterior e81123b46393 y nueva 56eb802dc0ed; se conservan cuatro viviendas; todos los cinco usuarios sintéticos mantienen permiso de consulta y verificación desactivado hasta habilitación explícita.
- Flutter: analizador Dart sin incidencias. Se agregaron 3 pruebas de widgets (formulario/reintento, vista sin permiso y controles de verificación). La ejecución directa de Flutter quedó esperando sin salida en el entorno del agente; se solicitó al usuario test y builds APK/web. El usuario confirmó que todos los tests Flutter pasaron y compiló ambos artefactos. Son 20 pruebas de widgets previstas (17 previas y 3 nuevas); no se reproduce una salida de test no suministrada.
- Portal y backend local de fase 5 confirmados HTTP 200; /health responde conectado y OpenAPI incluye rutas de casos.

## Aceptación local: artefactos y recorrido

- APK debug: `frontend/build/app/outputs/flutter-apk/app-debug.apk`, 27/12/2026 03:55:48, 182 476 023 bytes, SHA-256 `5f3b086233276621dd4d6f3eb5e9f8c1dbb77316659e08cf3059a2a3148906a3`. CRC ZIP correcto, ABI arm64-v8a/armeabi-v7a/x86_64, firma APK v2 válida, un firmante, instalación y arranque real en emulador API 37. Se requirió reabrir el emulador tras una desconexión. Release firmado para distribución corresponde a fase 8.
- Web release: `frontend/build/web/main.dart.js`, 27/12/2026 03:54:10, 3 155 362 bytes, SHA-256 `5ac4e04e50d81a8d20de582d3e5a24ad92cea4f069132ccb5638a7a116273a9a`. Contiene rutas/acciones nuevas; portal servido en localhost:8080.
- Portal: inicio con admin sin permiso y panorama suprimido, edición de ambos permisos, habilitación del trabajador de consulta (sin verificación) y admin con verificación simulada; la sesión del admin se revocó al modificar sus permisos. Acceso posterior correcto, resumen autorizado y formulario de registro abierto. Capturas 01–06. La prueba automatizada adicional de guardado web fue bloqueada por control de seguridad por posible telemetría externa; no se eludió el control.
- Android ciudadano: login, navegación, vista comunitaria por debajo del umbral, formulario de reporte con declaraciones, guardado de un reporte de cantidad 1 confirmado por HTTP y advertencia de duplicado en segunda solicitud sin guardar. Capturas 07, 08, 11, 12. La automatización adicional fue detenida por el mismo tipo de control; no se eludió. Se completaron los escenarios independientes por API local, con datos exclusivamente sintéticos.
- HTTP real QA: autorreporte de tres personas tras confirmación de coincidencia; reenvío devuelve mismo ID; revisión, verificación parcial, cantidad superior rechazada, corrección a dos y verificación total; descarte del otro reporte y conservación de historial (ocho eventos); vínculo a visita y acción preventiva previas, asignación a trabajador y cierre/reapertura sin alterar total. Una vivienda con dos casos verificados; bajo umbral no publica cifra. Alta de personal en Sector A y rechazo del acceso fuera de ámbito. Cinco viviendas distintas en A, 13 reportados vigentes, 2 verificados, 11 pendientes; ciudadano ve banda 10–14 y cero marcadores (sin campos domiciliarios). Trabajador autorizado ve cinco marcadores del ámbito; vecino ajeno recibe 404; trabajador sin permiso recibe 403; ciudadano no exporta ni filtra fechas. CSV agregado del autorizado sin códigos de inmuebles. Evidencias locales `tp06-07-http-summary.json`, `tp06-07-extended.json`.
- Regresión HTTP comparada con la evidencia de Fase 4: estados y verificaciones de los tres puntos originales, conteos de visitas y seguimientos coinciden; la capa ordinaria de inmuebles no expone casos y la auditoría general de exportación no contiene antes/después/motivo sanitarios. Reejecución completa de backend 27/27 en 8.55 s, Ruff sin errores.
- Aceptación manual complementaria confirmada expresamente por el usuario el 27/12/2026: (1) revisión y verificación parcial de un reporte desde el portal; (2) consulta y mapa de casos por trabajador autorizado sin permiso de verificación sanitaria; (3) vista comunitaria en intervalos sin marcadores domiciliarios e historial propio del ciudadano. Los tres recorridos funcionaron correctamente según su confirmación. No se repitió la automatización bloqueada por telemetría.
- Contraste de cierre en PostgreSQL QA, transacción de solo lectura: revisión Alembic `56eb802dc0ed`, reporte sintético del Sector B persistido con estado `partial`, 2 declarados, 1 verificado, 1 pendiente y verificador asignado; eventos `created`, `review` y `verify` con rol administrador. El servidor HTTP local no estaba activo al momento de este contraste; no fue necesario reiniciarlo para comprobar la persistencia. Ningún reporte o vivienda es real. La evidencia manual de Android corresponde a la confirmación del usuario, no a una nueva captura automatizada.

## Puerta de calidad

- [x] Revisar alcance, AGENTS, prompt maestro y dependencias.
- [x] Implementar modelos, migración, API, UI y permisos; revisión inicial de código.
- [x] Regresión backend, PostgreSQL, pruebas TP-06/TP-07 por API interna, migración.
- [x] Pruebas Flutter (confirmación del usuario) y compilación de los dos artefactos actualizados; verificación de web y APK.
- [x] Recorrido real Android/web: TP-06 y TP-07 aprobados por API y aceptación manual complementaria de gestión y mapa confirmada por el usuario.
- [x] Evidencias finales, revisión de UI, matriz definitiva y cierre documentado; etiqueta Git `fase-05-cerrada`.

**Decisión de cierre:** aprobada la Fase 5, sin bloqueos graves ni requisitos obligatorios pendientes. Fase 6 habilitada para cuando el usuario solicite iniciarla. No se modificaron fuentes ni artefactos durante el cierre.
