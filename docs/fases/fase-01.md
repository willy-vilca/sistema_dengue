# Fase 1 — Cimientos y configuración

**Fecha de cierre:** 25/12/2026. **Estado:** aprobada y cerrada.

**Línea base:** `Dengue360_Alcance_y_Plan_de_Desarrollo.docx`, sección 5.1 y escenarios TP-01/TP-02; `AGENTS.md` y prompt maestro. Código funcional verificado: commit `49cb4e1`.

## Matriz de alcance y aceptación

| Requisito | Implementación | Verificación | Estado |
|---|---|---|---|
| RF-A01 | Registro de nombre, correo, contraseña y teléfono opcional; rol ciudadano inalterable desde registro público. | Registro real en Android; API: duplicados, concurrencia y elevación de privilegios rechazada. Zona y vivienda se seleccionarán en Fase 2. | Aprobado |
| RF-A02 | Login/logout, Argon2, sesión persistente, cambio de contraseña, restablecimiento administrativo, revocación y expiración. | Tres roles en API y APK; portal administrador; recuperación de sesión tras reinicio; contraseña temporal, credenciales inválidas, expiración, bloqueo y CSRF en pruebas. | Aprobado |
| RF-A03 | Crear y administrar personal y administradores, consultar ciudadanos, buscar/filtrar, cambiar rol/permisos, activar/desactivar y restablecer. | API y recorrido web de alta y asignación de trabajador; vista de usuarios en APK; revocación y restricciones verificadas. | Aprobado |
| RF-A04 | Asignación explícita de sectores, interfaz de asignaciones y vista del trabajador. | Dos sectores ficticios, trabajador limitado al sector asignado; API rechaza cambios no autorizados. Inmuebles, inspecciones y campañas se incorporarán en Fases 2, 4 y 6. | Aprobado |
| RF-A05 | Perfil institucional, nombre, logotipo, contacto, localidad, zona horaria, centro/zoom inicial y jerarquía de sectores. | Configuración y logotipo desde portal; validación de formatos, coordenadas y ciclos; recuperación tras reinicio. Cartografía en Fase 2. | Aprobado |
| RF-A06 | Catálogos configurables de inmuebles, espacios, recipientes, educación, recomendaciones y plazo de revisión. | Alta de catálogo desde portal, edición/desactivación lógica en API, parámetro conservado tras reinicio. Consumo en formularios de fases siguientes. | Aprobado |
| RF-A07 | Eventos de auditoría consultables/filtrables; actor, rol, fecha/hora UTC y local, acción, entidad, motivo y cambios pertinentes. | Consulta y detalle desde portal; API confirma generación, persistencia, acceso administrativo, sin API de edición ni secretos en auditoría. | Aprobado |
| RNF-01 (base) | Roles, seguridad, expiración, revocación, CSRF, CORS explícito; HTTPS requerido en producción. | API comprueba autorización, acceso territorial, cookies, CSRF, caducidad y cambio de permisos. Revisión de despliegue en fase final. | Aprobado para Fase 1 |
| RNF-03 (base) | Transacciones, restricciones, validadores y control de cambios críticos. | Doble envío concurrente, integridad, validación, rechazo de ciclos y operaciones inconsistentes. | Aprobado para Fase 1 |
| RNF-07 (base) | Código modular, configuración, migraciones, dependencias, tests y commits locales. | Backend, web y APK compilados/verificados; análisis estático, regresión y documentación técnica. | Aprobado para Fase 1 |

## Pruebas automatizadas y ejecución real

| Comprobación | Resultado |
|---|---|
| PostgreSQL real: migraciones desde esquema vacío, `alembic upgrade head`, `alembic check` | Correcto; sin nuevas operaciones pendientes. |
| `python -m app.bootstrap` y repetición | Correcto; crea el administrador y configuración base sin sobrescribir credenciales existentes. |
| `GET /health` | HTTP 200, base conectada. |
| Backend `pytest -q` | 7 pruebas aprobadas (registro/login, permisos, usuarios, configuración/logo/auditoría, cookies/CSRF, expiración, concurrencia y revocación). |
| `ruff check app tests` | Correcto, sin incidencias. |
| `dart analyze --fatal-infos lib test` | Sin incidencias. |
| `flutter test` | 5 pruebas aprobadas, incluyendo regresión de formularios, administración, menús por rol y pantalla estrecha de 320 px. |
| `flutter build web --release` | Build correcto. Portal ejecutado en Chrome local; navegación, gestión, configuración, logo y auditoría comprobados. |
| `flutter build apk --debug` | Build correcto; APK final íntegro, firma válida, instalación y ejecución exitosas en emulador Android 17/API 37. |
| TP-01 y TP-02 (API en ejecución + interfaz) | Aprobados, con persistencia comprobada tras reiniciar backend. |

La suite automatizada totaliza **12 pruebas aprobadas** (7 backend + 5 Flutter). TP-01 y TP-02 son escenarios de aceptación adicionales, con varias comprobaciones cada uno. Las pruebas de campo con viviendas, casos de dengue y campañas se realizarán en sus fases correspondientes.

### TP-01 — Acceso y permisos

- Alta pública real de ciudadano desde APK; inicio de sesión, perfil, menú limitado, cierre y restauración de sesión tras cerrar/reabrir la app.
- Inicio de sesión administrativo en portal y APK, acceso a usuarios, creación de trabajador y asignación de sector desde portal. Trabajador autenticado en APK, cambio de contraseña temporal y consulta del sector Norte Demo; el sector Sur Demo no aparece en su lista.
- API: tres roles, credenciales inválidas y duplicado rechazados; intento público de elevar rol rechazado; administrador único autorizado para gestión; revocación al cambiar permisos y revocación expresa; cierre invalida sesión. Ciudadano puede consultar únicamente el catálogo de sectores activos, necesario para la futura selección, no gestionar sectores ni acceder a datos administrativos.
- **Resultado: aprobado.**

### TP-02 — Configuración y persistencia

- Portal web: nombre institucional a `Dengue360 Demo`, localidad demostrativa, logotipo PNG, parámetro de revisión de 14 días, catálogo ficticio, dos sectores y asignación de trabajador. Verificación visual del nombre/logotipo e información configurada.
- Consulta de auditoría y detalle de evento. Tras reiniciar el backend, la API confirmó que el perfil institucional, logo, catálogo, parámetro, sectores, asignación y eventos continuaban almacenados.
- **Resultado: aprobado.**

## Evidencias y APK verificado

Pruebas realizadas con una instancia local y un esquema QA aislado de PostgreSQL; usuarios, sectores y nombres ficticios. No se registraron viviendas ni datos sanitarios reales. Las capturas y registros locales no se versionan por higiene del repositorio; están disponibles en `docs/evidence/local/fase-01/`.

| Archivo(s) de evidencia | Contenido |
|---|---|
| `01-web-acceso.png` a `03-web-sectores.png` | Acceso, inicio, sectores del portal. |
| `04-web-usuarios.png`, `05-web-asignacion.png` | Gestión de usuarios y asignación. |
| `06-web-configuracion.png` a `11-web-inicio-configurado.png` | Configuración, catálogo, auditoría, logotipo y cambios visibles. |
| `12-android-apk-final-arranque.png` a `15-android-trabajador-sectores.png` | APK final, trabajador, menú y restricción territorial. |
| `16-android-acceso-final.png` a `21-android-ciudadano-perfil.png` | Acceso, registro, cuenta ciudadana, sesión restaurada, menú y perfil. |
| `22-android-admin-inicio.png` a `24-android-admin-usuarios.png` | Administrador en el APK final, menú y gestión de usuarios. |
| `tp-01-02-api.txt` | Resultado de verificación integrada contra PostgreSQL tras reinicio. |

**APK local:** `frontend/build/app/outputs/flutter-apk/app-debug.apk`.

- Fecha de compilación: 25/12/2026 19:05:23 (hora local). Tamaño: 182 222 058 bytes.
- SHA-256: `D90BEA39E9FB497C99D5C4EA53DC207AF6D7AC038B294CF39C6298A7E255B880`.
- Identificador `pe.dengue360.dengue360`; versión 0.1.0, código 1; min SDK 24, target SDK 36; arquitecturas arm64-v8a, armeabi-v7a y x86_64.
- Integridad ZIP/CRC y firma APK v2 válidas (certificado Android de depuración). Fuentes Roboto y su licencia incluidas. Instalación con `adb install -r` y ejecución real en emulador API 37 correctas.
- Este es un APK de desarrollo para pruebas locales; aún no es la distribución final firmada de producción. El endpoint local Android es `http://10.0.2.2:8000/api/v1`. El build web local usa `http://localhost:8000/api/v1`.

## Decisiones, correcciones y regresión

1. Flutter compartido para Android y portal web: reduce duplicidad manteniendo navegación diferenciada por rol y portal exclusivo para administración.
2. Sesiones opacas revocables al cambiar rol, desactivar o restablecer; almacenamiento por cookie HttpOnly en web y almacenamiento seguro en Android.
3. Asignaciones territoriales explícitas y jerarquía sin ciclos, base de futuras reglas de viviendas y campañas.
4. Logotipos limitados a 500 KB, formato PNG/JPEG validado, dimensiones acotadas y recodificación sin metadatos. Auditoría en UTC presentada con zona horaria institucional configurable.
5. Se corrigieron errores de pruebas Flutter por superficies Material, desbordamiento de selectores y adaptación de tarjetas/formularios. Se añadieron regresiones para 320 px y se comprobó la navegación real en Chrome y Android.
6. Se incluyeron motor CanvasKit y fuentes locales con licencia para evitar dependencia externa del renderizado web; se refinó la identidad visual responsive.
7. La restricción de escritura en caché global del SDK se resolvió usando el SDK del equipo para compilar y una ubicación temporal autorizada para repetir análisis y tests; no constituye un bloqueo funcional. Las verificaciones locales se ejecutaron restringidas a loopback, con datos sintéticos.

## Puerta de calidad de Fase 1

- [x] Entornos y estructura de proyecto comprobados; repositorio Git local.
- [x] Arranque limpio, migración desde esquema vacío, bootstrap y health.
- [x] Registro ciudadano y login de los tres roles en API y APK; portal administrativo.
- [x] Administración de cuentas y asignaciones; privilegios no autorizados rechazados por API.
- [x] TP-01 aprobado.
- [x] Configuración institucional, catálogos, parámetros y auditoría persistentes tras reinicio.
- [x] TP-02 aprobado.
- [x] Revisión técnica, análisis estático y 12 pruebas automatizadas aprobadas.
- [x] Compilación web y Android, integridad e instalación del APK final de la fase.
- [x] Recorrido real del portal y app, revisión responsive, formularios, menús y capturas con datos ficticios.
- [x] Matriz de cobertura y acta de cierre actualizadas; no quedan bloqueos obligatorios de esta fase.

**Conclusión:** Fase 1 aceptada. Se satisfacen RF-A01–A07, RNF-01/03/07 en su alcance base y TP-01/TP-02. La siguiente fase es Territorio, mapas y padrón; todavía no se ha iniciado. La distribución Android release, el despliegue y las restantes pruebas del sistema se realizarán en las fases previstas. Releer el alcance y prompt maestro antes de iniciar Fase 2.
