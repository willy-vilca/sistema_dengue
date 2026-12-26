import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/components.dart';

const actionLabels = {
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
};

class AuditPage extends StatefulWidget {
  const AuditPage({super.key, required this.api});
  final ApiClient api;
  @override
  State<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<AuditPage> {
  String action = '';
  int offset = 0;
  late Future<List<Json>> future;
  @override
  void initState() {
    super.initState();
    future = load();
  }

  Future<List<Json>> load() => widget.api.list(
    '/admin/audit',
    query: {
      'limit': '30',
      'offset': '$offset',
      if (action.isNotEmpty) 'action': action,
    },
  );
  void refresh() => setState(() {
    future = load();
  });
  String timestamp(String value) {
    final d = DateTime.tryParse(value)?.toLocal();
    if (d == null) return value;
    String p(int x) => x.toString().padLeft(2, '0');
    return '${p(d.day)}/${p(d.month)}/${d.year} ${p(d.hour)}:${p(d.minute)}';
  }

  String eventTimestamp(Json e) {
    final local = e['occurred_at_local'] as String?;
    if (local != null && local.isNotEmpty) {
      return "$local (${e['timezone']})";
    }
    return timestamp(e['occurred_at'] as String);
  }

  void detail(Json e) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(actionLabels[e['action']] ?? e['action'] as String),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Fecha y hora: ${eventTimestamp(e)}'),
              Text('Actor: ${e['actor_id'] ?? 'Sistema'}'),
              Text('Rol: ${roleLabel(e['actor_role'] as String)}'),
              Text('Entidad: ${e['entity']} · ${e['entity_id']}'),
              if (e['reason'] != null) Text('Motivo: ${e['reason']}'),
              if (e['before'] != null) ...[
                const SizedBox(height: 12),
                const Text(
                  'Antes',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SelectableText(
                  const JsonEncoder.withIndent('  ').convert(e['before']),
                ),
              ],
              if (e['after'] != null) ...[
                const SizedBox(height: 12),
                const Text(
                  'Después',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SelectableText(
                  const JsonEncoder.withIndent('  ').convert(e['after']),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cerrar'),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeading(
        'Auditoría',
        'Historial de operaciones relevantes.',
        action: OutlinedButton.icon(
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Actualizar'),
        ),
      ),
      Panel(
        child: DropdownButtonFormField<String>(
          initialValue: action,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Filtrar por acción'),
          items: [
            const DropdownMenuItem(
              value: '',
              child: Text('Todas las operaciones'),
            ),
            for (final a in actionLabels.entries)
              DropdownMenuItem(
                value: a.key,
                child: Text(a.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            action = v ?? '';
            offset = 0;
            refresh();
          },
        ),
      ),
      const SizedBox(height: 16),
      AsyncPanel(
        future: future,
        retry: refresh,
        builder: (items) => Column(
          children: [
            if (items.isEmpty) const EmptyBox('No se encontraron eventos.'),
            for (final e in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  padding: const EdgeInsets.all(8),
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.history)),
                    title: Text(
                      actionLabels[e['action']] ?? e['action'] as String,
                    ),
                    subtitle: Text(
                      '${eventTimestamp(e)} · ${roleLabel(e['actor_role'] as String)}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => detail(e),
                  ),
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Anterior',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: offset > 0
                      ? () {
                          offset -= 30;
                          refresh();
                        }
                      : null,
                ),
                Text('Página ${offset ~/ 30 + 1}'),
                IconButton(
                  tooltip: 'Siguiente',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: items.length == 30
                      ? () {
                          offset += 30;
                          refresh();
                        }
                      : null,
                ),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}
