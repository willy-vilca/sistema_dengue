# Fase 5 — Casos de dengue y privacidad territorial

**Estado: implementación y comprobaciones automatizadas realizadas; aceptación Android/web pendiente.**
Fecha: 27/12/2026. Base: etiqueta `fase-04-cerrada`. Revisión Alembic: `56eb802dc0ed`.

## Diseño y control de cambios

Se revisaron AGENTS.md, alcance v1.0, prompt maestro y actas anteriores. Cobertura objetivo RF-D01–D07, RNF-01–04; TP-06 y TP-07. Se conservan las fases previas y las campañas pertenecen a Fase 6.

- Nuevas entidades CaseReport y CaseEvent con cantidades, fuente, declaración, responsable, fechas, estado y versión, seguimiento separado y eventos restringidos. Sin nombres de pacientes, DNI ni imágenes clínicas. Los reportes no diagnostican. FK para visita y acción preventiva; restricciones de cantidades/estado; revisión transaccional y UUID por actor para reintento. El mismo día/vivienda puede corresponder a personas distintas; se advierte y exige confirmar, no se fusiona automáticamente.
- Permisos separados: `case_access` para operar/detalle; `case_verify` explícito y dependiente de acceso. No se concede por rol. Cambio de permiso revoca sesiones. El backend controla casa vinculada o ámbito territorial, no solo menú. La corrección de cantidades validadas exige permiso de verificación y devuelve el reporte a revisión.
- Privacidad: capa de casos independiente. Los perfiles comunitarios (ciudadano, administrador sin habilitación) reciben solo sector/perímetro y un intervalo de cinco personas reportadas en trimestre calendario en curso cuando se cumple el umbral configurable >=5 viviendas distintas. Nunca identificadores, coordenadas de domicilios, verificados/pendientes complementarios, filtros temporales o exportación comunitaria. Por debajo, una respuesta idéntica de información insuficiente. Trabajador sin permiso: 403. Personal autorizado: detalle y mapa exacto de su alcance. Las cifras por intervalos son una medida conservadora adicional de diseño para RF-D06/07, aprobada en el marco de mejoras de privacidad; no garantizan anonimato ante conocimiento externo o cambios históricos. Revisar antes de datos reales. Se utiliza sector actual del inmueble para consultas territoriales y fecha comunicada para el período; cierre no equivale a recuperación.
- Seguimiento: asignación a trabajador activo con acceso y sector, plazo, vínculo opcional con visita y/o acción de la misma vivienda; cierre/reapertura no cambian los totales. Las visitas y puntos no muestran datos de casos. La auditoría general no registra cantidades, diagnósticos, notas ni ID de vivienda con reportes.
- Exportación: CSV agregado autorizado (copiable desde UI), sin filas domiciliarias. Auditoría del acto de exportación sin datos sanitarios; PDF/XLSX quedan en Fase 7.
- Interfaz: registro guiado, validación de cantidad, declaración y aviso, campo mínimo, aviso de duplicado, listado filtrado/historial/acciones, resumen, mapa y acceso desde Mi vivienda. Administrador con permiso puede gestionar; trabajador autorizado ve su territorio. Refresco cada 30 segundos en vistas de casos y manual. La aplicación no activa fumigaciones automáticamente.

## Matriz de aceptación (provisional)

| ID | Implementación y verificación | Estado |
|---|---|---|
| RF-D01 | Autorreporte 1 y varios; declaración y privacidad requeridas; rechaza cantidad 0, booleano, DNI adicional, fecha futura. UI con formulario. | API aprobado; UI pendiente |
| RF-D02 | Alta de personal autorizado y asignación; trabajador sin permiso y ciudadano ajeno rechazados. | API aprobado; UI pendiente |
| RF-D03 | Reportado, revisión, corrección con motivo, verificación parcial/total, descarte e historial; cierre separado. | API aprobado; UI pendiente |
| RF-D04 | Permiso de verificación independiente, cantidad <= declarada, fuente, fecha y responsable. | API aprobado; UI pendiente |
| RF-D05 | Repetición idéntica, concurrencia, aviso de posible duplicado, asociación a visita; seguimiento con responsable/plazo. | API aprobado; UI pendiente |
| RF-D06 | Ciudadano sin marcadores; umbral por viviendas distintas; intervalo por sector; trabajador sin permiso rechazado incluso vía mapa/exportación. | API aprobado; UI pendiente |
| RF-D07 | Totales de vigentes/verificados/pendientes y viviendas; descarte/corrección; CSV restringido; mapa y mensajes generales. | API aprobado; UI pendiente |
| RNF-01/02 | Aislamiento por rol, autorización y territorio; sin datos reales; sin ID de casos en mapa ciudadano. | API aprobado; UI pendiente |
| RNF-03 | Migración desde fase 4, versión optimista, idempotencia concurrente, restricciones SQL, reintento. | Backend aprobado |
| RNF-04 | Formularios guiados, estados y errores; pruebas de componentes y recorrido. | Análisis estático aprobado; pruebas/artefactos/UI pendientes |

## Evidencia y pruebas ejecutadas

- PostgreSQL: `pytest -q` **27/27 aprobadas** (24 previas y 3 pruebas de escenarios de casos). Incluye concurrencia, permiso, revocación, aislamiento, conteos, comprobación de agregación por debajo/encima del umbral, exportación restringida, fecha futura, rechazo de permiso incompatible y mapa ordinario sin datos del módulo. Ruff sin errores.
- Migración reproducida en esquema desechable desde la revisión de fase 4 con usuario preexistente: verificación desactivada por defecto; downgrade/upgrade y `alembic check` sin diferencias. También aplicada en QA local aislado, revisión anterior e81123b46393 y nueva 56eb802dc0ed; se conservan cuatro viviendas; todos los cinco usuarios sintéticos mantienen permiso de consulta y verificación desactivado hasta habilitación explícita.
- Flutter: analizador Dart sin incidencias. Se agregaron 3 pruebas de widgets (formulario/reintento, vista sin permiso y controles de verificación). La ejecución directa de Flutter quedó esperando sin salida en el entorno del agente; se solicitó al usuario test y builds APK/web. No se considera aprobación hasta comprobar resultados.
- Portal y backend local no estaban activos en la comprobación inicial; se solicitó arrancar los servidores de QA y mantener el emulador disponible. El APK/web de fase 4 no se considera evidencia de Fase 5.

## Puerta de calidad

- [x] Revisar alcance, AGENTS, prompt maestro y dependencias.
- [x] Implementar modelos, migración, API, UI y permisos; revisión inicial de código.
- [x] Regresión backend, PostgreSQL, pruebas TP-06/TP-07 por API interna, migración.
- [ ] Pruebas Flutter y compilación de los dos artefactos actualizados.
- [ ] Recorrido real Android/web: ciudadano, trabajador autorizado y sin permiso, admin, agregados, mapa, seguimiento, exportación, reinicio y contraste HTTP.
- [ ] Evidencias finales, revisión de UI, matriz definitiva y etiqueta de cierre.

No avanzar a Fase 6 ni etiquetar Fase 5 como cerrada hasta cumplir los criterios obligatorios.
