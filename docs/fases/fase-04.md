# Fase 4 — Inspecciones de campo y correcciones

**Estado:** CERRADA Y APROBADA (26/12/2026). Base: `fase-03-cerrada` / `a11f143`. Se revisaron AGENTS, prompt maestro y alcance (3.4, 4.1–4.4, 5.4 y TP-05).

## Diseño y plan

- RF-I01: lista y mapa de visitas asignadas, indicadores de carga, revisiones vencidas por ámbito, reprogramación y reasignación administrativa. No se adelanta el módulo de campañas (Fase 6).
- RF-I02/I03: visita independiente del inventario; observaciones inmutables conservan versión previa declarada, versión observada y responsable. Corrección/alta se realiza en la misma transacción que el resultado. Verificación vigente solo para versión observada en visita realizada/parcial; nuevas ediciones la dejan pendiente, sin borrar el historial. No se certifica ausencia de dengue ni se cambia automáticamente una autoevaluación.
- RF-I04: estados programada / en curso / realizada / parcial / cerrada / deshabitada / ingreso no autorizado / reprogramada. Una visita completa exige confirmar espacios y versiones actuales de puntos activos; una visita no accesible no puede contener resultados de inspección. La reprogramación crea una visita sucesora, sin reemplazar la anterior. Fecha y actor del servidor; fecha de agenda institucional configurable.
- RF-I05: seguimiento por hallazgo, recomendación, responsable hogar/trabajador, plazo, evidencia, estados pendiente/realizado/verificado/reabierto; asignación y visita posterior opcional. Cada transición guarda motivo/actor/fecha.
- RF-I06: historial de visitas y seguimiento por ámbito, fecha de agenda, sector, vivienda, estado y trabajador (administración). Cuentas ciudadanas solo sus hogares; trabajadores solo sus propias visitas/tareas y sectores autorizados. Actividad por actor en eventos; mapa comunitario no muestra visitas de vecinos.
- RNF-01/02/03/04: permisos de API, fotos sanitizadas, transacciones, idempotencia y versiones, pruebas de concurrencia, estados de error y navegación accesible. Se reutiliza FastAPI, SQLAlchemy, Flutter, almacenamiento de evidencias y widgets ya existentes. Entidades nuevas `Inspection`, `InspectionResult`, `FollowUp`, `InspectionEvent`; servicios y esquemas específicos, rutas y pantallas por módulo; cambios acotados en prevención, territorio y navegación.

Riesgos: acceso cruzado entre trabajadores del mismo sector, cambio posterior de punto, visita no accesible contada como realizada, doble envío, duplicidad de reprogramación, pérdida de evidencia. Se prueban explícitamente; conservar la base QA aislada, sin tocar tablas ordinarias. No cerrar hasta superar TP-05, regresiones, compilaciones y recorridos Android/web.

## Implementación y comprobaciones efectuadas

| Requisito | Implementación disponible | Evidencia automatizada |
|---|---|---|
| RF-I01 | Panel y capa territorial de visitas; asignación/reasignación con trabajador vigente en sector. | Filtros, reasignación y actualización de mapa y carga de trabajador; acceso cruzado rechazado. |
| RF-I02 | Ficha de visita, inicio, verificación sin cambios, alta/corrección en transacción, nota y foto. | Prueba de recorrido completo con inventario de dos espacios, nuevo punto, corrección, evidencia y cierre. |
| RF-I03 | Proyección independiente de verificación, conserva versión y estado previo/observado. | Verificación solo tras cierre parcial/realizado y caducidad al editar; historial preservado. |
| RF-I04 | Ocho estados de agenda y visita, validación de espacios/versiones, sucesora ante reprogramación. | Vivienda cerrada no altera puntos ni aumenta completadas; fecha obligatoria en parcial, reintento sin duplicar. |
| RF-I05 | Hallazgos/acciones pendientes, responsable, fecha límite, corrección, reapertura/verificación, reasignación y visita posterior. | Transiciones válidas e inválidas por rol; cronología y fotos; seguimiento con sucesora. |
| RF-I06 | Listado filtrable por inmueble, sector, fechas, estado, trabajador; historial, actor y fechas. | Búsqueda por código, rango de fecha, acceso de hogar, administrador y trabajador asignado. |
| RNF-01–04 | Autorización de servidor, transacción/versiones, idempotencia, fotos reencodificadas, formularios y estados de error. | Pruebas de permisos, versiones, concurrencia, reversión atómica, repetición y evidencia restringida. |

### Verificación técnica al 26/12/2026

- Backend: `pytest -q`, **24/24 aprobadas** (21 regresiones previas + 3 recorridos amplios de Fase 4). Se usaron esquemas PostgreSQL desechables separados; no datos reales.
- Migración Alembic `e81123b46393` aplicada al esquema QA aislado (4 inmuebles, 3 puntos, 6 revisiones de punto, 5 revisiones de hogar conservadas). Las 4 tablas nuevas comenzaron vacías. `alembic check`: sin operaciones nuevas. Ruff de backend completo: sin incidencias, incluyendo orden de imports de migraciones.
- Flutter: `dart analyze --fatal-infos` sin incidencias, confirmado nuevamente al cierre. 17 pruebas (14 anteriores, reintento, estados y actualización inmediata de ficha); el usuario ejecutó `flutter test` y confirmó que todas pasan en la última versión. Las compilaciones finales Web y APK se generaron y se instalaron/verificaron localmente.
- Se reutiliza la pantalla de punto, selector de evidencia y componentes UI de fases existentes; el backend es la autoridad. La búsqueda admite código o dirección, y la lista de acciones administrativas incluye eventos del trabajador aunque la visita haya cambiado de asignación.
- **Mejora de integridad:** no es posible cerrar como realizada una visita sin confirmar todos los espacios activos y las versiones actuales de los puntos. Si no hubo acceso no se permite registrar observaciones ni hallazgos. Una visita sucesora deja intacto el resultado anterior. Se muestra la fecha y el creador de cada visita, además de los actores de inicio/cierre.
- **Mejora de privacidad:** la capa de visitas se limita a personal autorizado, sin divulgar inspecciones de otros domicilios a ciudadanos. Cada hogar tiene acceso a sus propias visitas, estados, seguimientos, historial y avisos. No se incorpora diagnóstico ni indicación de tratamiento.

## TP-05: recorrido de aceptación y evidencia

Base de datos aislada `d360_phase2_…`, exclusivamente registros ficticios. Capturas y contraste de API conservados localmente en `docs/evidence/local/fase-04/` (excluidos de Git). No se alteraron tablas ordinarias, ni se desplegó la aplicación.

| Escenario | Resultado y evidencia |
|---|---|
| Administrador programa visita en portal web con código, trabajador y agenda; nueva compilación web también permite programar una segunda visita. | Aprobado. `02-web-programar.png`, `03-web-visita-programada.png`, `07-web-visita-secundaria.png`. |
| Reasignación administrativa, control de permisos en el mismo sector y cambio de carga de trabajador. | Aprobado por API real y pruebas de integración. Se asignó al trabajador alterno y reasignó al original, comprobando 404 para la cuenta no asignada y los eventos de asignación/reasignación. El portal abrió el formulario y mostró ambos trabajadores; la ejecución adicional automatizada del guardado web fue interrumpida por el control de seguridad al detectarse una conexión externa de telemetría no autorizada. No se autorizó dicha conexión ni se volvió a intentar. El guardado de asignación en web sí se comprobó en dos visitas, y las operaciones de reasignación por API utilizan el mismo servicio probado. |
| Trabajador inicia visita, verifica tanque, corrige maceta, registra depósito nuevo con foto y añade hallazgo. | Aprobado en Android. `04-android-visita-programada.png`–`14-android-hallazgo-creado.png`; observaciones preservan versión declarada y resultado observado. |
| Cierre realizado, confirmación de ambos espacios y todos los puntos; historial con actor/fecha. | Aprobado en Android. `15-android-cierre-espacios.png`–`17-android-historial-visita.png`. Tres resultados, dos espacios. |
| Vivienda cerrada, reprogramación, mapa de visitas y carga del trabajador. | Aprobado en Android y API. `18-android-vivienda-cerrada.png`–`20-android-leyenda-visitas.png`; la visita cerrada conserva sus estados y genera sucesora el 28/12/2026, sin incrementar realizadas. |
| Ciudadano ve inventario, verificación, historial y foto del trabajador; corrige un punto previamente verificado. | Aprobado en Android. `21-android-ciudadano-inventario.png`–`26-android-ciudadano-visita.png`. Nueva versión protegida queda pendiente de verificar; estado previo de riesgo y evidencia se conservan. JPEG 480×360 sin EXIF. |
| Hallazgo, corrección por hogar, reapertura, segunda corrección, cierre verificado y visita posterior. | Aprobado. Primera corrección, reapertura y cierre por Android; segunda corrección por API con cuenta ciudadana. `27-android-ciudadano-seguimiento.png`–`32-android-historial-seguimiento.png`. Cinco eventos ordenados y nueva visita el 29/12/2026. Verificar una corrección no modifica la vigencia de observación del punto por sí sola. |
| Panel, filtro de historial, ficha administrativa y datos compartidos. | Aprobado. `33-android-panel-final.png`, `34-android-admin-indicadores.png`, `36-android-admin-filtro-realizadas.png`, `37-android-admin-visita-realizada.png`. Filtro por estado en Android; código/dirección, fecha, sector y trabajador probados por API/integración. |
| Contraste final de tres roles, acceso no autorizado y evidencia. | Aprobado, `35-tp05-final-api.json`: 1 realizada, 1 cerrada, 2 programadas, 0 en curso, 1 seguimiento verificado; hogar ve sus 3 puntos y actor, visitante vecino y trabajador no asignado reciben 404, capa de inspecciones del ciudadano 403. |

### Incidencias y correcciones durante la aceptación

- La ampliación del menú dejó el elemento de prueba Catálogos parcialmente fuera de la pantalla estrecha. Se corrigió la prueba para desplazar el elemento y exigir un toque real; no se eliminaron aserciones.
- La respuesta simulada del panel de trabajador no incluía la estructura nueva de inspecciones. Se completó el contrato en el fixture y se añadió la aserción de indicadores. El usuario confirmó 16/16 pruebas.
- La prueba real Android mostró que, tras guardar, la ficha no se actualizaba inmediatamente a pesar de persistir el cambio. El log confirmó que un callback de `setState` retornaba un Future. Se corrigieron todos los callbacks afectados (visita, seguimiento, historial, reintento de filtros), añadida una prueba de regresión de inicio y actualización, y recompilados los dos artefactos. Confirmación del usuario: todas las 17 pruebas pasan. Recorrido posterior demostró actualización automática tras corregir, agregar, cerrar, reabrir y verificar; el proceso Flutter final no registró excepciones sin manejar ni desbordamientos.
- El servidor de archivos web inicialmente servía una ruta incorrecta y devolvía 404; corregido al usar la ruta absoluta en el comando. El backend y portal responden HTTP 200. En el entorno aislado no se permitió la telemetría externa detectada durante la prueba adicional de reasignación; se completaron los criterios independientes mediante API y Android, tal como se detalla arriba.

### Artefactos comprobados

- APK de aceptación `frontend/build/app/outputs/flutter-apk/app-debug.apk`, 26/12/2026 18:47:29: 182 435 711 bytes, SHA-256 `33f10730cee1c6db68b126c0d79d53e17dd5a15c8ee31425a359b08366d73548`. ZIP completo, CRC correcto, firma v2 válida, un firmante, tres ABI (arm64-v8a, armeabi-v7a, x86_64). Instalado en `emulator-5554`.
- Web release `frontend/build/web/`, 26/12/2026 18:46:46, `main.dart.js`: 3 120 380 bytes. Compilaciones para aceptación local, no distribución ni despliegue.
- Reejecución de backend: 24/24 en 7.48 s; Ruff sin errores, Dart sin incidencias. 41 pruebas automatizadas aprobadas en total (24 backend, 17 Flutter según confirmación del usuario). No hubo cambios de código de aplicación después de los artefactos finales.

## Puerta de calidad

- [x] Revisar AGENTS, alcance, prompt maestro, acta Fase 3 y dependencias.
- [x] Implementar módulos, migración, interfaces y navegación por rol.
- [x] Regresión de API/PostgreSQL, permisos, concurrencia, rollback y análisis estático.
- [x] Flutter test y compilaciones APK/web de código final; regresión específica de actualización.
- [x] TP-05: circuito en Android y asignación desde portal, evidencia, seguimiento, vivienda cerrada, reprogramación y permisos.
- [x] Revisar pantallas, persistencia, conteos, protección y evidencia final; preparar commit y etiqueta `fase-04-cerrada`.

**Conclusión:** Fase 4 cerrada y aprobada, con RF-I01–I06, RNF aplicables y puerta de calidad cumplidos. Se corrigieron los defectos detectados antes de cerrar. La última comprobación del filtro y contraste de API confirma la integridad de los datos. No quedan bloqueos obligatorios; la prueba adicional de guardado de reasignación web no se completó por el bloqueo de telemetría explicado, y la operación fue probada por API e integración. Fase 5 (casos de dengue y privacidad territorial) habilitada, aún no iniciada; campañas corresponden a Fase 6.

## Corrección transversal posterior a fase 7 — 28/12/2026

Durante la aceptación del usuario previa a fase 8 se detectó que una inspección realizada, aun con todos los espacios y versiones actuales observados, no renovaba la revisión preventiva. Los puntos aparecían verificados pero la ficha y los indicadores podían permanecer pendientes o en cero. Se corrige RF-I02/I03/I04 y la conexión con prevención e indicadores: en la misma transacción del cierre completo se registra una nueva revisión preventiva con el trabajador, la fecha efectiva de cierre y la revisión de inventario actual; los eventos de auditoría vinculan el ID de la visita y de la revisión. No se reemplaza la declaración anterior ni se altera el estado de ningún punto por cerrar la visita. Se mantienen las restricciones de permisos, caducidad, versiones, estados de riesgo/no evaluado y la independencia de las visitas parciales o sin acceso. No hay migración ni modificación retroactiva de los registros de QA.

Verificación: `tests/test_inspection_review.py` agrega siete escenarios PostgreSQL (incluyendo concurrencia, repetición idempotente, rollback, tres resultados no completos, riesgo real, punto pendiente y ausencia de puntos). La regresión completa pasó 39/39 y Ruff sin incidencias. El cambio es exclusivamente del backend; las interfaces y artefactos existentes consumen los mismos contratos. Se requiere reiniciar el servidor QA para probar la corrección en el entorno del usuario; no se ha iniciado fase 8.
