# Fase 1 — Cimientos y configuración

**Fecha:** 25/12/2026. **Estado:** implementación de base disponible; cierre pendiente de compilación, prueba visual y capturas Android/web.

## Alcance y verificación

| Requisito | Implementación | Evidencia o próximo paso |
|---|---|---|
| RF-A01 | Registro de nombre, correo, contraseña y teléfono opcional; rol ciudadano inalterable desde registro público. | Pruebas de registro válido, duplicado, doble envío y elevación de privilegios aprobadas. Selección de zona y vivienda en Fase 2. |
| RF-A02 | Login/logout, Argon2, sesión persistente, cambio de contraseña, restablecimiento por administración, revocación y expiración. | API probada, incluyendo credenciales incorrectas, temporal, logout, expiración, bloqueo y CSRF. Validación visual pendiente. |
| RF-A03 | Crear y administrar personal y administradores, consultar ciudadanos, buscar y filtrar, cambiar rol/permisos, activar/desactivar y restablecer. | API aprobada; pantallas Flutter creadas, recorrido visual pendiente. |
| RF-A04 | Asignación explícita de sectores y restricciones en API; interfaz de asignaciones y vista del trabajador. | Consultar sectores asignados/ajenos, validación de IDs y rechazo de modificación no autorizada probados. Inmuebles, inspecciones y campañas se incorporarán según Fases 2, 4 y 6. |
| RF-A05 | Perfil institucional, nombre, logotipo, contacto, localidad, zona horaria, centro/zoom inicial, jerarquía de sectores. | Configuración, coordenadas, logotipo válido/inválido y ciclos probados. Mapas se integrarán en Fase 2. |
| RF-A06 | Catálogos configurables de inmuebles, espacios, recipientes, educación, recomendaciones y plazo de revisión. | Alta, edición y desactivación lógica probadas; consumo en futuros formularios según fase. |
| RF-A07 | Eventos de auditoría consultables y filtrables; actor, rol, fecha/hora UTC y local, acción, entidad, motivo y cambios pertinentes. | Generación, persistencia, acceso de admin y ausencia de API de edición probados. Valores secretos excluidos. |
| RNF-01 (base) | Roles, seguridad, expiración, revocación, CSRF, CORS explícito, HTTPS requerido en producción. | Pruebas de API superadas; revisión de despliegue en fase final. |
| RNF-03 (base) | Transacciones, restricciones, validadores y control de cambios críticos. | Doble envío concurrente, integridad, validación y rechazo de operaciones inconsistentes aprobados. |
| RNF-07 (base) | Código modular, configuración, migración, dependencias, tests y commits locales. | Backend arranca y se ha migrado en PostgreSQL real; Flutter requiere comprobación de compilación por permiso externo al proyecto. |

## Resultado de pruebas del backend

- Python / PostgreSQL: `pytest -q` — **7 pruebas aprobadas**, con múltiples aserciones por escenario.
- `ruff check app tests` — aprobado.
- `dart analyze --fatal-infos lib test` — el analizador reportó `No issues found!`; después, la escritura de telemetría externa al proyecto devolvió acceso denegado. La compilación y las pruebas de widgets siguen pendientes.
- `alembic upgrade head` — aplicado; `alembic check` — sin nuevas operaciones pendientes.
- `GET /health` — HTTP 200, base conectada.
- `python -m app.bootstrap` — creación inicial; la repetición mantiene las credenciales existentes.
- Pruebas en un esquema temporal dedicado, con datos sintéticos. No se cargaron viviendas ni casos de dengue reales.

## Decisiones y mejoras

1. Flutter compartido para Android y portal web: reduce duplicidad manteniendo navegación y permisos por rol; web exclusivo para admins.
2. Sesiones opacas revocables: un cambio de rol, desactivación o restablecimiento invalida el acceso precedente. El almacenamiento web usa cookie HttpOnly; en Android, almacenamiento seguro.
3. Asignaciones territoriales explícitas y jerarquía sin ciclos, preparadas para ampliar reglas de acceso a viviendas y campañas.
4. Logotipos limitados a 500 KB, formato PNG/JPEG validado, dimensiones acotadas y recodificación sin metadatos.
5. Fecha de auditoría guardada en UTC y presentada con la zona horaria institucional configurable.
6. La base incorpora únicamente una institución inicial, administración y catálogos; secciones de fases futuras no se presentan como completas.

## Puerta de calidad y evidencia pendiente

- [x] Arranque backend y migración correctos.
- [x] Registro ciudadano y login API de los tres roles.
- [x] Administración de cuentas y asignaciones; acciones no autorizadas rechazadas.
- [x] Persistencia de configuración y auditoría.
- [x] Revisión de código y pruebas automatizadas del backend.
- [ ] `flutter test` y compilación web/Android ejecutadas con el SDK del equipo.
- [ ] Recorrido real del portal y app en el emulador, revisión de contraste, tamaños, errores y formularios; capturas iniciales con datos ficticios.

La restricción de escritura en la caché del SDK Flutter instalado fuera del proyecto impide ejecutar sus herramientas directamente desde el entorno del agente. El usuario puede ejecutar los comandos del README en PowerShell; una vez disponibles los builds, continuar con el recorrido de interfaz y corregir cualquier incidencia. **No iniciar la Fase 2 hasta verificar y cerrar los últimos puntos.**
