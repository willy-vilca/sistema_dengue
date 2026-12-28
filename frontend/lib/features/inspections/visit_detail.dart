import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../prevention/prevention_api.dart';
import '../prevention/prevention_status.dart';
import '../prevention/point_editor.dart';
import '../territory/property_editor.dart' show newRequestId;
import 'followup_detail.dart';
import 'inspection_api.dart';
import 'inspection_forms.dart';
import 'inspection_history.dart';
import 'inspection_status.dart';

Future<void> openVisit(
  BuildContext context,
  InspectionApi service,
  String role,
  String id,
) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    builder: (_) => VisitDetailPage(service: service, role: role, id: id),
  ),
);

class VisitBundle {
  const VisitBundle(this.visit, this.home, this.points, this.categories);
  final Json visit, home;
  final List<Json> points, categories;
}

class VisitDetailPage extends StatefulWidget {
  const VisitDetailPage({
    super.key,
    required this.service,
    required this.role,
    required this.id,
  });
  final InspectionApi service;
  final String role, id;
  @override
  State<VisitDetailPage> createState() => _VisitDetailPageState();
}

class _VisitDetailPageState extends State<VisitDetailPage> {
  late final prevention = PreventionApi(widget.service.api);
  int offset = 0;
  late Future<VisitBundle> data = load();
  Future<VisitBundle> load() async {
    final visit = await widget.service.visit(widget.id);
    final id = '${visit['property_id']}';
    final home = await prevention.detail(id);
    final points = await prevention.points(id, offset, false);
    final categories = await prevention.categories();
    return VisitBundle(visit, home, points, categories);
  }

  void refresh() => setState(() {
    data = load();
  });
  Future<void> start(Json visit) async {
    final ok = await commandForm(
      context,
      title: 'Iniciar inspección',
      submitLabel: 'Iniciar visita',
      fields: const [],
      description: 'La fecha y el responsable del inicio quedarán registrados. Confirma que estás realizando la visita.',
      onSubmit: (body) => widget.service.visitCommand(widget.id, 'start', {
        ...body,
        'version': visit['version'],
      }),
    );
    if (ok == true && mounted) refresh();
  }

  Future<void> verify(Json visit, Json point) async {
    final ok = await commandForm(
      context,
      title: 'Verificar ${point['name']}',
      submitLabel: 'Registrar verificación',
      description:
          'Estado actual: ${pointStates[point['status']]}. Confirma únicamente si coincide con lo observado en el inmueble.',
      fields: const [
        CommandField(
          'note',
          'Observación de campo (opcional)',
          required: false,
          lines: 3,
        ),
      ],
      evidence: true,
      onSubmit: (body) =>
          widget.service.visitCommand(widget.id, 'observations', {
            ...body,
            'version': visit['version'],
            'point_id': point['id'],
            'point_version': point['version'],
          }),
    );
    if (ok == true && mounted) refresh();
  }

  Future<void> editPoint(VisitBundle bundle, {Json? point}) async {
    final outerRequest = newRequestId();
    final visit = bundle.visit;
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PointEditor(
          service: prevention,
          homeId: '${visit['property_id']}',
          spaces: jsonList(bundle.home['spaces'])
              .where((s) => s['active'] == true)
              .toList(),
          categories: bundle.categories,
          existing: point,
          onSave: (body) =>
              widget.service.visitCommand(widget.id, 'observations', {
                'request_id': outerRequest,
                'version': visit['version'],
                if (point != null) ...{
                  'point_id': point['id'],
                  'point_version': point['version'],
                },
                'point': body,
              }),
        ),
      ),
    );
    if (ok == true && mounted) refresh();
  }

  Future<void> finish(VisitBundle bundle) async {
    final visit = bundle.visit;
    final ok = await commandForm(
      context,
      title: 'Registrar resultado de visita',
      submitLabel: 'Finalizar visita',
      description: 'Una visita realizada exige revisar todos los puntos y espacios. Si hubo acceso incompleto, registra una visita parcial. Si no hubo acceso, no confirmes espacios. Parcial o reprogramada requieren nueva fecha.',
      fields: [
        CommandField(
          'status',
          'Resultado',
          options: Map.of(visitStates)
            ..remove('scheduled')
            ..remove('in_progress'),
          initial: 'completed',
        ),
        const CommandField(
          'note',
          'Motivo u observación',
          required: false,
          lines: 3,
        ),
        const CommandField(
          'next_date',
          'Nueva fecha (si procede)',
          required: false,
          date: true,
        ),
      ],
      spaces: jsonList(bundle.home['spaces'])
          .where((s) => s['active'] == true)
          .toList(),
      evidence: true,
      onSubmit: (body) => widget.service.visitCommand(widget.id, 'finish', {
        ...body,
        'space_ids': body['space_ids'] ?? <String>[],
        'version': visit['version'],
      }),
    );
    if (ok == true && mounted) refresh();
  }

  Future<void> followup(VisitBundle bundle, {Json? point}) async {
    final visit = bundle.visit;
    List<Json> choices = [];
    if (point == null) {
      try {
        choices = await prevention.pointOptions(visit['property_id'] as String);
      } catch (e) {
        if (mounted) notifyUser(context, errorMessage(e));
        return;
      }
      if (!mounted) return;
    }
    final fields = <CommandField>[
      if (point == null)
        CommandField(
          'point_id',
          'Punto asociado (opcional)',
          initial: '',
          options: {
            '': 'Sin punto específico',
            for (final p in choices) '${p['id']}': '${p['name']}',
          },
          required: false,
        ),
      const CommandField('finding', 'Hallazgo', lines: 3),
      const CommandField(
        'recommendation',
        'Acción preventiva recomendada',
        lines: 3,
      ),
      const CommandField(
        'responsibility',
        'Responsable',
        initial: 'household',
        options: responsibilityLabels,
      ),
      CommandField(
        'due_date',
        'Fecha límite',
        date: true,
        initial: isoDate(DateTime.now()),
      ),
    ];
    final ok = await commandForm(
      context,
      title: 'Nuevo seguimiento',
      submitLabel: 'Registrar hallazgo',
      fields: fields,
      evidence: true,
      description: point == null
          ? 'Registra una acción preventiva que requiera atención.'
          : 'Punto: ${point['name']}',
      onSubmit: (body) => widget.service.visitCommand(widget.id, 'followups', {
        ...body,
        'point_id':
            point?['id'] ?? (body['point_id'] == '' ? null : body['point_id']),
        'version': visit['version'],
      }),
    );
    if (ok == true && mounted) refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Ficha de inspección'),
      actions: [
        IconButton(
          tooltip: 'Actualizar visita',
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: AsyncPanel(
      future: data,
      retry: refresh,
      builder: (bundle) {
        final visit = bundle.visit;
        final inProgress =
            visit['can_work'] == true && visit['status'] == 'in_progress';
        final results = jsonList(visit['results']);
        final tasks = jsonList(visit['tasks']);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHeading(
                    '${visit['code']} · ${visit['address']}',
                    '${visit['sector']} · agenda ${displayDate(visit['schedule_date'])}',
                  ),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        VisitBadge(visit['status']),
                        Text('Trabajador asignado: ${visit['worker']}'),
                        Text(
                          'Programada por: ${visit['created_by']} · ${visit['created_at_local']}',
                        ),
                        if (visit['parent_id'] != null)
                          TextButton(
                            onPressed: () => openVisit(
                              context,
                              widget.service,
                              widget.role,
                              '${visit['parent_id']}',
                            ),
                            child: const Text('Ver visita anterior'),
                          ),
                        if (visit['started_at_local'] != null)
                          Text(
                            'Inicio: ${visit['started_at_local']} · ${visit['started_by']}',
                          ),
                        if (visit['finished_at_local'] != null)
                          Text(
                            'Cierre: ${visit['finished_at_local']} · ${visit['finished_by']}',
                          ),
                        if ('${visit['note'] ?? ''}'.isNotEmpty)
                          Text('${visit['note']}'),
                        if (jsonList(visit['spaces']).isNotEmpty)
                          Text(
                            'Espacios revisados: ${jsonList(visit['spaces']).map((s) => s['name']).join(', ')}',
                          ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (visit['can_work'] == true &&
                                visit['status'] == 'scheduled')
                              FilledButton.icon(
                                onPressed: () => start(visit),
                                icon: const Icon(Icons.play_arrow),
                                label: const Text('Iniciar visita'),
                              ),
                            if (widget.role == 'admin' &&
                                openVisits.contains(visit['status']) &&
                                visit['property_active'] == true)
                              OutlinedButton.icon(
                                onPressed: () async {
                                  if (await assignActivity(
                                            context,
                                            widget.service,
                                            '${visit['property_id']}',
                                            existing: visit,
                                          ) ==
                                          true &&
                                      mounted) {
                                    refresh();
                                  }
                                },
                                icon: const Icon(Icons.person_add_alt),
                                label: const Text('Reasignar visita'),
                              ),
                            if (inProgress)
                              FilledButton.icon(
                                onPressed: () => finish(bundle),
                                icon: const Icon(
                                  Icons.assignment_turned_in_outlined,
                                ),
                                label: const Text(
                                  'Registrar resultado de visita',
                                ),
                              ),
                            OutlinedButton.icon(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => InspectionHistoryPage(
                                    service: widget.service,
                                    id: widget.id,
                                  ),
                                ),
                              ),
                              icon: const Icon(Icons.history),
                              label: const Text('Historial de visita'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Inventario actual',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Text(
                          'Compara la declaración registrada con lo que observas. Las verificaciones conservan su propia fecha y versión.',
                        ),
                        if (inProgress)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FilledButton.icon(
                              onPressed: () => editPoint(bundle),
                              icon: const Icon(Icons.add),
                              label: const Text('Nuevo punto encontrado'),
                            ),
                          ),
                        if (bundle.points.isEmpty)
                          const EmptyBox(
                            'Sin puntos activos registrados en esta página.',
                          ),
                        for (final p in bundle.points.take(recordPageSize)) ...[
                          const Divider(),
                          Text(
                            '${p['name']}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            '${p['type_label']} · ${p['space_name']} · Piso ${p['floor']}',
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              PreventionBadge(p['status'], point: true),
                              Chip(
                                label: Text(
                                  results.any(
                                        (r) =>
                                            r['point_id'] == p['id'] &&
                                            r['point_version'] == p['version'],
                                      )
                                      ? 'Revisado en esta visita'
                                      : verificationLabel(p['verification']),
                                ),
                              ),
                            ],
                          ),
                          if (inProgress)
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                if (!results.any(
                                  (r) =>
                                      r['point_id'] == p['id'] &&
                                      r['point_version'] == p['version'],
                                ))
                                  TextButton.icon(
                                    onPressed: () => verify(visit, p),
                                    icon: const Icon(Icons.verified_outlined),
                                    label: const Text('Verificar estado'),
                                  ),
                                TextButton.icon(
                                  onPressed: () => editPoint(bundle, point: p),
                                  icon: const Icon(Icons.edit_outlined),
                                  label: const Text('Corregir punto'),
                                ),
                                TextButton.icon(
                                  onPressed: () => followup(bundle, point: p),
                                  icon: const Icon(Icons.add_task),
                                  label: const Text('Registrar hallazgo'),
                                ),
                              ],
                            ),
                        ],
                        Pagination(
                          offset: offset,
                          count: bundle.points.length,
                          change: (v) {
                            offset = v;
                            refresh();
                          },
                        ),
                      ],
                    ),
                  ),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Resultados de campo',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        if (results.isEmpty)
                          const Text('Todavía no hay resultados registrados.'),
                        RecordPages<Json>(
                          items: results,
                          builder: (context, page, start) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final r in page) ...[
                                const Divider(),
                                Text(
                                  '${r['observed']['name']}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                                Text(
                                  '${r['declared'] == null ? 'Nuevo punto' : pointStates[r['declared']['status']]} → ${pointStates[r['observed']['status']]} · Versión ${r['point_version']}',
                                ),
                                Text(
                                  '${r['actor']} · ${r['occurred_at_local']}',
                                ),
                                if ('${r['note']}'.isNotEmpty)
                                  Text('${r['note']}'),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Hallazgos y seguimientos',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        if (visit['can_work'] == true &&
                            [
                              'in_progress',
                              'completed',
                              'partial',
                            ].contains(visit['status']))
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: () => followup(bundle),
                              icon: const Icon(Icons.add_task),
                              label: const Text('Nuevo seguimiento'),
                            ),
                          ),
                        if (tasks.isEmpty)
                          const Text('Sin seguimientos registrados.'),
                        RecordPages<Json>(
                          items: tasks,
                          builder: (context, page, start) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final task in page)
                                ListTile(
                                  title: Text('${task['finding']}'),
                                  subtitle: Text(
                                    '${taskLabel(task['status'])} · ${displayDate(task['due_date'])}',
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () async {
                                    await openFollowup(
                                      context,
                                      widget.service,
                                      widget.role,
                                      '${task['id']}',
                                    );
                                    if (mounted) refresh();
                                  },
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
