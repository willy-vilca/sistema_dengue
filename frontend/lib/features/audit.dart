import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/components.dart';
import '../core/record_labels.dart';
import 'reporting/report_filters.dart' show DateFilter;

class AuditPage extends StatefulWidget {
  const AuditPage({super.key, required this.api});
  final ApiClient api;
  @override
  State<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<AuditPage> {
  String action = '';
  final actorInput = TextEditingController();
  final idInput = TextEditingController();
  String actionInput = '', entityInput = '';
  String actor = '', entity = '', entityId = '';
  String? from, to, appliedFrom, appliedTo;

  @override
  void dispose() {
    actorInput.dispose();
    idInput.dispose();
    super.dispose();
  }

  void apply() {
    if (from != null && to != null && from!.compareTo(to!) > 0) {
      notifyUser(context, 'La fecha inicial debe ser anterior a la final.');
      return;
    }
    action = actionInput;
    actor = actorInput.text.trim();
    entity = entityInput;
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
      'limit': '$recordFetchSize',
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
      title: Text(auditActionLabel(e['action'])),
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
              Text('Entidad: ${auditEntityLabel(e['entity'])} · ${e['entity_id']}'),
              if (e['reason'] != null) Text('Motivo: ${e['reason']}'),
              if (e['before'] != null) ...[
                const SizedBox(height: 12),
                const Text(
                  'Antes',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SelectableText(
                  auditSnapshotText(e['before'], e['action']),
                ),
              ],
              if (e['after'] != null) ...[
                const SizedBox(height: 12),
                const Text(
                  'Después',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SelectableText(
                  auditSnapshotText(e['after'], e['action']),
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
            DropdownButtonFormField<String>(
              key: ValueKey('audit-action-$actionInput'),
              initialValue: actionInput,
              isExpanded: true,
              menuMaxHeight: 350,
              decoration: const InputDecoration(
                labelText: 'Tipo de acción',
              ),
              items: [
                const DropdownMenuItem(value: '', child: Text('Todas las acciones')),
                for (final entry in auditActions.entries)
                  DropdownMenuItem(
                    value: entry.key,
                    child: Text(entry.value, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (value) => setState(() => actionInput = value ?? ''),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: actorInput,
              decoration: const InputDecoration(
                labelText: 'Actor (nombre o ID)',
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: ValueKey('audit-entity-$entityInput'),
              initialValue: entityInput,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Tipo de registro',
              ),
              items: [
                const DropdownMenuItem(value: '', child: Text('Todos los registros')),
                for (final entry in auditEntities.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: (value) => setState(() => entityInput = value ?? ''),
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
                    actorInput.clear();
                    idInput.clear();
                    setState(() {
                      actionInput = entityInput = '';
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
            for (final e in items.take(recordPageSize))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  padding: const EdgeInsets.all(8),
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.history)),
                    title: Text(
                      auditActionLabel(e['action']),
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
                          offset -= recordPageSize;
                          refresh();
                        }
                      : null,
                ),
                Text('Página ${offset ~/ recordPageSize + 1}'),
                IconButton(
                  tooltip: 'Siguiente',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: items.length > recordPageSize
                      ? () {
                          offset += recordPageSize;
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
