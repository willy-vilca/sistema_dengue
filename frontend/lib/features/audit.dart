import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/components.dart';
import 'reporting/report_filters.dart' show DateFilter;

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
  'report.exported': 'Reporte exportado',
};

class AuditPage extends StatefulWidget {
  const AuditPage({super.key, required this.api});
  final ApiClient api;
  @override
  State<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<AuditPage> {
  String action = '';
  final actionInput = TextEditingController();
  final actorInput = TextEditingController();
  final entityInput = TextEditingController();
  final idInput = TextEditingController();
  String actor = '', entity = '', entityId = '';
  String? from, to, appliedFrom, appliedTo;

  @override
  void dispose() {
    actionInput.dispose();
    actorInput.dispose();
    entityInput.dispose();
    idInput.dispose();
    super.dispose();
  }

  void apply() {
    if (from != null && to != null && from!.compareTo(to!) > 0) {
      notifyUser(context, 'La fecha inicial debe ser anterior a la final.');
      return;
    }
    action = actionInput.text.trim();
    actor = actorInput.text.trim();
    entity = entityInput.text.trim();
    entityId = idInput.text.trim();
    appliedFrom = from;
    appliedTo = to;
    offset = 0;
    refresh();
  }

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
      if (actor.isNotEmpty) 'actor': actor,
      if (entity.isNotEmpty) 'entity': entity,
      if (entityId.isNotEmpty) 'entity_id': entityId,
      'date_from': ?appliedFrom,
      'date_to': ?appliedTo,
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
              Text('Actor: ${e['actor_name'] ?? e['actor_id'] ?? 'Sistema'}'),
              Text('ID del actor: ${e['actor_id'] ?? 'Sistema'}'),
              Text('Fuente: ${e['source'] ?? 'Cuenta autenticada'}'),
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: actionInput,
              decoration: const InputDecoration(
                labelText: 'Código de acción (opcional)',
                hintText: 'report.exported, user.updated',
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                for (final entry in actionLabels.entries.take(5))
                  ActionChip(
                    label: Text(entry.value),
                    onPressed: () {
                      actionInput.text = entry.key;
                      apply();
                    },
                  ),
                ActionChip(
                  label: const Text('Exportaciones'),
                  onPressed: () {
                    actionInput.text = 'report.exported';
                    apply();
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: actorInput,
              decoration: const InputDecoration(
                labelText: 'Actor (nombre o ID)',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: entityInput,
              decoration: const InputDecoration(
                labelText: 'Entidad (tipo)',
                hintText: 'user, property, export',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: idInput,
              decoration: const InputDecoration(labelText: 'ID de entidad'),
            ),
            const SizedBox(height: 8),
            DateFilter(
              label: 'Desde',
              value: from,
              onChanged: (v) => setState(() => from = v),
            ),
            DateFilter(
              label: 'Hasta',
              value: to,
              onChanged: (v) => setState(() => to = v),
            ),
            Wrap(
              spacing: 10,
              children: [
                FilledButton.icon(
                  onPressed: apply,
                  icon: const Icon(Icons.filter_alt_outlined),
                  label: const Text('Buscar eventos'),
                ),
                TextButton(
                  onPressed: () {
                    actionInput.clear();
                    actorInput.clear();
                    entityInput.clear();
                    idInput.clear();
                    setState(() {
                      from = to = null;
                    });
                    apply();
                  },
                  child: const Text('Limpiar'),
                ),
              ],
            ),
            const Text(
              'La auditoría general no incluye información sanitaria restringida.',
            ),
          ],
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
                      '${eventTimestamp(e)} · ${e['actor_name'] ?? roleLabel(e['actor_role'] as String)}',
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
