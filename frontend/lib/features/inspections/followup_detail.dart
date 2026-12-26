import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../prevention/home_prevention.dart';
import 'inspection_api.dart';
import 'inspection_forms.dart';
import 'inspection_history.dart';
import 'inspection_status.dart';

Future<bool?> assignActivity(
  BuildContext context,
  InspectionApi service,
  String property, {
  Json? existing,
  bool task = false,
}) async {
  try {
    final workers = await service.workers(property);
    if (!context.mounted) return false;
    if (workers.isEmpty) {
      notifyUser(
        context,
        'No hay trabajadores activos asignados a este sector. Configura sus sectores primero.',
      );
      return false;
    }
    final options = {for (final w in workers) '${w['id']}': '${w['name']}'};
    final current = '${existing?['worker_id'] ?? ''}';
    return await commandForm(
      context,
      title: existing == null
          ? 'Programar visita'
          : task
          ? 'Reasignar seguimiento'
          : 'Reasignar visita',
      submitLabel: existing == null ? 'Programar visita' : 'Guardar asignación',
      description: 'Selecciona un trabajador autorizado para este inmueble.',
      fields: [
        CommandField(
          'worker_id',
          'Trabajador',
          options: options,
          initial: options.containsKey(current) ? current : options.keys.first,
        ),
        CommandField(
          task ? 'due_date' : 'schedule_date',
          task ? 'Fecha límite' : 'Fecha de visita',
          date: true,
          initial:
              '${existing?[task ? 'due_date' : 'schedule_date'] ?? isoDate(DateTime.now())}',
        ),
        CommandField(
          'note',
          existing == null ? 'Observación de agenda' : 'Motivo de reasignación',
          required: existing != null,
          lines: 3,
        ),
      ],
      onSubmit: (body) async {
        if (existing == null) {
          await service.create({...body, 'property_id': property});
        } else if (task) {
          await service.taskCommand('${existing['id']}', 'assignment', {
            ...body,
            'version': existing['version'],
          }, method: 'PUT');
        } else {
          await service.visitCommand('${existing['id']}', 'assignment', {
            ...body,
            'version': existing['version'],
          }, method: 'PUT');
        }
      },
    );
  } catch (e) {
    if (context.mounted) notifyUser(context, errorMessage(e));
    return false;
  }
}

Future<void> openFollowup(
  BuildContext context,
  InspectionApi service,
  String role,
  String id,
) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    builder: (_) => FollowupDetailPage(service: service, role: role, id: id),
  ),
);

class FollowupDetailPage extends StatefulWidget {
  const FollowupDetailPage({
    super.key,
    required this.service,
    required this.role,
    required this.id,
  });
  final InspectionApi service;
  final String role, id;
  @override
  State<FollowupDetailPage> createState() => _FollowupDetailPageState();
}

class _FollowupDetailPageState extends State<FollowupDetailPage> {
  late Future<Json> data = widget.service.task(widget.id);
  void refresh() => setState(() {
    data = widget.service.task(widget.id);
  });
  Future<void> transition(Json task, String status) async {
    final ok = await commandForm(
      context,
      title: status == 'done'
          ? 'Registrar corrección'
          : status == 'verified'
          ? 'Verificar corrección'
          : 'Reabrir seguimiento',
      submitLabel: status == 'done'
          ? 'Registrar realizado'
          : status == 'verified'
          ? 'Confirmar verificación'
          : 'Reabrir seguimiento',
      description: status == 'verified'
          ? 'Confirma la acción preventiva observada. No certifica ausencia de dengue.'
          : 'Describe lo realizado o el motivo de la reapertura.',
      evidence: true,
      fields: [
        const CommandField('note', 'Acción o motivo', lines: 3),
        if (status == 'reopened')
          const CommandField(
            'next_date',
            'Nueva visita (opcional)',
            date: true,
            required: false,
          ),
      ],
      onSubmit: (body) => widget.service.taskCommand(widget.id, 'transition', {
        ...body,
        'status': status,
        'version': task['version'],
      }),
    );
    if (ok == true && mounted) refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Seguimiento preventivo'),
      actions: [
        IconButton(
          tooltip: 'Actualizar seguimiento',
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: AsyncPanel(
      future: data,
      retry: refresh,
      builder: (task) => SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 940),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeading(
                  '${task['finding']}',
                  '${task['code']} · ${task['address']}',
                ),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TaskBadge(task['status']),
                      if (task['overdue'] == true)
                        const Text(
                          'Fecha límite vencida',
                          style: TextStyle(color: Colors.red),
                        ),
                      const SizedBox(height: 10),
                      Text(
                        'Acción recomendada',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text('${task['recommendation']}'),
                      const SizedBox(height: 8),
                      Text(
                        'Responsable: ${responsibilityLabels[task['responsibility']]}',
                      ),
                      Text('Trabajador: ${task['worker']}'),
                      Text('Fecha límite: ${displayDate(task['due_date'])}'),
                      if (task['point'] != null)
                        Text('Punto: ${task['point']}'),
                      if (task['followup_visit_id'] != null)
                        const Text(
                          'Se programó una visita posterior. Consúltala en el listado de visitas.',
                        ),
                      if (task['visit_finished'] != true)
                        const Text(
                          'Pendiente de finalizar la visita de origen.',
                        ),
                    ],
                  ),
                ),
                Panel(
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      if (task['can_report'] == true &&
                          ['pending', 'reopened'].contains(task['status']))
                        FilledButton.icon(
                          onPressed: () => transition(task, 'done'),
                          icon: const Icon(Icons.check),
                          label: const Text('Registrar corrección'),
                        ),
                      if (task['can_verify'] == true &&
                          task['status'] == 'done')
                        FilledButton.icon(
                          onPressed: () => transition(task, 'verified'),
                          icon: const Icon(Icons.verified_outlined),
                          label: const Text('Verificar corrección'),
                        ),
                      if (task['can_verify'] == true &&
                          ['done', 'verified'].contains(task['status']))
                        OutlinedButton.icon(
                          onPressed: () => transition(task, 'reopened'),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Reabrir seguimiento'),
                        ),
                      if (widget.role == 'admin' &&
                          task['status'] != 'verified')
                        OutlinedButton.icon(
                          onPressed: () async {
                            if (await assignActivity(
                                      context,
                                      widget.service,
                                      '${task['property_id']}',
                                      existing: task,
                                      task: true,
                                    ) ==
                                    true &&
                                mounted) {
                              refresh();
                            }
                          },
                          icon: const Icon(Icons.person_add_alt),
                          label: const Text('Reasignar'),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => InspectionHistoryPage(
                              service: widget.service,
                              id: widget.id,
                              task: true,
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.history),
                        label: const Text('Historial de correcciones'),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => HomePreventionPage(
                                api: widget.service.api,
                                id: '${task['property_id']}',
                              ),
                            ),
                          );
                          if (mounted) refresh();
                        },
                        icon: const Icon(Icons.water_drop_outlined),
                        label: const Text('Ver inventario de agua'),
                      ),
                    ],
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
