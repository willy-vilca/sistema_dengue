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
