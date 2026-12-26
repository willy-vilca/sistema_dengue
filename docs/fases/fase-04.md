# Fase 4 — Inspecciones de campo y correcciones

**Estado:** en desarrollo (26/12/2026). Base: `fase-03-cerrada` / `a11f143`. Se revisaron AGENTS, prompt maestro y alcance (3.4, 4.1–4.4, 5.4 y TP-05).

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
- Flutter: `dart analyze --fatal-infos` sin incidencias. Dos pruebas adicionales escritas (reintento, estados). El comando Flutter de este entorno no produjo salida tras esperar; se interrumpió exclusivamente esa ejecución. Pendiente ejecutar las 16 pruebas Flutter en entorno del usuario, recompilar APK y portal y validar los artefactos.
- Se reutiliza la pantalla de punto, selector de evidencia y componentes UI de fases existentes; el backend es la autoridad. La búsqueda admite código o dirección, y la lista de acciones administrativas incluye eventos del trabajador aunque la visita haya cambiado de asignación.
- **Mejora de integridad:** no es posible cerrar como realizada una visita sin confirmar todos los espacios activos y las versiones actuales de los puntos. Si no hubo acceso no se permite registrar observaciones ni hallazgos. Una visita sucesora deja intacto el resultado anterior. Se muestra la fecha y el creador de cada visita, además de los actores de inicio/cierre.
- **Mejora de privacidad:** la capa de visitas se limita a personal autorizado, sin divulgar inspecciones de otros domicilios a ciudadanos. Cada hogar tiene acceso a sus propias visitas, estados, seguimientos, historial y avisos. No se incorpora diagnóstico ni indicación de tratamiento.

## Puerta de calidad y recorrido de aceptación pendiente

- [x] Revisar AGENTS, alcance, prompt maestro, acta Fase 3 y dependencias.
- [x] Implementar módulos, migración, interfaces y navegación por rol.
- [x] Pruebas de API/PostgreSQL e integración, regresión y análisis estático.
- [ ] Flutter test con ejecución completa y compilaciones APK/web de código actual.
- [ ] TP-05 en portal y emulador: programar desde admin; iniciar como trabajador; observar, agregar y corregir; cerrar, consultar inventario/historial desde ciudadano; modificar punto para marcar verificación pendiente; atender, reabrir y verificar seguimiento; confirmar vivienda cerrada y permisos de otro trabajador.
- [ ] Revisar pantallas, persistencia, conteos, protección y evidencia final. Guardar commit de cierre y etiqueta `fase-04-cerrada`.

**Estado:** implementación disponible, en verificación. La Fase 4 no se declara cerrada mientras falten los pasos obligatorios de interfaz y compilación. Las campañas corresponden a Fase 6.
