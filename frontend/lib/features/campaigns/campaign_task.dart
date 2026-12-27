import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../prevention/home_prevention.dart' show Pagination;
import '../inspections/inspection_forms.dart';
import 'campaign_api.dart';
import 'campaign_status.dart';

String eventName(dynamic kind) =>
    const {
      'create': 'Creación de campaña',
      'edit': 'Edición de planificación',
      'targets': 'Ajuste del padrón',
      'assign': 'Asignación de responsables',
      'transition': 'Cambio de estado de campaña',
      'result': 'Resultado de intervención',
      'correct': 'Rectificación de resultado',
    }[kind] ??
    '$kind';

class CampaignHistoryPage extends StatefulWidget {
  const CampaignHistoryPage({
    super.key,
    required this.service,
    required this.id,
    this.task = false,
  });
  final CampaignApi service;
  final String id;
  final bool task;
  @override
  State<CampaignHistoryPage> createState() => _CampaignHistoryPageState();
}

class _CampaignHistoryPageState extends State<CampaignHistoryPage> {
  int offset = 0;
  late Future<List<Json>> events = widget.service.history(
    widget.id,
    widget.task,
    offset,
  );
  void refresh() => setState(() {
    events = widget.service.history(widget.id, widget.task, offset);
  });
  Future<void> photo(String id) async {
    try {
      final data = await widget.service.evidence(id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Evidencia no clínica'),
          content: Image.memory(
            base64Decode(data['base64_data'] as String),
            fit: BoxFit.contain,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) notifyUser(context, errorMessage(e));
    }
  }

  String state(dynamic value) => widget.task
      ? interventionLabel(value)
      : campaignStates.containsKey(value)
      ? campaignLabel(value)
      : interventionLabel(value);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.task ? 'Historial de intervención' : 'Historial de campaña',
      ),
    ),
    body: AsyncPanel(
      future: events,
      retry: refresh,
      builder: (items) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (items.isEmpty) const EmptyBox('No hay eventos en esta página.'),
          for (final e in items)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    eventName(e['kind']),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    '${e['actor']} · ${roleLabel('${e['actor_role']}')} · ${e['occurred_at_local'] ?? e['occurred_at']}',
                  ),
                  if (e['after']?['status'] != null)
                    Text(
                      '${e['before']?['status'] == null ? '' : '${state(e['before']['status'])} → '}${state(e['after']['status'])}',
                    ),
                  if (e['after']?['next_date'] != null)
                    Text('Próxima fecha: ${e['after']['next_date']}'),
                  if (e['after']?['unfinished_tasks'] != null)
                    Text(
                      'Tareas no realizadas: ${e['after']['unfinished_tasks']}',
                    ),
                  if (e['after']?['property_ids'] is List)
                    Text(
                      'Viviendas ajustadas: ${(e['after']['property_ids'] as List).length} · ${e['after']['mode']}',
                    ),
                  if (e['after']?['task_ids'] is List)
                    Text(
                      'Tareas reasignadas: ${(e['after']['task_ids'] as List).length}',
                    ),
                  if ('${e['note'] ?? ''}'.isNotEmpty) Text('${e['note']}'),
                  if (e['has_photo'] == true)
                    TextButton.icon(
                      onPressed: () => photo(e['id'] as String),
                      icon: const Icon(Icons.image_outlined),
                      label: const Text('Ver evidencia'),
                    ),
                ],
              ),
            ),
          Pagination(
            offset: offset,
            count: items.length,
            change: (v) {
              offset = v;
              refresh();
            },
          ),
        ],
      ),
    ),
  );
}

class CampaignTaskPage extends StatefulWidget {
  const CampaignTaskPage({super.key, required this.service, required this.id});
  final CampaignApi service;
  final String id;
  @override
  State<CampaignTaskPage> createState() => _CampaignTaskPageState();
}

class _CampaignTaskPageState extends State<CampaignTaskPage> {
  late Future<Json> data = widget.service.task(widget.id);
  void refresh() => setState(() {
    data = widget.service.task(widget.id);
  });
  Future<void> result(Json t) async {
    final saved = await commandForm(
      context,
      title: 'Registrar intervención',
      submitLabel: 'Guardar resultado',
      description: 'Registra el resultado real de la visita. Una vivienda cerrada, parcial o reprogramada no cuenta como fumigada. No adjuntes datos clínicos, fotografías de personas ni documentos de identidad.',
      evidence: true,
      fields: [
        CommandField(
          'status',
          'Resultado',
          initial: 'performed',
          options: {
            for (final e in interventionStates.entries)
              if (!['pending', 'outside', 'removed'].contains(e.key))
                e.key: e.value,
          },
        ),
        const CommandField(
          'note',
          'Incidencia u observación (obligatoria si no se realiza)',
          required: false,
          lines: 3,
        ),
        const CommandField(
          'next_date',
          'Próxima fecha (si se reprograma)',
          required: false,
          date: true,
        ),
      ],
      onSubmit: (body) => widget.service.taskCommand(widget.id, 'result', {
        ...body,
        'version': t['version'],
      }),
    );
    if (mounted && saved == true) refresh();
  }

  Future<void> correct(Json t) async {
    final saved = await commandForm(
      context,
      title: 'Rectificar resultado',
      submitLabel: 'Volver a pendiente',
      description: 'Se invalida el resultado vigente y se conserva el intento, su ejecutor y evidencia en el historial.',
      fields: const [
        CommandField('reason', 'Motivo de rectificación', lines: 3),
      ],
      onSubmit: (body) => widget.service.taskCommand(widget.id, 'correct', {
        ...body,
        'version': t['version'],
      }),
    );
    if (mounted && saved == true) refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Ficha de intervención'),
      actions: [
        IconButton(
          tooltip: 'Actualizar',
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: AsyncPanel(
            future: data,
            retry: refresh,
            builder: (t) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeading('${t['code']}', '${t['address']} · ${t['sector']}'),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${t['round']}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text('Jornada prevista: ${t['schedule_date']}'),
                      InterventionBadge(
                        t['active'] == true ? t['status'] : 'removed',
                      ),
                      if (t['next_date'] != null)
                        Text('Próxima visita: ${t['next_date']}'),
                      Text(
                        'Responsables: ${jsonList(t['assignees']).map((w) => w['name']).join(', ').isEmpty ? 'Sin asignar' : jsonList(t['assignees']).map((w) => w['name']).join(', ')}',
                      ),
                      if (t['executor'] != null)
                        Text(
                          'Ejecutor: ${t['executor']} · ${t['executed_at_local'] ?? t['executed_at']}',
                        ),
                      if (t['not_yet_due'] == true)
                        const Text('La jornada todavía no ha llegado.'),
                      if (t['location_changed'] == true)
                        const Text(
                          'La ubicación o estado del inmueble cambió desde la selección. Requiere revisión administrativa.',
                        ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (t['can_record'] == true)
                            FilledButton.icon(
                              onPressed: () => result(t),
                              icon: const Icon(Icons.fact_check_outlined),
                              label: const Text('Registrar resultado'),
                            ),
                          if (t['can_correct'] == true)
                            OutlinedButton.icon(
                              onPressed: () => correct(t),
                              icon: const Icon(Icons.undo),
                              label: const Text('Rectificar'),
                            ),
                          OutlinedButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => CampaignHistoryPage(
                                  service: widget.service,
                                  id: widget.id,
                                  task: true,
                                ),
                              ),
                            ),
                            icon: const Icon(Icons.history),
                            label: const Text('Historial de intentos'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Panel(
                  child: Text(
                    'El resultado de fumigación es independiente del inventario de agua, las inspecciones y los reportes de dengue.',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
