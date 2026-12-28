# Fase 7 — Administración, indicadores y reportes

Estado: **IMPLEMENTADA — pruebas backend/TP-09 y carga aprobadas; pendiente análisis final Flutter, pruebas widget, artefactos nuevos y aceptación visual web/Android. NO cerrada.**

## Alcance revisado

Se leyeron las directrices AGENTS.md, el documento de alcance y plan completo, el prompt maestro íntegro y el acta de fase 6. Se conservaron FastAPI/PostgreSQL y Flutter Android/web. RF-G01–G07; TP-09 y regresión RF-A, T, C, I, D, F; RNF-01–05, 08. No se inició fase 8.

## Implementación y decisiones

- Panel de control administrativo con métricas calculadas en una fuente compartida con la prevención. Cobertura = revisiones completas vigentes / viviendas activas; protección = protegidos con revisión vigente / evaluados; riesgo = riesgo / evaluados; sin datos ante denominador cero. Padrón total distingue inactivos. Estado actual no se altera artificialmente por filtros de fechas o trabajador. Actividad por fechas programadas/efectivas, comparativos por sector, evolución por día de eventos de revisión, viviendas distintas del día sobre padrón activo de hoy y vencimientos actuales por fecha.
- Mapa territorial central con capa de prevención, concentración por sector, inspecciones con fecha prevista, casos con autorización y período permitido, y campaña/ronda con tareas y pantalla de detalle. Se reutilizan las rutas y reglas de alcance existentes. Los resultados de ronda son independientes; no se mezclan prevención/casos/fumigación.
- Supervisión con asignaciones y pendientes, resultado y actor de inspección, observaciones, cambios de punto, revisiones, seguimiento, tareas y fumigaciones vigentes, intentos no realizados; filtros por trabajador/sector/período. No se rastrea GPS ni se presume que responsable y ejecutor sean equivalentes. Acciones sobre puntos/revisiones por sector actual del inmueble; visitas/campañas por sector conservado al asignar. No se suman responsabilidades de brigada como tareas únicas.
- Reportes de viviendas, puntos, inspecciones, seguimientos, personal, campañas por ronda y casos. Vista paginada con mismos datos/columnas del exportador, filtros y totales. Límite explícito de 3000 filas por exportación; si se excede se solicita reducir filtros, sin truncamiento silencioso. PDF y OOXML XLSX se generan con biblioteca estándar, sin nueva dependencia de servidor. El PDF usa bloques de campos legibles, codificación WinAnsi para español (otros alfabetos se conservan en XLSX), y Excel usa valores numéricos/texto sin fórmulas, cabecera fija, anchuras, hoja de criterios y totales. Se guarda vía navegador o selector de documentos Android; fecha, filtros, institución y responsable incluidos.
- Casos: cantidades no descartadas, verificados, pendientes y viviendas distintas por diagnóstico; grupos por sector, fuente y estado. No se suman viviendas de grupos como hogares únicos. Administración sin permiso no recibe ni exporta cifras exactas, puede consultar la vista comunitaria existente con supresión y períodos fijos. Trabajador/ciudadano no acceden a estos endpoints administrativos; la API también aplica autorización independientemente de la interfaz. No se exporta detalle clínico, notas, coordenadas, nombres de pacientes o identificadores de sus viviendas; la auditoría general registra las exportaciones sin datos sanitarios.
- Auditoría: filtros exactos de acción, entidad e ID, búsqueda de actor por nombre/ID, fecha en zona institucional y detalle de fuente (cuenta autenticada/sistema), actor, motivo y antes/después autorizado. Sin exportación general por privacidad; historia sanitaria permanece separada. No se añadió una columna retrospectiva de plataforma cliente a registros antiguos.
- No hay cambios de ORM/esquema: consultas sobre entidades existentes, sin migración nueva. No se desplegó, cambió la BD pública ni se publicó ninguna aplicación.

## Matriz de aceptación

| ID | Evidencia | Estado |
|---|---|---|
| RF-G01 | Cálculos manuales TP-09, períodos, sectores; panel en Flutter | Backend aprobado; UI pendiente |
| RF-G02 | Compatibilidad mapas previos, autorización de fechas, filtro por sector, ronda 1/2 con avance independiente, 200 marcadores y páginas de ronda | Backend aprobado; UI pendiente |
| RF-G03 | Atribución de 2 revisiones de puntos y 1 revisión de inmueble, visitas/seguimientos/ejecutor/incidencia con fechas y trabajador | Backend aprobado; UI pendiente |
| RF-G04 | Cobertura, riesgo, protección vigente, vencimientos; evolución de eventos, no inventario histórico; prueba 200/1000 | Backend aprobado; UI pendiente |
| RF-G05 | 3 declarados, 0 verificados, 3 pendientes, 1 vivienda; falta permiso 403 y panel sin exactos; filtros de caso/mapa comunitario denegados | Backend aprobado; UI pendiente |
| RF-G06 | Siete datasets, paginación y export PDF/XLSX; ZIP/estructura/celdas/valores comparados con JSON; no fórmulas; límite de filas probado | Backend aprobado; guardado/lectura en UI pendiente |
| RF-G07 | Actor/entidad/acción/fecha; 14 auditorías de exportación sin datos sanitarios, fuente y actor | Backend aprobado; UI pendiente |
| RNF-01/02/03 | Roles, permisos, CSRF preexistente, no cambios de esquema, integración PostgreSQL aislada, regresiones | Backend aprobado |
| RNF-04/08 | Vista adaptable: tarjetas/tabla horizontal y detalles expandibles, botones y estados de carga/vacío/error | Implementado; aceptación visual pendiente |
| RNF-05 | Prueba sintética de 200 viviendas, 1000 puntos, 400 tareas (2 rondas), 10 reportes; paginación, límites y tiempos | Backend aprobado para escala de demostración; prueba integral/despliegue pertenece a fase 8 |

## Evidencia ejecutada

- Regresión final PostgreSQL: **32/32 pruebas aprobadas** (29 previas y tres de TP-09), 13,57 s. Ruff sin incidencias. TP-09 automatizado PostgreSQL, tres escenarios. Comparación de exportaciones y vistas para los siete módulos, campos y filas iguales; PDF encabezado/xref/vínculo de objetos comprobados estructuralmente; Excel ZIP CRC y XML de celdas sin fórmulas. Falta comprobar archivos descargados con una aplicación lectora real.
- Carga: 200 viviendas activas, 100 evaluadas, 1000 puntos activos, 400 riesgo, 500 declarados protegidos, 100 pendientes, 300 con protección vigente; cobertura 50 %, protección vigente 33,3 %, riesgo 44,4 %; 100/400 tareas realizadas; paginación de ronda 100 tareas; 1001 filas Excel con encabezado. Tiempo de pared/CPU del proceso (s, test local, no garantía de producción): dashboard 0,029/0,016; mapa 0,020/0,016; puntos 0,026/0,016; ronda 0,021/0,000; XLSX 0,104/0,094. No se midió RSS del servidor independiente. Se probó rechazo explícito al superar el límite de exportación.
- Análisis Dart inicial: seis observaciones menores corregidas; segundo análisis encontró una importación sin uso en nueva prueba, corregida. La operación del SDK intentó actualizar un archivo de telemetría protegido después del resultado. La ejecución automatizada de Flutter test y el intento de mantener Uvicorn abierto fueron bloqueados por auto-review debido a telemetría externa no autorizada; no se eludió el bloqueo. Se solicitó al usuario ejecutar los comandos normales de análisis/test/build y mantener las dos terminales locales. Los artefactos encontrados aún eran de fase 6 (27/12), no válidos para certificar fase 7. No se afirma haber probado el nuevo APK o portal.
- Commits: 180a032 (backend, TP-09, carga), a71c59f (Flutter, vistas y pruebas), 3bae875 (compatibilidad Excel). Las pruebas fueron sobre esquemas desechables, nunca sobre el esquema público.

- Primera ejecución de Flutter test comunicada por el usuario: 25/26 aprobadas. La prueba territorial ya había confirmado el centrado del inmueble; falló al localizar el selector por la etiqueta anterior «Padrón de inmuebles», sustituida en fase 7 por «Prevención y padrón de inmuebles». Se añadió una clave estable al selector, se conservó la prueba de cambio de capa y se reforzó la comprobación tras actualizar el mapa. Pendiente repetir Flutter test; no se generarán los artefactos hasta que todas las pruebas pasen.

## Puerta de calidad

- [x] Revisar alcance, AGENTS, prompt maestro y fase 6.
- [x] Implementación de RF-G01–G07, revisión de seguridad y semántica.
- [x] TP-09 backend, carga sintética y regresión PostgreSQL.
- [ ] Análisis final Flutter sin incidencias, ejecutar tests widget, compilar APK debug/web release de QA y revisar integridad.
- [ ] HTTP real contra esquema QA (script local preparado), cuidado de los permisos y contraste con valores de fase 6.
- [ ] Recorrido visual portal/Android; comprobar exportación y abrir PDF/XLSX, filtros, mapa y auditoría con datos sintéticos, controles y permisos. Corregir hallazgos y repetir.
- [ ] Documentar resultados finales, confirmar persistencia y etiquetar 'fase-07-cerrada' solo si todo lo obligatorio está aprobado.

**Decisión provisional:** fase construida; no es correcto declararla oficialmente concluida sin los puntos pendientes.

