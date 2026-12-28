/// Presentation labels for persisted operation codes. Never use these labels
/// as API filter values or to change the original audit data.
const auditActions = <String, String>{
  'user.created': 'Cuenta creada',
  'user.updated': 'Cuenta modificada',
  'user.profile_changed': 'Perfil modificado',
  'auth.login': 'Inicio de sesión',
  'auth.logout': 'Cierre de sesión',
  'auth.password_changed': 'Contraseña cambiada',
  'auth.password_reset': 'Contraseña restablecida',
  'auth.sessions_revoked': 'Sesiones revocadas',
  'worker.sectors_assigned': 'Asignación de sectores',
  'sector.created': 'Territorio creado',
  'sector.updated': 'Territorio modificado',
  'institution.updated': 'Configuración modificada',
  'institution.logo_updated': 'Logotipo actualizado',
  'institution.logo_removed': 'Logotipo retirado',
  'catalog.created': 'Elemento de catálogo creado',
  'catalog.updated': 'Elemento de catálogo modificado',
  'property.created': 'Registro inicial del inmueble',
  'property.updated': 'Ficha del inmueble actualizada',
  'property.status': 'Cambio de estado del inmueble',
  'property.consent': 'Permisos de compartir modificados',
  'property.consent_revoked': 'Permisos de compartir revocados',
  'property.link_requested': 'Solicitud de vínculo',
  'property.link_decided': 'Vínculo revisado',
  'property.duplicate_resolved': 'Duplicado resuelto',
  'space.created': 'Espacio registrado',
  'space.updated': 'Espacio actualizado',
  'space.archived': 'Espacio archivado',
  'tutorial.completed': 'Tutorial completado',
  'point.created': 'Punto de agua registrado',
  'point.updated': 'Punto de agua actualizado',
  'prevention.reviewed': 'Revisión preventiva realizada',
  'inspection.assigned': 'Inspección asignada',
  'inspection.reassigned': 'Inspección reasignada',
  'inspection.started': 'Inspección iniciada',
  'inspection.point_observed': 'Punto de agua revisado en campo',
  'inspection.finished': 'Inspección finalizada',
  'inspection.task_created': 'Hallazgo y seguimiento registrados',
  'inspection.task_done': 'Acción de seguimiento realizada',
  'inspection.task_verified': 'Seguimiento verificado',
  'inspection.task_reopened': 'Seguimiento reabierto',
  'inspection.task_reassigned': 'Seguimiento reasignado',
  'campaign.create': 'Campaña creada',
  'campaign.edit': 'Planificación de campaña modificada',
  'campaign.targets': 'Padrón de campaña ajustado',
  'campaign.assign': 'Responsables de campaña asignados',
  'campaign.transition': 'Estado de campaña modificado',
  'campaign.result': 'Resultado de intervención registrado',
  'campaign.correct': 'Resultado de intervención rectificado',
  'case.aggregate_export': 'Estadísticas de casos exportadas',
  'report.exported': 'Reporte exportado',
};

const auditEntities = <String, String>{
  'user': 'Usuario',
  'property': 'Inmueble',
  'sector': 'Territorio',
  'institution': 'Institución',
  'catalog': 'Catálogo',
  'campaign': 'Campaña',
  'export': 'Exportación',
};

String auditActionLabel(dynamic value) =>
    auditActions[value] ?? 'Operación registrada';
String auditEntityLabel(dynamic value) =>
    auditEntities[value] ?? 'Registro del sistema';
String inspectionActionLabel(dynamic value) =>
    auditActionLabel('inspection.$value');
String campaignActionLabel(dynamic value) =>
    auditActionLabel('campaign.$value');

const _caseActions = {
  'created': 'Reporte registrado',
  'review': 'Revisión iniciada',
  'correct': 'Cantidad corregida',
  'verify': 'Cantidad validada',
  'discard': 'Reporte descartado',
  'followup': 'Seguimiento asignado',
  'close': 'Seguimiento cerrado',
  'reopen': 'Seguimiento reabierto',
};
String caseEventLabel(dynamic value) =>
    _caseActions[value] ?? 'Actualización registrada';

String targetModeLabel(dynamic value) =>
    const {
      'sector': 'Por sector',
      'sectors': 'Por sectores',
      'individual': 'Selección individual',
      'perimeter': 'Por perímetro',
      'remove': 'Retiro del padrón',
    }[value] ??
    'Ajuste del padrón';

const roleLabels = <String, String>{
  'admin': 'Administrador',
  'worker': 'Trabajador',
  'citizen': 'Ciudadano',
  'system': 'Sistema',
};

const catalogLabels = <String, String>{
  'property_type': 'Tipos de inmueble',
  'space_type': 'Espacios',
  'water_point_type': 'Puntos de agua',
  'education': 'Textos educativos',
  'recommendation': 'Recomendaciones',
};

const reportLabels = <String, String>{
  'homes': 'Viviendas',
  'points': 'Puntos de agua',
  'inspections': 'Inspecciones',
  'followups': 'Correcciones y seguimientos',
  'workers': 'Supervisión de personal',
  'campaigns': 'Campañas y rondas',
  'cases': 'Casos de dengue',
};

const _states = <String, String>{
  'active': 'Activo',
  'inactive': 'Inactivo',
  'archived': 'Archivado',
  'pending': 'Pendiente',
  'risk': 'En riesgo',
  'protected': 'Protegido',
  'eliminated': 'Eliminado',
  'not_evaluated': 'Sin evaluar',
  'no_points': 'Sin puntos identificados',
  'approved': 'Aprobado',
  'rejected': 'Rechazado',
  'revoked': 'Revocado',
  'scheduled': 'Programada',
  'in_progress': 'En ejecución',
  'completed': 'Finalizada',
  'partial': 'Parcial',
  'closed': 'Cerrada',
  'denied': 'Ingreso no autorizado',
  'uninhabited': 'Deshabitada',
  'rescheduled': 'Reprogramada',
  'done': 'Realizada',
  'verified': 'Verificada',
  'reopened': 'Reabierta',
  'performed': 'Realizada',
  'not_performed': 'No realizada',
  'draft': 'Borrador',
  'cancelled': 'Cancelada',
  'outside': 'Fuera de campaña',
  'removed': 'Retirada del padrón',
  'reported': 'Reportado',
  'pending_reverification': 'Pendiente de volver a verificar',
  'unverified': 'Sin verificar',
  'reviewing': 'En revisión',
  'discarded': 'Descartado',
};

/// Used for audit snapshots, whose status context may differ between modules.
String auditStatusLabel(dynamic value, dynamic action) {
  if (action == 'inspection.finished' && value == 'completed') {
    return 'Realizada';
  }
  if (action == 'point.created' || action == 'point.updated') {
    if (value == 'pending') return 'Pendiente de evaluar';
  }
  return _states[value] ?? 'Estado no reconocido';
}

const _fieldLabels = <String, String>{
  'id': 'Identificador',
  'name': 'Nombre',
  'email': 'Correo electrónico',
  'phone': 'Teléfono',
  'password': 'Contraseña',
  'current_password': 'Contraseña actual',
  'new_password': 'Nueva contraseña',
  'role': 'Rol',
  'active': 'Activo',
  'must_change_password': 'Debe cambiar contraseña',
  'case_access': 'Acceso a casos',
  'case_verify': 'Permiso de validación sanitaria',
  'email_changed': 'Correo modificado',
  'phone_changed': 'Teléfono modificado',
  'sector_id': 'ID de sector',
  'sector_ids': 'Sectores (ID)',
  'worker_id': 'ID de trabajador',
  'worker_ids': 'Trabajadores (ID)',
  'property_id': 'ID de inmueble',
  'property_ids': 'Inmuebles (ID)',
  'property_type_id': 'ID de tipo de inmueble',
  'space_id': 'ID de espacio',
  'space_ids': 'Espacios (ID)',
  'type_id': 'ID de categoría',
  'point_id': 'ID de punto de agua',
  'point_version': 'Versión del punto',
  'visit_id': 'ID de visita',
  'inspection_id': 'ID de inspección',
  'next_visit_id': 'ID de visita posterior',
  'followup_visit_id': 'ID de visita de seguimiento',
  'task_id': 'ID de tarea',
  'task_ids': 'Tareas (ID)',
  'review_id': 'ID de revisión',
  'home_review_id': 'ID de revisión preventiva',
  'link_id': 'ID de vínculo',
  'duplicate_of_id': 'ID del inmueble coincidente',
  'parent_id': 'ID de territorio superior',
  'executor_id': 'ID de ejecutor',
  'status': 'Estado',
  'floors': 'Pisos',
  'floor': 'Piso',
  'version': 'Versión',
  'share_location': 'Compartir ubicación',
  'share_prevention': 'Compartir estado preventivo',
  'share_campaign': 'Compartir avance de fumigación',
  'share_prevention_details': 'Compartir detalle preventivo',
  'share_verification': 'Compartir verificaciones de campo',
  'no_points': 'Sin puntos identificados',
  'counts': 'Conteos de puntos',
  'pending': 'Pendientes',
  'risk': 'En riesgo',
  'protected': 'Protegidos',
  'eliminated': 'Eliminados',
  'schedule_date': 'Fecha programada',
  'due_date': 'Fecha límite',
  'start_date': 'Fecha de inicio',
  'end_date': 'Fecha de fin',
  'next_date': 'Próxima fecha',
  'executed_at': 'Fecha de intervención',
  'date_from': 'Desde',
  'date_to': 'Hasta',
  'diagnosis_date': 'Fecha de diagnóstico comunicado',
  'quantity': 'Cantidad declarada',
  'verified': 'Cantidad verificada',
  'locality': 'Localidad',
  'contact': 'Contacto',
  'timezone': 'Zona horaria',
  'map_lat': 'Latitud del mapa',
  'map_lng': 'Longitud del mapa',
  'map_zoom': 'Zoom del mapa',
  'territory_labels': 'Niveles territoriales',
  'review_days': 'Intervalo de revisión (días)',
  'case_threshold': 'Umbral de casos',
  'has_logo': 'Logotipo presente',
  'size_bytes': 'Tamaño en bytes',
  'code': 'Código',
  'kind': 'Tipo',
  'boundary': 'Perímetro',
  'type': 'Tipo',
  'coordinates': 'Coordenadas',
  'category': 'Categoría',
  'label': 'Etiqueta',
  'description': 'Descripción',
  'sort_order': 'Orden',
  'format': 'Formato',
  'report': 'Reporte',
  'reason': 'Motivo',
  'notes': 'Observaciones',
  'note': 'Nota',
  'announcement': 'Aviso',
  'rounds': 'Rondas',
  'round_id': 'ID de ronda',
  'number': 'Número',
  'mode': 'Modalidad',
  'address': 'Dirección',
  'reference': 'Referencia',
  'latitude': 'Latitud',
  'longitude': 'Longitud',
  'location_source': 'Origen de la ubicación',
  'request_id': 'Identificador de solicitud',
  'inventory_revision': 'Versión de inventario',
  'spaces': 'Espacios',
  'source': 'Fuente',
  'responsibility': 'Responsabilidad',
  'finding': 'Hallazgo',
  'recommendation': 'Recomendación',
  'action_note': 'Motivo del cambio',
  'photo': 'Fotografía',
  'content_type': 'Tipo de archivo',
  'base64_data': 'Contenido de archivo',
  'privacy_ack': 'Aceptación del aviso de privacidad',
  'duplicate_ack': 'Confirmación de coincidencia',
  'diagnosis_declared': 'Confirmación de diagnóstico comunicado',
  'limit': 'Límite',
  'offset': 'Página de resultados',
  'search': 'Búsqueda',
  'layer': 'Capa',
  'assignments': 'Asignaciones',
  'demo': 'Datos de demostración',
  'verification_status': 'Estado de verificación',
  'verification_source': 'Fuente de validación',
};

String fieldLabel(String key) => _fieldLabels[key] ?? 'Campo adicional';

/// A localized, read-only rendering of audit snapshots. Original free text,
/// identifiers, numbers and coordinates are preserved rather than translated.
String auditSnapshotText(dynamic snapshot, dynamic action) {
  final lines = <String>[];
  void render(dynamic data, String indent, [String? field]) {
    if (data is Map) {
      for (final entry in data.entries) {
        final key = '${entry.key}';
        final value = entry.value;
        if (value is Map || value is List) {
          lines.add('$indent${fieldLabel(key)}:');
          render(value, '$indent  ', key);
        } else {
          lines.add(
            '$indent${fieldLabel(key)}: ${_snapshotValue(key, value, action)}',
          );
        }
      }
    } else if (data is List) {
      if (data.isEmpty) lines.add('$indent—');
      for (final item in data) {
        if (item is Map || item is List) {
          lines.add('$indent•');
          render(item, '$indent  ', field);
        } else {
          lines.add('$indent• ${_snapshotValue(field ?? '', item, action)}');
        }
      }
    }
  }

  render(snapshot, '');
  return lines.isEmpty ? 'Sin detalles registrados' : lines.join('\n');
}

String _snapshotValue(String key, dynamic value, dynamic action) {
  if (value == null || value == '') return '—';
  if (value is bool) return value ? 'Sí' : 'No';
  return switch (key) {
    'status' => auditStatusLabel(value, action),
    'role' => roleLabels[value] ?? 'Rol no reconocido',
    'category' => catalogLabels[value] ?? 'Categoría no reconocida',
    'report' => reportLabels[value] ?? 'Reporte del sistema',
    'format' =>
      const {'pdf': 'PDF', 'xlsx': 'Excel', 'csv': 'CSV'}[value] ?? 'Archivo',
    'mode' => targetModeLabel(value),
    'location_source' =>
      const {'gps': 'GPS', 'manual': 'Manual'}[value] ?? 'Origen no reconocido',
    'source' || 'verification_source' =>
      const {
            'household': 'Declaración del hogar',
            'health_professional': 'Profesional de salud',
            'authorized_record': 'Registro autorizado',
          }[value] ??
          'Fuente no reconocida',
    'responsibility' =>
      const {
            'household': 'Hogar vinculado',
            'worker': 'Trabajador asignado',
          }[value] ??
          'Responsable no reconocido',
    'verification_status' => auditStatusLabel(value, action),
    'type' when value == 'Polygon' => 'Polígono',
    _ => '$value',
  };
}
