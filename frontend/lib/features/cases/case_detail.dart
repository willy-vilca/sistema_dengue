import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../inspections/inspection_api.dart';
import '../inspections/inspection_forms.dart';
import '../inspections/inspection_status.dart' show isoDate, visitLabel;
import 'case_api.dart';

const _sources = {
  'household': 'Declaración del hogar',
  'health_professional': 'Profesional de salud',
  'authorized_record': 'Registro autorizado',
};

class CaseDetailPage extends StatefulWidget {
  const CaseDetailPage({
    super.key,
    required this.service,
    required this.id,
    required this.staff,
    required this.verify,
  });
  final CaseApi service;
  final String id;
  final bool staff, verify;
  @override
  State<CaseDetailPage> createState() => _CaseDetailPageState();
}

class _CaseDetailPageState extends State<CaseDetailPage> {
  late Future<Json> report = widget.service.detail(widget.id);
  late Future<List<Json>> events = widget.service.history(widget.id, offset);
  int offset = 0;
  bool loadingOptions = false;
  void refresh() => setState(() {
    offset = 0;
    report = widget.service.detail(widget.id);
    events = widget.service.history(widget.id, offset);
  });

  Future<void> act(Json r, String action) async {
    final fields = <CommandField>[];
    if (action == 'correct') {
      fields.add(
        CommandField(
          'quantity',
          'Cantidad declarada correcta',
          initial: '${r['quantity']}',
        ),
      );
    }
    if (action == 'verify') {
      fields.add(
        CommandField(
          'verified',
          'Cantidad verificada (máximo ${r['quantity']})',
          initial: '${r['quantity']}',
        ),
      );
      fields.add(
        const CommandField(
          'verification_source',
          'Fuente autorizada de validación',
          initial: 'health_professional',
          options: {
            'health_professional': 'Profesional de salud',
            'authorized_record': 'Registro autorizado',
          },
        ),
      );
    }
    if (action == 'followup') {
      setState(() => loadingOptions = true);
      try {
        final home = r['property_id'] as String;
        final options = await widget.service.workers(home);
        final visits = await InspectionApi(widget.service.api)
            .visitOptions(home);
        final tasks = await InspectionApi(widget.service.api).taskOptions(home);
        if (!mounted) return;
        if (options.isEmpty) {
          notifyUser(
            context,
            'No hay trabajadores autorizados en este sector.',
          );
          return;
        }
        fields.add(
          CommandField(
            'assigned_to',
            'Trabajador autorizado',
            initial: options.first['id'] as String,
            options: {
              for (final w in options) w['id'] as String: w['name'] as String,
            },
          ),
        );
        fields.add(
          CommandField(
            'due_date',
            'Fecha de seguimiento',
            date: true,
            initial: isoDate(DateTime.now()),
          ),
        );
        fields.add(
          CommandField(
            'inspection_id',
            'Vincular visita (opcional)',
            required: false,
            options: {
              '': 'Sin vínculo',
              for (final v in visits)
                v['id'] as String:
                    '${v['schedule_date']} · ${visitLabel(v['status'])}',
            },
          ),
        );
        fields.add(
          CommandField(
            'followup_id',
            'Vincular acción preventiva (opcional)',
            required: false,
            options: {
              '': 'Sin vínculo',
              for (final v in tasks)
                v['id'] as String: '${v['due_date']} · ${v['finding']}',
            },
          ),
        );
      } catch (e) {
        if (mounted) notifyUser(context, errorMessage(e));
        return;
      } finally {
        if (mounted) setState(() => loadingOptions = false);
      }
    }
    fields.add(
      const CommandField(
        'reason',
        'Motivo (sin datos personales ni clínicos)',
        lines: 2,
      ),
    );
    if (!mounted) return;
    final done = await commandForm(
      context,
      title: caseCommandLabel(action),
      submitLabel: 'Confirmar',
      fields: fields,
      description: action == 'close'
          ? 'El cierre es administrativo, no significa recuperación clínica.'
          : action == 'verify'
          ? 'Solo personal sanitario autorizado puede validar cantidades basándose en una fuente autorizada.'
          : action == 'correct'
          ? 'La corrección conserva el historial y requiere revisar nuevamente la cantidad validada.'
          : caseNotice,
      onSubmit: (body) async {
        for (final key in ['quantity', 'verified']) {
          if (body.containsKey(key)) {
            final count = int.tryParse(body[key] as String);
            if (count == null ||
                count < 1 ||
                count > 1000 ||
                (key == 'verified' && count > (r['quantity'] as int))) {
              throw const ApiFailure('Ingresa una cantidad válida.');
            }
            body[key] = count;
          }
        }
        if ((body['reason'] as String).trim().length < 3 ||
            (body['reason'] as String).length > 240) {
          throw const ApiFailure('El motivo debe tener de 3 a 240 caracteres.');
        }
        for (final key in ['inspection_id', 'followup_id']) {
          if (body[key] == '') body[key] = null;
        }
        await widget.service.change(widget.id, {
          ...body,
          'version': r['version'],
          'action': action,
        });
      },
    );
    if (done == true && mounted) refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Detalle del reporte'),
      actions: [
        IconButton(
          onPressed: refresh,
          tooltip: 'Actualizar',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: AsyncPanel(
            future: report,
            retry: refresh,
            builder: (r) {
              final discarded = r['status'] == 'discarded';
              final isVerified = (r['verified'] as num) > 0;
              final available = [
                if (!discarded && !isVerified && r['status'] == 'reported')
                  'review',
                if (!discarded && (!isVerified || widget.verify)) 'correct',
                if (!discarded && widget.verify) 'verify',
                if (!discarded && (!isVerified || widget.verify)) 'discard',
                if (!discarded) 'followup',
                if (r['closed'] == true) 'reopen' else 'close',
              ];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${r['property_code']}',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          caseLabel(r['status']),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 22,
                          runSpacing: 10,
                          children: [
                            _Count('Declarados', r['quantity']),
                            _Count('Verificados', r['verified']),
                            _Count(
                              'Pendientes',
                              discarded
                                  ? 0
                                  : (r['quantity'] as num) -
                                        (r['verified'] as num),
                            ),
                          ],
                        ),
                        if (discarded)
                          const Text(
                            'Descartado: esta cantidad histórica no se suma a los indicadores vigentes.',
                          ),
                        const Divider(height: 24),
                        Text('Diagnóstico comunicado: ${r['diagnosis_date']}'),
                        Text(
                          'Registrado: ${r['created_at']} · ${r['created_by']}',
                        ),
                        Text(
                          'Fuente: ${_sources[r['source']] ?? 'Fuente no reconocida'}',
                        ),
                        if (r['verified_at_local'] != null)
                          Text(
                            'Validación: ${r['verified_at_local']} · ${r['verified_by_name']}\nFuente: ${_sources[r['verification_source']]}',
                          ),
                        if ((r['note'] ?? '') != '')
                          Text('Observación: ${r['note']}'),
                        const SizedBox(height: 12),
                        Text(
                          r['closed'] == true
                              ? 'Seguimiento cerrado administrativamente'
                              : 'Seguimiento abierto',
                        ),
                        if (r['assigned_name'] != null)
                          Text(
                            'Responsable: ${r['assigned_name']} · fecha: ${r['due_date']}',
                          ),
                        if (r['inspection_id'] != null)
                          const Text('Vinculado a una visita de inspección.'),
                        if (r['followup_id'] != null)
                          const Text('Vinculado a una acción preventiva.'),
                        const SizedBox(height: 12),
                        const Text(caseNotice),
                      ],
                    ),
                  ),
                  if (widget.staff) ...[
                    const SizedBox(height: 12),
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Gestión autorizada',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          if (!widget.verify)
                            const Text(
                              'La validación requiere permiso sanitario específico.',
                            ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final action in available)
                                OutlinedButton(
                                  onPressed: loadingOptions
                                      ? null
                                      : () => act(r, action),
                                  child: Text(caseCommandLabel(action)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const PageHeading(
                    'Historial del reporte',
                    'Cambios atribuidos a su responsable y fecha.',
                  ),
                  AsyncPanel(
                    future: events,
                    retry: refresh,
                    builder: (items) => Column(
                      children: [
                        for (final e in items.take(recordPageSize))
                          Panel(
                            child: RecordTile(
                              icon: Icons.history,
                              title: caseActionLabel(e['kind']),
                              subtitle:
                                  '${e['occurred_at']} · ${e['actor']}\n'
                                  '${caseLabel(e['after']['status'])}: ${e['after']['quantity']} declarados, ${e['after']['verified']} verificados'
                                  '${e['before'] == null ? '' : '\nAntes: ${e['before']['quantity']} declarados, ${e['before']['verified']} verificados'}'
                                  '${e['reason'] == '' ? '' : '\nMotivo: ${e['reason']}'}',
                              actions: const [],
                            ),
                          ),
                        Wrap(
                          spacing: 12,
                          children: [
                            OutlinedButton(
                              onPressed: offset == 0
                                  ? null
                                  : () => setState(() {
                                      offset -= recordPageSize;
                                      events = widget.service.history(
                                        widget.id,
                                        offset,
                                      );
                                    }),
                              child: const Text('Anterior'),
                            ),
                            OutlinedButton(
                              onPressed: items.length <= recordPageSize
                                  ? null
                                  : () => setState(() {
                                      offset += recordPageSize;
                                      events = widget.service.history(
                                        widget.id,
                                        offset,
                                      );
                                    }),
                              child: const Text('Siguiente'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

class _Count extends StatelessWidget {
  const _Count(this.label, this.value);
  final String label;
  final dynamic value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('$value', style: Theme.of(context).textTheme.headlineMedium),
      Text(label),
    ],
  );
}
