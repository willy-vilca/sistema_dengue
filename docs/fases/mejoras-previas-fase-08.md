# Mejoras aprobadas antes de la fase 8

**Fecha de apertura:** 28/12/2026. **Estado:** implementación conjunta de etapas 1 y 2; aceptación de Android y portal pendiente. Las etapas 3 y 4 y la fase 8 no se han iniciado.

## Alcance y criterios

Se releen AGENTS.md, el documento de alcance y plan, el prompt maestro y actas previas. Este anexo versionado complementa la línea base Word sin alterar el documento histórico. El usuario solicitó comprobar juntas las primeras dos etapas, con un único ciclo de artefactos y recorridos manuales.

| ID | Etapa | Requisito y aceptación | Estado |
|---|---|---|---|
| MC-01 | 1 | Traducir eventos de historial de inmuebles, puntos, inspecciones, seguimientos, casos, campañas y auditoría; etiquetas en español incluso ante códigos desconocidos. Conservar claves originales para consultas, datos y auditoría. | Implementado; widget/UI pendientes |
| MC-02 | 1 | Filtros, estados, detalles de auditoría, reportes PDF/Excel y calendarios en español; mantener valores técnicos de API, nombres propios, identificadores y texto aportado por personas. | Exportación comprobada; UI pendiente |
| MC-03 | 2 | Listados principales con 10 filas como máximo; paginación remota con anticipación de un registro, última página sin siguiente, filtros que reinician página. Historial inmueble con offset/limit, orden total y permisos originales. | API comprobada; widget/UI pendientes |
| MC-04 | 2 | Listas de detalle con 5 o 10 filas, incluyendo espacios, residentes, sectores, historiales/observaciones, seguimientos, alertas, rondas, responsables y listados de mapa. Mantener selección de formularios entre páginas; consultar todo el catálogo autorizado. | Implementado; widget/UI pendientes |
| MC-05 | 2 | Los mapas muestran los marcadores autorizados independientemente de la página del listado; los lotes geográficos de campaña siguen siendo independientes. PDF/XLSX exportan todos los registros del filtro, no solo la página. | Exportación comprobada; UI pendiente |
| MC-06 | 3 | Vista ciudadana de campaña/ronda en sectores permitidos, avance por campaña y por ronda, estados de intervención realizados y pendientes. Compartir marcadores exactos solo con autorización aplicable, resto en conteos sectoriales. No publicar dirección, identidad, trabajador, evidencia, observaciones, casos o información sanitaria de terceros. | Pendiente |
| MC-07 | 4 | Consentimiento explícito, granular y revocable para compartir información preventiva declarada y verificada de viviendas en el mapa interactivo territorial con vecinos autorizados del sector. Mostrar puntos, estado, verificaciones y fecha de vigencia según permisos; excluir datos personales, fotos, notas privadas y datos de dengue por vivienda. Dengue exclusivamente agrupado y con umbral de privacidad. Sin consentimiento o fuera de alcance territorial no se publica el detalle ni la ubicación exacta. Validar acceso directamente en API. | Pendiente |

## Implementación y decisiones (etapas 1–2)

- Vocabulario de registros compartido en `core/record_labels.dart`, con traducción contextual de estados. Los filtros de auditoría usan etiquetas en español pero envían el código correspondiente. Los datos históricos, fechas, identidades, IDs y permisos no se reescriben. La presentación de antes/después no contiene el JSON técnico sin procesar. `flutter_localizations` utiliza español de Perú para los componentes incorporados.
- `core/page_size.dart` y `core/pagination.dart`: 10 filas en listas remotas, se solicitan 11 para determinar si hay otra página. La lista nunca muestra el registro adicional. Las colecciones de detalle usan un paginador compartido con tamaño 5/10. Los selectores de opciones completas no son tablas: conservan el acceso a todas las opciones válidas. Los campos de edición repetidos mantienen sus modelos aunque no sean visibles; se validan también las rondas fuera de la página actual.
- Se conserva la navegación por lotes del mapa como mecanismo cartográfico, no como tabla; las listas anexas se paginan sin ocultar marcadores. Los archivos exportados mantienen el límite existente de 3000 filas y los criterios completos. No se requiere una migración de datos ni se cambia el esquema de permisos.

## Verificación conjunta

- [x] Backend: Ruff sin hallazgos y **42/42 pytest aprobadas**, con esquemas PostgreSQL descartables aislados, incluidas regresiones anteriores. Nuevas pruebas: orden y recuperación íntegra de más de 23 eventos de un inmueble, permisos y límites, metadatos XLSX/PDF traducidos y filtro de trabajadores activos.
- [x] Revisión de los puntos de renderizado de listas y vocabulario de eventos persistidos; todos los códigos conocidos del backend tienen etiqueta. Las colecciones de detalle, mapas, filtros y búsquedas se revisaron en código.
- [ ] Flutter: resolver dependencias, analizar, aplicar formato y ejecutar la suite completa (26 pruebas previas + cinco nuevas). Revisar reportes de errores y corregir si es necesario.
- [ ] Generar APK debug y web release de QA; instalar APK y reiniciar servicios con el esquema aislado existente.
- [ ] Aceptación directa en portal: auditoría y filtros, detalle antes/después, historiales con más de diez eventos, catálogos, padrón y reportes, selección de página, campaña y exportación PDF/XLSX. Contrastar datos y permisos mediante la API.
- [ ] Aceptación directa Android: ciudadano/trabajador/administrador, historiales y listas con más de diez elementos, navegación anterior/siguiente, estado al cambiar tamaño/filtro, selección en formulario fuera de la primera página, revisión preventiva y cobertura, mapa/casos/campañas. Verificar pantalla estrecha, estados de carga, ausencia de inglés en etiquetas de registros y no regresión de permisos.
- [ ] Acta de cierre, evidencias y commit de la aceptación; no comenzar etapa 3 hasta aprobar el ciclo.

**Intervención prevista:** el usuario genera los artefactos Flutter y deja disponibles backend, web y emulador. La aceptación visual será realizada por el asistente; cualquier bloqueo se documenta y se solicita una intervención concreta.

### Primera ejecución de Flutter

El usuario ejecutó `flutter pub get`, `dart format`, `flutter analyze` y `flutter test`. Se resolvió y versionó el archivo de dependencias `pubspec.lock`. Resultado inicial: 29/31 tests aprobados y un aviso de estilo. Los dos fallos ocurrieron al comprobar el botón siguiente deshabilitado: `find.byTooltip` devolvía `RawTooltip`, no `IconButton`. Se corrigió la identificación del componente en ambos tests, conservando las comprobaciones de navegación, límite y deshabilitación, y se añadió el bloque de llaves solicitado por el analizador. Repetición de análisis y tests, construcción de artefactos y aceptación directa pendientes.
