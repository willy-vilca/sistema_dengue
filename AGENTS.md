# Dengue360 — instrucciones permanentes

Antes de iniciar **cada fase**, leer íntegramente el documento
`Dengue360_Alcance_y_Plan_de_Desarrollo.docx` y
`PROMPT MAESTRO — DESARROLLO PROFESONIAL DEL SOFTWARE.txt` (localizar por nombre si cambia la codificación del guion).
El Word es la línea base; el prompt maestro regula la calidad. Revisar también
`docs/fases/` (incluido el anexo `mejoras-previas-fase-08.md`) y el estado de Git. No comenzar fases dependientes con bloqueos graves.

## Ciclo de trabajo obligatorio
1. Identificar RF/RNF, criterios de aceptación, dependencias y escenarios de prueba.
2. Analizar el diseño antes de codificar; construir por módulos de forma pragmática.
3. Guardar commits progresivos con mensajes descriptivos. No incluir secretos,
   bases de datos, audio privado, datos reales, entornos virtuales ni artefactos generados.
4. Ejecutar pruebas unitarias, de integración con PostgreSQL, API, permisos y
   recorrido de interfaz Android/web según corresponda. Probar casos límite y regresiones.
5. Revisar código, seguridad, rendimiento, UX, accesibilidad y consistencia.
   Corregir hallazgos y repetir pruebas; no afirmar como probado algo no ejecutado.
6. Actualizar la matriz de requisitos y el acta de fase con evidencia y bloqueos.
   No cerrar una fase con criterios obligatorios pendientes o con fallos graves.
7. El usuario permite mejoras justificadas de alcance que aporten valor;
   registrar motivo, impacto, IDs afectados, pruebas y decisión. Evitar sobreingeniería.
8. Si se requiere una intervención manual, explicar paso a paso al usuario.

## Calidad técnica
- Arquitectura proporcional: separar UI, estado, API, casos de uso, persistencia,
  validaciones, seguridad, configuración y errores. SOLID y patrones solo cuando aporten valor.
- Nombres descriptivos, funciones cohesionadas, reutilización, cambios mínimos,
  contratos claros, migraciones versionadas y transacciones. Revisar lo existente.
- Validar en frontend y backend; la API es autoridad en permisos. Roles y acceso
  territorial centralizados. Mínimo privilegio, hash de contraseñas, sesiones
  revocables y caducables; secretos fuera de Git; CORS explícito, proteger CSRF.
- Datos sintéticos; los reportes de dengue no diagnostican. Ciudadanos solo
  ven agregados seguros; detalle restringido según autorización. No registrar
  contraseñas, tokens ni datos sanitarios sensibles en auditoría general.
- Interfaz moderna, elegante, intuitiva, accesible y consistente en móvil/web.
  Estados de carga, vacío y error, formularios guiados y contraste adecuado.
- Usar Flutter/Dart (Android y portal responsive), FastAPI, PostgreSQL,
  migraciones y cartografía OSM con atribución cuando corresponda.
- Mantener documentación técnica, README, instalación, configuración, API,
  tests, decisiones y licencias. Priorizar correctitud, seguridad y mantenibilidad
  antes de velocidad. No romper funcionalidades existentes.

Los documentos y el audio originales se conservan. Usar solo recursos originales
o autorizados, sin afirmar exclusividad tecnológica. No desplegar ni publicar sin
la autorización y los datos necesarios del usuario.
