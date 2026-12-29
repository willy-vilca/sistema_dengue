# Dengue360

Sistema configurable de prevención comunitaria, control larvario y gestión territorial del dengue. Aplicación Android para ciudadanos y trabajadores, portal web para administración y API compartida con PostgreSQL.

Actualmente: fases 1 a 7 cerradas y aprobadas (cimientos, territorio, prevención, inspecciones, casos de dengue, campañas de fumigación y administración/indicadores/reportes). Mejoras previas a fase 8: etapas 1–4 aprobadas mediante pruebas API, Android y portal, con observaciones menores documentadas. Fase 8 (verificación integral, despliegue y entrega) aún no iniciada. Las matrices de alcance, pruebas y evidencias de aceptación se registran en `docs/fases/fase-01.md` a `docs/fases/fase-07.md`. El documento de alcance y el prompt maestro se conservan en la raíz; `AGENTS.md` especifica el procedimiento de trabajo de cada fase.

## Estructura

- `backend/`: FastAPI, SQLAlchemy, Alembic, seguridad, API, migraciones y pruebas.
- `frontend/`: Flutter/Dart; aplicación Android y portal web adaptable, con componentes compartidos.
- `docs/fases/`: actas de revisión técnica y criterios de cierre.

## Puesta en marcha local (Windows)

Se necesita Python, PostgreSQL, Flutter, Android Studio/SDK y un emulador o dispositivo Android para desarrollo. La base local utilizada es `sistema_dengue`; en un ambiente nuevo debe existir una base vacía y un usuario con permisos sobre ella.

Desde la raíz del proyecto, en PowerShell:

```powershell
python -m venv .venv
.venv\Scripts\python.exe -m pip install -r backend\requirements-dev.in
Copy-Item backend\.env.example backend\.env
```

Si `.venv` y `.env` ya existen, no volver a crearlos ni sobrescribirlos. Configurar `DATABASE_URL`, `BOOTSTRAP_ADMIN_EMAIL` y una contraseña inicial privada de al menos 10 caracteres en `backend/.env`. `CORS_ORIGINS` debe contener los orígenes exactos del portal. El archivo `.env` está excluido de Git.

```powershell
cd backend
..\.venv\Scripts\python.exe -m alembic upgrade head
..\.venv\Scripts\python.exe -m app.bootstrap
..\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

La migración instala el esquema. El bootstrap crea la configuración inicial, catálogos y administrador si no existen; no vuelve a establecer credenciales. Los usuarios deben cambiar las contraseñas temporales la primera vez que ingresen. La cuenta inicial se identifica en `BOOTSTRAP_ADMIN_EMAIL`; consultar su contraseña temporal en `BOOTSTRAP_ADMIN_PASSWORD` sin compartir ni versionar el archivo.

- Estado del backend: `http://127.0.0.1:8000/health`.
- API OpenAPI/Swagger: `http://127.0.0.1:8000/docs`.
- API versionada: `/api/v1`.

### Territorio y cartografía

La Fase 2 incorpora sectores con perímetros GeoJSON configurables, padrón georreferenciado, pisos y espacios por inmueble, búsqueda, vínculos, detección de duplicados, historial y mapa por rol. Los puntos pueden registrarse por GPS (permiso de primer plano), por selección en mapa o por coordenadas manuales; no requiere geocodificación. Las viviendas ajenas no muestran datos privados: se comparten únicamente marcadores voluntarios sin identidad y agregados del sector.

- `MAP_TILE_URL`: plantilla HTTPS del proveedor cartográfico (por defecto OpenStreetMap).
- `MAP_TILES_ENABLED`: `true` para utilizar el mapa base o `false` para deshabilitar las teselas. En ambos casos los perímetros, marcadores autorizados, fichas y coordenadas permanecen disponibles si el backend está conectado. El proveedor externo requiere internet; no se garantiza una disponibilidad permanente.
- Atribución de [OpenStreetMap](https://www.openstreetmap.org/copyright) y [política del proveedor](https://operations.osmfoundation.org/policies/tiles/). No se realiza precarga masiva; solo teselas visibles, con caché acotada en Android y caché de navegador.

### Prevención ciudadana

Desde Mi vivienda → Ver ficha → Puntos de agua y revisión se declara el inventario de puntos por espacio, se adjunta evidencia opcional no clínica, se realizan cambios con historial y se confirma una revisión de todos los espacios. El estado y los indicadores comunitarios se calculan en el backend. La frecuencia de revisión es configurable (días); los avisos en la app se recalculan con el inventario y la fecha vigente. Para volver al tutorial se utiliza Aprender y prevenir. Los estados son declaraciones preventivas, no verificación de campo ni certificación sanitaria. El titular puede autorizar expresamente un marcador de ubicación y, por separado, su estado preventivo, ambos revocables. Las fotos sanitizadas se almacenan en la BD y requieren acceso autorizado al inmueble.

Rutas API: `/prevention/tutorial`, `/prevention/alerts`, `/properties/{id}/prevention`, `/properties/{id}/points`, `/properties/{id}/reviews` y sus historiales. La especificación OpenAPI documenta solicitudes y estados. Aplicar `alembic upgrade head` antes de ejecutar la versión nueva.

Opcionalmente, en un entorno de demostración aislado, después del bootstrap se pueden crear dos sectores e inmuebles **ficticios** sin datos reales:

```powershell
..\.venv\Scripts\python.exe -m app.seed_demo --confirm-synthetic
```

La semilla es idempotente y no se ejecuta automáticamente ni debe aplicarse a una base de producción. Configurar previamente `DATABASE_URL` de la instancia de pruebas.

En otra terminal, desde la raíz:

```powershell
cd frontend
flutter pub get
flutter devices
flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

Para el portal web, en otra terminal:

```powershell
cd frontend
flutter run -d chrome --web-port=8080 --dart-define=API_BASE_URL=http://localhost:8000/api/v1
```

Abrir el portal usando `http://localhost:8080` si se configuró la API con `localhost`. Ambos consumen la misma API y base de datos. El portal permite exclusivamente acceso administrativo; los tres roles pueden acceder desde la app Android. El registro público crea siempre cuentas ciudadanas.

## Verificación

```powershell
cd backend
..\.venv\Scripts\python.exe -m pytest -q
..\.venv\Scripts\ruff.exe check app tests
..\.venv\Scripts\python.exe -m alembic check
```

Las pruebas del backend crean y eliminan exclusivamente un esquema de pruebas separado; no limpian las tablas del ambiente local. Se puede declarar `TEST_DATABASE_URL` para utilizar una BD de pruebas dedicada.

```powershell
cd frontend
flutter analyze
flutter test
flutter build web --release --dart-define=API_BASE_URL=http://localhost:8000/api/v1
flutter build apk --debug --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

Los builds anteriores son para pruebas locales. La distribución Android firmada y la configuración HTTPS de despliegue corresponden a una fase posterior. En producción se exige HTTPS, cookies seguras, orígenes explícitos y una URL de API HTTPS de release. No usar las credenciales o la configuración local en un despliegue público.

## Seguridad y privacidad

Contraseñas Argon2, tokens aleatorios almacenados como hashes con caducidad y revocación, cookies HttpOnly para web con protección CSRF y almacenamiento seguro en Android. La API controla los permisos; no se confía en la visibilidad de menús para autorizar una operación. Los reportes agrupados del domicilio solo se entregan al hogar vinculado y al personal con permiso de casos dentro de su ámbito. No se almacenan identificadores individuales de pacientes. Trabajar con datos ficticios durante toda la evaluación.

### Inspecciones de campo (Fase 4)

En el menú Inspecciones y seguimientos, los trabajadores consultan su carga, visitas y correcciones. El administrador programa una visita desde la ficha del inmueble y puede cambiar su asignación. El trabajador asignado inicia la visita, verifica los puntos, registra altas/correcciones y hallazgos; al terminar selecciona el resultado y la fecha de nueva visita cuando procede. Los ciudadanos consultan únicamente visitas y seguimientos de sus inmuebles vinculados, y reportan acciones asignadas al hogar. El trabajador verifica o reabre la corrección. El mapa territorial incorpora una capa de visitas restringida a trabajadores y administradores.

La observación de campo conserva la declaración previa y su versión; editar un punto observado indica actualización pendiente de verificar. Una visita cerrada o sin acceso no cuenta como completada. Cada acción conserva autor, fecha e historial; las fotografías son opcionales, sanitizadas y de acceso autorizado. Las inspecciones no certifican ausencia de dengue.

Al finalizar una visita como **Realizada**, con todos los espacios activos y las versiones actuales de cada punto revisadas, el backend registra también una nueva revisión preventiva del inventario, atribuida al trabajador y vinculada a la inspección en auditoría. La ficha, el mapa, la cobertura y la protección vigente se recalculan desde ese registro. Los puntos en riesgo o pendientes conservan su estado; una visita parcial, cerrada, sin acceso o reprogramada no renueva la evaluación completa. Una modificación posterior del inventario o el vencimiento de la revisión vuelve a invalidar su vigencia. Para visitas cerradas antes de esta corrección (28/12/2026), si el inventario sigue siendo el efectivamente revisado, el trabajador puede confirmar los espacios desde **Puntos de agua y revisión → Revisar espacios → Confirmar revisión**; no se crean revisiones históricas retroactivamente.

Rutas API: `/inspections/panel`, `/inspections`, `/inspections/{id}`, `/inspections/{id}/start`, `/inspections/{id}/observations`, `/inspections/{id}/finish`, `/inspections/{id}/followups`, `/followups` y rutas de asignación, transición e historial (OpenAPI). Migración desde la fase anterior: `alembic upgrade head`.

### Casos de dengue (Fase 5)

El menú **Casos de dengue** permite declarar uno o varios diagnósticos comunicados en una vivienda. El ciudadano declara su fuente y acepta el aviso de privacidad; no registra nombres, DNI ni resultados de laboratorio. El personal requiere permiso de acceso a casos; la habilitación de verificación sanitaria es independiente y está desactivada por defecto. Se administra desde Usuarios. Cambiar permisos revoca las sesiones afectadas.

Los estados distinguen reportado, en revisión, verificado parcial/total y descartado. La revisión de cantidades, el motivo, el responsable y las fechas se conservan en un historial separado; el seguimiento administrativo puede asignarse a personal autorizado y vincularse a inspecciones/acciones preventivas de la misma vivienda. Cerrar seguimiento no equivale a recuperación clínica ni altera los conteos. La API controla reintentos por UUID y advierte coincidencias de vivienda y fecha.

El mapa de casos y los indicadores públicos no contienen marcadores de hogares, identificadores domiciliarios ni números exactos: se publica el trimestre calendario en curso con intervalos de cinco personas si al menos el umbral institucional (mínimo cinco viviendas distintas) tiene reportes, sin filtros de fechas, totales complementarios ni exportación comunitaria. Administradores sin permiso específico reciben esta vista; trabajadores sin permiso no acceden al módulo. El personal autorizado consulta métricas exactas dentro de su ámbito y puede copiar un CSV agregado (sin fichas ni datos individuales); los informes PDF/XLSX corresponden a fase 7. El diagnóstico comunicado no constituye confirmación oficial; no se activa ninguna campaña automáticamente. Antes de usar información real, revisar las autorizaciones, retención y riesgo residual de publicación de datos agregados.

Rutas: `/cases`, `/cases/{id}`, `/cases/{id}/change`, `/cases/{id}/history`, `/cases/workers`, `/cases/summary`, `/cases/export`, `/territory/map?layer=cases`. Aplicar `alembic upgrade head` antes de arrancar; la revisión `56eb802dc0ed` agrega las entidades y la autorización independiente sin conceder nuevos permisos a cuentas existentes.

### Campañas de fumigación (Fase 6)

El menú **Campañas** contiene la planificación, el mapa operativo por ronda, la ejecución, el historial y el cierre. El administrador crea el borrador con nombre público, motivo interno, descripción, observaciones, aviso público, sectores, fechas y rondas. Selecciona viviendas activas por sector completo, individualmente o por perímetro GeoJSON dibujado. Las viviendas seleccionadas quedan en un padrón fijo; los ajustes requieren motivo y las nuevas altas no se incorporan automáticamente. Los objetivos retirados conservan su historial.

La asignación sustituye responsables por campaña, ronda, sector o inmueble (con filtro de ronda); puede seleccionar varios trabajadores para una brigada. Cada responsable debe tener asignación territorial activa. No se asignan de nuevo tareas ya realizadas. El sistema distingue responsables y ejecutor real, y conserva intentos no realizados sin contabilizarlos como fumigaciones. Una ronda no completa otra. La cobertura de campaña exige todas las rondas de cada vivienda activa; el avance de tareas usa el total de combinaciones vivienda/ronda. Una brigada no multiplica los conteos.

Flujo: guardar borrador, añadir objetivos y responsables, programar, iniciar; el trabajador asignado abre la ficha, registra realizada, cerrada, sin ingreso, parcial, no realizada o reprogramada, indicando incidencias y fecha próxima cuando corresponde. El servidor registra hora y actor; admite fotos opcionales sanitizadas y sin contenido clínico. Si el registro fue erróneo, el admin lo rectifica a pendiente con motivo e historial, antes del cierre. Cerrar con pendientes exige confirmación explícita. Cancelar también conserva el historial. La retirada de un objetivo con realización válida se impide para no distorsionar la cobertura.

El ciudadano recibe avisos por su sector y consulta jornadas y estado de su vivienda vinculada. El mapa operativo por ronda (administración y trabajadores asignados) tiene etiquetas e iconos diferenciados; la mejora comunitaria añade un mapa ciudadano independiente con permisos y proyecciones restringidas; la vista administrativa representa también viviendas fuera de campaña. La agenda ciudadana no devuelve responsables, incidencias, evidencias ni coordenadas ajenas. Los datos de prevención y de casos no cambian por una fumigación. No se automatizan decisiones sanitarias ni se prescribe técnica o frecuencia de intervención.

Rutas principales: '/campaigns', '/campaigns/{id}', '/campaigns/{id}/targets', '/campaigns/{id}/candidates', '/campaigns/{id}/assignments', '/campaigns/{id}/transition', '/campaigns/{id}/tasks', '/campaigns/{id}/map?round_id=...', '/campaigns/{id}/history', '/campaign-tasks/{id}', '/campaign-tasks/{id}/result', '/campaign-tasks/{id}/correct', '/campaign-tasks/{id}/history', '/campaign-evidence/{id}'. Consultar OpenAPI para contratos, filtros y paginación. Migración: '5dfbb1ea416f'; ejecutar 'alembic upgrade head' antes de arrancar.

### Administración, indicadores y reportes (Fase 7)

El inicio del administrador consolida el padrón activo, revisiones, puntos declarados, protección vigente, visitas, trabajadores, tareas de campañas y casos autorizados. Los filtros territoriales afectan el inventario actual. Las fechas y el trabajador afectan la actividad operativa (fecha programada de visita/ronda o fecha efectiva de revisión); no reconstruyen estados históricos del inventario. El reporte de casos usa fecha de diagnóstico y excluye descartados, independientemente del trabajador. La cobertura diaria de revisiones usa viviendas distintas por día sobre el padrón activo actual; la distribución de vencimientos muestra las últimas revisiones actualmente vencidas. No equivale a una serie histórica del padrón ni a cifras sanitarias oficiales.

En **Mapa territorial**, selecciona prevención y padrón, resumen por sector, inspecciones, casos o campañas. La capa de inspecciones admite período por fecha prevista; para casos, el filtro de fecha requiere autorización específica. La capa de campañas permite elegir una campaña y ronda, consultar la leyenda y abrir cada tarea con resultados y responsables. Las otras vistas de mapas mantienen la visibilidad de sus respectivos roles.

En **Supervisión**, filtra por trabajador, territorio y fechas. Las responsabilidades actuales y las asignaciones programadas se distinguen de observaciones, revisiones, acciones preventivas, seguimientos e intervenciones efectivamente ejecutadas por cada actor. El sistema no rastrea los desplazamientos de los trabajadores. Los totales de brigada por trabajador no equivalen a tareas únicas.

En **Reportes**, elige viviendas, puntos, inspecciones, correcciones/seguimientos, personal, campañas o casos autorizados. Aplica los filtros antes de generar el archivo; el reporte muestra el criterio temporal, totales y páginas de resultados. PDF y XLSX contienen las mismas columnas y todas las filas del filtro (máximo 3 000; si se excede, reduce el alcance). El archivo registra institución, fecha/hora institucional, responsable y filtros. Los archivos PDF usan bloques legibles; Excel presenta datos numéricos y texto (no fórmulas) y una hoja de criterios y totales. Las exportaciones no incluyen credenciales, fotografías, notas clínicas, identificadores de pacientes ni ubicaciones domiciliarias de casos. En Android se abre el selector de archivos; en el portal se inicia una descarga. Cada exportación se registra en auditoría general sin cantidades sanitarias ni filtros de casos. El PDF usa caracteres WinAnsi (incluido español); para conservar textos de otros alfabetos utiliza Excel.

**Auditoría** permite filtrar por tipo de acción en español, actor (nombre o ID), tipo de registro e identificador y fechas institucionales; los detalles conservan motivo, antes/después permitido y fuente de atribución. La auditoría sanitaria detallada permanece separada y restringida. No se exporta la auditoría general para evitar la difusión innecesaria de identificadores internos.

Rutas administrativas: '/admin/dashboard', '/admin/report-options', '/admin/reports/{kind}', 'POST /admin/reports/{kind}/export?format=pdf|xlsx', '/admin/audit'. No se requiere una migración nueva: se utilizan las entidades y permisos de fases 1–6. Los reportes se generan localmente en el backend con la biblioteca estándar de Python, sin servicios de terceros ni dependencia de Office.

### Mejoras previas a la fase 8

El alcance adicional aprobado y sus criterios de aceptación se encuentran en [el acta y matriz de mejoras](docs/fases/mejoras-previas-fase-08.md). Las acciones, estados, filtros, historiales y metadatos de reportes se presentan en español. Los listados transaccionales y reportes muestran hasta 10 registros por página; las colecciones de detalle permiten 5 o 10. Los selectores conservan todas las opciones válidas, y los mapas mantienen sus marcadores con independencia de la página del listado. PDF/Excel conservan el conjunto completo filtrado.


### Participación comunitaria (mejoras previas a fase 8)

En Campañas de mi zona → Ver campaña → Ver mapa y avance, el vecino consulta los porcentajes de la campaña y de cada ronda, los resultados por sector y las ubicaciones que se pueden mostrar. Los demás objetivos permanecen incluidos en los totales. La campaña no modifica los estados de prevención ni informa casos de dengue.

Desde la ficha propia, en Ubicación → Privacidad comunitaria, el titular puede autorizar y revocar ubicación, indicador preventivo, tipos de puntos/espacios, verificaciones y resultado de campañas. Al retirar la ubicación se retiran todos los permisos individuales. Los vecinos del mismo sector pueden tocar un marcador que comparte detalle y consultar una ficha preventiva mínima, sin identidades, notas, imágenes ni datos de dengue. La capa sanitaria continúa restringida a agregados seguros para la comunidad. Consultas: `GET /campaigns/{id}/community-map` y `GET /territory/shared-properties/{id}`; las reglas de autorización se aplican en el servidor.

Las nuevas autorizaciones están desactivadas por defecto al actualizar una instalación existente. Ejecutar `alembic upgrade head` antes de iniciar el backend actualizado. El acta de cambios y aceptación se conserva en `docs/fases/mejoras-previas-fase-08.md`.
