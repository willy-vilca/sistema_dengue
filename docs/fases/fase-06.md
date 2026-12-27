# Fase 6 — Campañas de fumigación

Fecha: 27/12/2026. Estado: **implementación, pruebas backend, Flutter, builds y aceptación HTTP aprobadas; pendiente recorrido visual complementario Android/web y cierre oficial**.

## Alcance y decisiones

Se revisaron AGENTS.md, el documento de alcance completo, las 8 fases, TP-08 y el prompt maestro antes de desarrollar. Se conservó la arquitectura FastAPI/PostgreSQL y Flutter Android/web, sin dependencias nuevas.

- Campaña, sectores, rondas, padrón objetivo, tarea única por vivienda/ronda, asociación trabajador-tarea y eventos inmutables. La ubicación y sector del objetivo se congelan al seleccionar; si el inmueble cambia de ubicación/estado no puede registrarse una intervención hasta que administración revise el padrón. No se modifica la vivienda de origen.
- Estados: borrador, programada, en ejecución, finalizada y cancelada. El borrador no genera trabajo visible; programación requiere fechas, objetivos y rondas. La tarea registra pendiente, realizada, cerrada, sin ingreso, parcial, no realizada o reprogramada. Las intervenciones se registran desde su fecha prevista o posterior, con hora UTC de servidor y visualización institucional. Se permite una ejecución tardía si la campaña sigue en ejecución; la reprogramación debe quedar entre hoy y el fin previsto.
- Padrón fijo y ajustes motivados. Una vivienda retirada se conserva, puede reactivarse explícitamente si continúa en el mismo sector, y no se retira un objetivo con realización válida; para rectificar una realización el administrador debe hacerlo antes de cerrar. Si hay padrón histórico se pueden editar nombres/fechas de rondas en borrador, no eliminar rondas que ya tienen tareas. Esto evita pérdida de historial, falseo de porcentajes y cambios silenciosos. RF-F01/F02/F05/F06.
- Brigadas simples: varios responsables para una misma tarea, actualizados por campaña, ronda, sector o inmueble. Validación territorial bajo el mismo bloqueo transaccional de las fases anteriores. El ejecutor individual queda asociado a la realización vigente; los intentos fallidos se atribuyen en los eventos. Un único resultado realizado por tarea; rectificar invalida el vigente, no elimina historia. Reintentos idénticos por UUID y conflicto de versión para acciones concurrentes.
- Evidencia opcional JPEG/PNG, saneada por la utilidad existente y protegida por autorización; no se publican datos clínicos, notas internas o fotos al ciudadano. La campaña no se vincula automáticamente a reportes de dengue, no cambia puntos de agua/casos ni recomienda técnicas de fumigación.
- Consulta de progreso global, tareas por ronda/sector, responsabilidades y ejecutores por trabajador, cobertura completa de vivienda (todas sus rondas). Mapa por ronda paginado, leyendas con iconos y texto, listado alternativo; selección perimetral con marcadores de referencia paginados y vértices manuales. Avisos ciudadanos por sector y agenda privada. Actualización al guardar, botón de recarga y cada 30 s en las vistas de campañas.
- La consolidación de indicadores institucionales, reportes PDF/XLSX, mapa territorial central de todas las capas y exportaciones permanece en fase 7. No se inició.

## Matriz de aceptación

| ID | Requisito y evidencia | Estado actual |
|---|---|---|
| RF-F01 | Creación/edición de borrador, fechas, rondas y estados. API valida plan y bloquea ejecución antes de iniciar; cancelación preserva historial. Prueba de planificación Flutter. | Backend y Flutter aprobados; UI real pendiente |
| RF-F02 | Sector, individual, polígono válido, nuevo inmueble no se añade, retiro/reactivación con motivo; conserva tareas y eventos. | Backend y Flutter aprobados; UI real pendiente |
| RF-F03 | Asignación por campaña, ronda, sector e inmueble, dos trabajadores y brigadas; autorización actual y ejecutor diferenciado. | Backend y Flutter aprobados; UI real pendiente |
| RF-F04 | Mapas independientes, fuera de campaña, leyendas, cobertura de tareas y ronda; 1/3 frente a 0/3 en prueba HTTP. | Backend y build aprobados; UI real pendiente |
| RF-F05 | Resultados, vivienda cerrada, parcial, reprogramación, saneado de fotos, historial, reintento concurrente, doble ejecución rechazada y rectificación autorizada. | Backend y Flutter aprobados; UI real pendiente |
| RF-F06 | Progreso total/sector/trabajador/ronda, cobertura completa, historial y cierre con 5 pendientes de 6 tareas sin falsear estados. | Backend y build aprobados; UI real pendiente |
| RF-F07 | Aviso de sector, agenda propia y retiro, ciudadano sin otros códigos, coordenadas, resultados privados o evidencia; prohibición de escritura. | Backend y Flutter aprobados; UI real pendiente |
| RNF-01/02 | Autorización de roles, territorio/asignación, separación respecto a casos, protección de evidencias. | Backend aprobado |
| RNF-03 | Restricciones FK/únicas, transacción, versiones, UUID, intentos concurrentes y corrección del resultado. | Backend aprobado |
| RNF-04/08 | Formularios con motivo, fechas, carga/error/vacío, listados paginados, atribución OSM e iconos/etiquetas; mapa sin dependencia de foto o basemap. | Dart/Flutter/build aprobados; UI real pendiente |

## Evidencias ejecutadas

- PostgreSQL: pytest -q **29/29 aprobadas** (27 anteriores, 2 escenarios nuevos). Ruff sin errores. Cobertura TP-08: tres formas de seleccionar, nuevo inmueble excluido, retirar/restaurar, asignar a dos trabajadores (y brigada sobre una tarea), simultaneidad con distintos UUID (1 éxito, 1 conflicto), cierre, corrección, evidencias sanitizadas, permisos, aviso de sector, validación de agenda, cancelación, regresión de prevención y casos. Una primera ejecución de aceptación HTTP requirió corregir la expectativa de prueba: el vecino de otro sector recibe 404 (más restrictivo que una lista vacía); el ensayo sintético se cerró conservando pendientes. El segundo recorrido completo pasó.
- Migración 5dfbb1ea416f desde 56eb802dc0ed en esquema desechable: upgrade/downgrade/upgrade y comprobación de metadatos sin diferencias. Usuario previo y permisos sanitarios conservados. Aplicación en esquema QA existente confirmada; siete inmuebles conservados, cinco cuentas sintéticas conservadas con permisos anteriores. No se modificó el esquema público.
- Dart: analyze --fatal-infos, sin incidencias. Flutter test, confirmación del usuario: **23/23 aprobadas** (incluye tres nuevas pruebas widget). Builds web release local y APK debug completados por el usuario.
- APK: 182 552 720 bytes, 27/12/2026 13:38:46, SHA-256 18EA0D5E3BCA83AD4D250FBCBACC6A0EA1AAE88A6F91D74953C3DA58389BC363. CRC ZIP correcto; ABI arm64-v8a/armeabi-v7a/x86_64; apksigner verifica firma v2, un firmante. No es la APK release de distribución de fase 8.
- Web: main.dart.js 3 232 824 bytes, 27/12/2026 13:37:58, SHA-256 F6447CCE26BEC28348EE118C31AAF9CA98B41C47F79C0F20311CE1F50A393FFF. Contiene rutas de campaña, tareas, evidencias y candidatos; index.html generado correctamente.
- HTTP real localhost en esquema QA: /health OK; campaña sintética de 3 viviendas y 2 rondas, total 6 tareas. Dos trabajadores con responsabilidades independientes; trabajador no asignado 404; ciudadano sin mapa/historial global 403; vecino de otro sector 404. Doble envío idéntico devuelve misma versión, nuevo envío de tarea realizada 409. Una realizada, una cerrada y después reprogramada, rectificación y nueva realización conservando tres eventos. Resultado de cierre: 1/6 tareas realizadas (16,7 %), 5 pendientes; ronda 1 1/3 (33,3 %), ronda 2 0/3; cobertura 0/3 viviendas completas. Mapas independientes y marcadores fuera de campaña. Inventario preventivo y reportes de dengue del propietario comparados antes/después: exactamente iguales. Evidencia local: docs/evidence/local/fase-06/tp08-http-summary.json (ignorada en Git por contener datos QA).
- Git: d7cdb5e (backend y migración); 1ed7ffe (Flutter y tests). Se preparó un borrador QA separado para aceptación manual con dos viviendas y dos trabajadores, sin reutilizar datos reales. No se automatiza la UI cuando el control de seguridad de sesiones anteriores bloqueó acciones por posible telemetría externa; se requiere interacción directa del usuario.

## Puerta de calidad

- [x] Revisar alcance, AGENTS, prompt maestro y dependencias.
- [x] Implementación, migración versionada y revisión de arquitectura, seguridad, privacidad y consistencia.
- [x] Regresión backend y TP-08 por PostgreSQL/API interna y HTTP real.
- [x] Dart analyze, Flutter test (confirmación del usuario), artefactos APK/web comprobados.
- [ ] Recorrido real de aceptación web/Android con admin, trabajador y ciudadano.
- [ ] Confirmar persistencia del recorrido manual, actualizar acta definitiva y etiquetar fase.

**Decisión provisional:** No se declara oficialmente cerrada la Fase 6 hasta confirmar el recorrido visual y la persistencia de los cambios de aceptación. No se avanzará a la Fase 7 entretanto.
