# Fase 3 — Prevención ciudadana e inventario de puntos de agua

**Fecha de revisión:** 26/12/2026. **Estado:** cerrada y aprobada. Se superó la puerta de calidad de la fase con datos exclusivamente sintéticos.

**Línea base:** `Dengue360_Alcance_y_Plan_de_Desarrollo.docx`, 3.3, 4.1–4.4, 5.3, TP-04; RF-C01–C07, RNF-02/03/04/08. Directrices `AGENTS.md` y prompt maestro revisadas. Punto de partida `fase-02-cerrada` (`08ae05c`).

## Alcance y diseño

Se conserva FastAPI/PostgreSQL y Flutter compartido. La API valida autorización territorial y vínculos antes de cada escritura o consulta, incluida la descarga de fotos. El inventario registra declaraciones preventivas, nunca inspecciones verificadas ni casos clínicos. Se añade `prevention_revision` al inmueble, que cambia con el inventario o la estructura de espacios; las revisiones capturan dicha versión y la lista de espacios. Se calcula su vigencia al consultar, según la frecuencia institucional, sin servicio programado obligatorio. Una revisión incompleta/antigua no acredita protección. Las fotos opcionales se validan, despojan de metadatos y conservan en PostgreSQL junto con la revisión inmutable correspondiente; no se sirven por URL pública.

| Requisito | Implementación | Evidencia actual / estado |
|---|---|---|
| RF-C01 | Tutorial visual de cuatro pasos, contenido configurable complementario (catálogos educación/recomendación), primera entrada ciudadana y acceso repetible. Finalización por usuario en BD. | Aprobado: API y APK; primera entrada, cuatro pasos, persistencia y reconsulta desde menú (01–03, 34). |
| RF-C02 | Puntos por inmueble, tipo, piso y espacio, estado, foto opcional, actor/fecha, cantidades derivadas, baja lógica. Paginación e historial. | Aprobado: API y APK; tanque y maceta en pisos distintos, tercer punto pendiente con imagen sintética, archivo y conteos (07–12, 26–32). |
| RF-C03 | Actualización con versión y motivo al cambiar estado, evidencia opcional y recomendación por tipo/configuración. Versiones anteriores inmutables. Verificación de campo explícitamente no realizada. | Aprobado: API, APK y portal; riesgo → protegido con motivo, historial y actor/fecha; evidencia previa conservada al eliminar; conflicto y privacidad (12–14, 22, 28–31). |
| RF-C04 | Checklist de todos los espacios activos, revisión con inventario versionado, declaración explícita sin puntos, caducidad según frecuencia. | Aprobado: API y APK; sin datos iniciales, revisión sin puntos, checklist, vencimiento simulado y renovación (04–06, 14–18, 32). |
| RF-C05 | Resumen de Mi vivienda, ficha de inventario, totales y vigencia, histórico por punto/revisión, avisos; sin porcentaje si no hay denominador. | Aprobado: API, APK y portal; inventario, correcciones, porcentajes, revisión actual y sin puntos, mismas cifras (06, 14–15, 21–22, 32). |
| RF-C06 | Avisos en aplicación por primera revisión, vencimiento, inventario cambiado, riesgos y pendientes; próxima fecha en resumen. Actualización inmediata después de guardar y recarga manual. | Aprobado: API y APK; aviso por vencimiento, cambio del inventario y punto pendiente, resolución al revisar (03, 16–18, 27, 32). Avisos de visitas/campañas se integran cuando existan sus módulos (Fases 4/6). |
| RF-C07 | Conteos agregados por sectores autorizados, activos/evaluados, riesgo/protección/pendientes y cobertura, filtros y estado en marcadores permitidos. | Aprobado: API y APK; filtro, marcador autorizado, agregados, leyenda y capa sin marcadores; 3 inmuebles, 1 evaluado, cobertura 33.3 %, 2 protegidos de 2 y 0 riesgo (19, 23–24, 33). Avisos públicos de campañas correspondientes a Fase 6. |
| RNF-02 | Privacidad de puntos/historial/fotos; consentimiento adicional, específico y revocable para mostrar estado preventivo en un marcador de ubicación voluntario. Sin ID, identidad o evidencia de vecinos. | Aprobado: API; consentimientos independientes, revocación, trabajador fuera del sector y vecino sin vínculo (404 en detalle/foto). Portal y Android muestran solo los datos permitidos. (33). |
| RNF-03 | Transacciones, claves únicas por actor y solicitud, idempotencia, versión de edición, protección contra retiro de espacios con puntos activos. | Aprobado: API, widget y APK; doble envío, replay, conflicto, validaciones, inventario cambiado y desconexión real durante guardado, formulario preservado y reintento sin duplicado (08–09). |
| RNF-04 | Formularios Material, vistas responsivas, etiquetas legibles, icono/texto/color, estados y mensajes de error. | Aprobado: analizador Dart, 14/14 tests, Android API 37 (viewport móvil) y Chrome (1400 × 900); revisión visual de resumen, mapa, evidencia e historial. |
| RNF-08 | Cartografía y atribución OSM conservadas; nueva leyenda preventiva, recursos Material/Roboto existentes y textos originales. | Aprobado: regresión API y cartografía de fondo real con atribución OSM (19, 20, 23); iconos y recursos propios/licenciados. |

## Criterios de medición

- Se excluyen eliminados de todos los conteos activos; se mantienen disponibles en historial. El denominador de protección/riesgo son los puntos activos evaluados (riesgo + protegido), no los pendientes. Si es cero se muestra «Sin datos»; la protección vigente exige revisión actual. Una vivienda con riesgo activo mantiene la etiqueta de riesgo incluso si la revisión caducó.
- Cobertura: viviendas activas con revisión vigente y completa / viviendas activas registradas. Una casa sin puntos identificados cuenta como evaluada solo tras declarar revisión de todos sus espacios. Revisión con puntos pendientes no cuenta como completa. Una revisión no acredita ausencia de dengue, verificación de campo ni cobertura censal.
- Actualizar un punto invalida el estado completo previo; no borra la revisión. Los cambios de estructura también invalidan el inventario revisado. Las revisiones y correcciones guardan actor, fecha y valores; auditoría general sin fotos ni observaciones privadas.

## Pruebas verificadas

| Prueba | Resultado |
|---|---|
| Migración Fase 2 → 3 | `efc8e343af8b`, sobre esquema QA aislado; IDs, códigos y coordenadas de Fase 2 conservados; inventario inicialmente vacío; `alembic check` sin operaciones nuevas. |
| Backend | 21 pruebas pytest aprobadas (15 regresiones anteriores + 6 de prevención), contra PostgreSQL real en esquemas desechables. Repetidas al cierre: 21 passed in 5.09s; Ruff: All checks passed! |
| Flutter | 14 pruebas aprobadas (10 regresiones + 4 nuevas: tutorial, fallo/reintento con mismo ID, revisión vacía, denominador cero). Ejecución de Flutter confirmada por el usuario (`00:03 +14: All tests passed!`); analizador Dart ejecutado finalmente tras formatear: `No issues found!`. |
| TP-04 | Aprobado: API y recorrido de APK instalado; portal release con datos e historial coincidentes. Tutorial, cuatro estados, foto y baja lógica, múltiples puntos/espacios, corrección, revisión, historial, mapa/denominadores, inventario vacío/vencido y pérdida real de conexión. Ver evidencia local. |

## Aceptación TP-04, compilaciones y evidencias

Los recorridos utilizaron un esquema PostgreSQL QA aislado de las tablas ordinarias, el backend HTTP real en localhost, el emulador Android 17 API 37, y la compilación release web ejecutada en Chrome desde localhost. No se utilizaron viviendas o datos de salud reales. El usuario confirmó la compilación y las 14 pruebas Flutter. La advertencia de 12 dependencias más recientes no es un fallo: las versiones resueltas son compatibles con las restricciones vigentes.

| Escenario | Evidencia local (`docs/evidence/local/fase-03/`, excluida de Git) |
|---|---|
| Tutorial visual y acceso posterior | `01-android-tutorial.png`–`03-android-avisos.png`, `34-android-tutorial-reconsulta.png`. |
| Inventario vacío con dos espacios; sin datos antes de revisar; declaración explícita sin puntos después | `04-android-inventario-vacio.png`–`06-android-sin-puntos.png`. |
| Desconexión real del emulador en guardado, recuperación de conexión y reintento | `07-android-punto-riesgo-form.png`–`09-android-punto-guardado.png`; se restauró el estado de red anterior y se verificó un único registro. |
| Tanque y maceta, dos espacios/pisos, riesgo corregido a protegido; motivo y dos versiones | `10-android-dos-puntos-resumen.png`–`15-android-historial-revisiones.png`. |
| Caducidad simulada cambiando exclusivamente fechas de revisiones sintéticas en esquema QA (8/9 días atrás, frecuencia 7), aviso, renovación y resolución | `16-android-revision-vencida.png`–`18-android-avisos-resueltos.png`. |
| Mapa Android con estado preventivo y capa agregada, leyenda, cobertura y denominadores correctos | `19-android-mapa.png`, `23-android-agregados.png`, `24-android-capa-resumen.png`. |
| Portal administrativo sobre los mismos datos: padrón, ficha, inventario y corrección con su motivo | `20-web-padron.png`–`22-web-historial-compartido.png`. El portal web real confirmó la información ingresada desde Android; el recorrido adicional de escritura web no se completó por bloqueo de seguridad a una conexión de telemetría externa. No se autorizó dicha conexión. La escritura, la foto, los cuatro estados y la baja lógica sí se probaron en Android y por API; el cliente usa las mismas rutas y componentes compartidos. |
| Imagen de prueba sintética desde la galería, contenido visual confirmado, JPEG reencodificado sin EXIF; pendiente, eliminado, exclusión de activos, historia y revisión renovada | `26-android-foto-adjunta.png`–`32-android-revision-final.png`. |
| Contraste final de API de los tres roles, privacidad del detalle/foto y capa agregada | `33-tp04-final-api.txt`: 2 activos protegidos, 1 eliminado, 0 riesgos/pendientes, revisión vigente; vecino sin vínculo recibe 404; trabajador autorizado y administrador coinciden. |

**APK comprobado:** `frontend/build/app/outputs/flutter-apk/app-debug.apk`, 26/12/2026 12:14:37, 182 372 160 bytes; SHA-256 `1898E0ED51673D9DAF387097ACB364C13660BF91986B65DE82DEC3481CA9D515`. ZIP íntegro, CRC correcto y firma APK v2 válida con un firmante, tres ABIs; instalado en `emulator-5554`. **Web:** `frontend/build/web/`, release, `main.dart.js` de 2 990 264 bytes. Compilaciones locales de aceptación, no distribución de producción; lectura web probada usando CanvasKit incluido en el build. No hubo cambios de código de aplicación después de compilar.

**Incidencia durante pruebas:** el widget de la prueba de reintento intentaba pulsar «Guardar punto» fuera del viewport de 360 × 800 tras el cambio de foco/layout. Se corrigió la función de pruebas `tapVisible` para quitar el foco, centrar/desplazar el elemento y exigir que el botón reciba efectivamente el toque. No se desactivó la advertencia ni se relajaron las aserciones. El usuario repitió `flutter test`: 14/14 aprobadas; también se comprobó el mismo reintento en Android con una desconexión real. Se formateó el helper sin cambiar su comportamiento y el analizador siguió sin errores.

## Recursos y decisiones

- Textos educativos propios, redactados como orientación preventiva general a partir de [NTS 211-MINSA/DGIESP-2024, sección de educación para la salud](https://bvs.minsa.gob.pe/local/MINSA/7487.pdf). No se incorporan imágenes del documento. Ilustración mediante iconografía Material incluida por Flutter y elementos visuales propios. Se conserva licencia Roboto de la fase previa.
- Evidencias no clínicas JPG/PNG: límite de entrada 500 KB y 2048 × 2048 px; se reencodifican a JPEG de hasta 1024 × 1024, sin EXIF. Persistencia transaccional de metadatos, contenido y revisión en PostgreSQL. El respaldo de BD incluye las evidencias; no se solicitan fotos de personas o documentos.
- Ampliación de privacidad de RF-T07/RF-C07: el consentimiento existente de ubicación nunca se interpreta automáticamente como autorización para publicar el estado preventivo. Se añade opción explícita independiente que se retira al revocar ubicación, mover/archivar inmueble o perder titularidad. No se publican detalles particulares. Prueba API incluida.
- Mejora de integridad RF-C02/RF-C04: prohibición de retirar un espacio con puntos activos; requiere trasladarlos o eliminarlos previamente. No se destruye el histórico. Las solicitudes repetidas con el mismo identificador y cuerpo no duplican puntos ni revisiones; un cuerpo distinto con ese identificador se rechaza.
- Sin Fase 4/5/6: inspecciones, verificación de campo, casos, visitas y campañas aún no implementados; los avisos de esas actividades se conectarán cuando existan. No se utiliza información real ni se publica/despliega.

## Puerta de calidad

- [x] Revisar línea base, AGENTS, prompt maestro y cierre de Fase 2.
- [x] Modelos, migración, configuración, API, seguridad y métricas.
- [x] Regresión de API, validación, idempotencia, privacidad, vacío, vencimiento e historial.
- [x] Flutter: 14 pruebas, analizador y compilación de APK/web.
- [x] Recorrido real TP-04 en Android, lectura compartida en portal web, evidencias y API de los tres roles.
- [x] Revisión de calidad final y registro de cierre mediante commit/etiqueta `fase-03-cerrada`.

**Conclusión:** Fase 3 cerrada y aprobada. Se cumplieron los criterios obligatorios RF-C01–C07 y RNF aplicables a esta fase, TP-04 y puerta de calidad. 35 pruebas automatizadas aprobadas (21 backend y 14 Flutter), migración, linter y analizador correctos; recorrido Android completo, portal con datos compartidos y API de roles verificada. Sin bloqueos obligatorios pendientes. Las funcionalidades dependientes de inspecciones, casos de dengue y campañas pertenecen a las fases 4–6; no se han adelantado ni se afirman implementadas. Fase 4 habilitada, aún no iniciada.
