import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../../core/record_labels.dart';
import '../cases/case_api.dart' show caseLabel;
import '../campaigns/campaign_status.dart' show interventionLabel;
import '../inspections/inspection_status.dart' show visitLabel, taskLabel;
import '../prevention/prevention_status.dart' show pointStates;

const reportTitles = reportLabels;
const stateLabels = {
  'active': 'Activo',
  'inactive': 'Inactivo',
  'archived': 'Archivado',
  'pending': 'Pendiente',
  'risk': 'En riesgo',
  'protected': 'Protegido',
  'eliminated': 'Eliminado',
  'scheduled': 'Programada',
  'in_progress': 'En ejecución',
  'completed': 'Finalizada',
  'partial': 'Parcial',
  'closed': 'Cerrada',
  'uninhabited': 'Deshabitada',
  'denied': 'Sin ingreso',
  'rescheduled': 'Reprogramada',
  'done': 'Atendida',
  'verified': 'Verificada',
  'reopened': 'Reabierta',
  'performed': 'Realizada',
  'not_performed': 'No realizada',
  'reported': 'Declarado',
  'reviewing': 'En revisión',
  'draft': 'Borrador',
  'cancelled': 'Cancelada',
  'discarded': 'Descartado',
  'not_evaluated': 'Sin evaluar',
  'no_points': 'Sin puntos identificados',
  'outside': 'Fuera de campaña',
  'removed': 'Retirada del padrón',
};
String reportStateLabel(String kind, dynamic value) {
  if (value == null || value == '' || value == 'Todos') return 'Todos';
  return switch (kind) {
    'inspections' => visitLabel(value),
    'followups' => taskLabel(value),
    'campaigns' => interventionLabel(value),
    'cases' => caseLabel(value),
    'points' => pointStates[value] ?? 'Estado no reconocido',
    _ => stateLabels[value] ?? 'Estado no reconocido',
  };
}

const reportStates = {
  'homes': ['active', 'inactive', 'archived'],
  'points': ['pending', 'risk', 'protected', 'eliminated'],
  'inspections': [
    'scheduled',
    'in_progress',
    'completed',
    'partial',
    'closed',
    'uninhabited',
    'denied',
    'rescheduled',
  ],
  'followups': ['pending', 'done', 'verified', 'reopened'],
  'campaigns': [
    'pending',
    'performed',
    'closed',
    'denied',
    'partial',
    'not_performed',
    'rescheduled',
  ],
  'cases': ['reported', 'reviewing', 'partial', 'verified'],
};

String isoDay(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

class DateFilter extends StatelessWidget {
  const DateFilter({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: OutlinedButton.icon(
          icon: const Icon(Icons.calendar_today_outlined, size: 18),
          label: Text(value == null ? label : '$label: $value'),
          onPressed: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: value == null
                  ? DateTime.now()
                  : DateTime.parse(value!),
              firstDate: DateTime(1900),
              lastDate: DateTime(2100),
            );
            if (picked != null && context.mounted) onChanged(isoDay(picked));
          },
        ),
      ),
      if (value != null)
        IconButton(
          tooltip: 'Quitar $label',
          onPressed: () => onChanged(null),
          icon: const Icon(Icons.close),
        ),
    ],
  );
}

class ReportFilters extends StatefulWidget {
  const ReportFilters({
    super.key,
    required this.options,
    required this.kind,
    required this.onApply,
  });
  final Json options;
  final String kind;
  final ValueChanged<Map<String, String>> onApply;
  @override
  State<ReportFilters> createState() => _ReportFiltersState();
}

class _ReportFiltersState extends State<ReportFilters> {
  String? sector, worker, start, end, status, campaign, round;
  bool get workerEnabled => [
    'dashboard',
    'workers',
    'inspections',
    'followups',
    'campaigns',
  ].contains(widget.kind);
  Widget dropdown(
    String title,
    String? value,
    List<Json> options,
    ValueChanged<String?> change,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('$title-${value ?? ''}'),
    initialValue: value ?? '',
    isExpanded: true,
    decoration: InputDecoration(labelText: title),
    items: [
      const DropdownMenuItem(value: '', child: Text('Todos')),
      for (final item in options)
        DropdownMenuItem(
          value: item['id'] as String,
          child: Text('${item['name']}', overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (value) => setState(() => change(value == '' ? null : value)),
  );

  void apply() {
    if (start != null && end != null && start!.compareTo(end!) > 0) {
      notifyUser(context, 'La fecha inicial debe ser anterior a la final.');
      return;
    }
    widget.onApply({
      'sector_id': ?sector,
      'worker_id': ?worker,
      'date_from': ?start,
      'date_to': ?end,
      'status': ?status,
      'campaign_id': ?campaign,
      'round_id': ?round,
    });
  }

  @override
  Widget build(BuildContext context) {
    final campaigns = jsonList(widget.options['campaigns'] ?? []);
    final rounds = jsonList(
      campaigns.where((c) => c['id'] == campaign).firstOrNull?['rounds'] ?? [],
    );
    return Panel(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final fieldWidth = width >= 700
              ? (width - 24) / 3
              : width >= 480
              ? (width - 12) / 2
              : width;
          Widget field(Widget child) =>
              SizedBox(width: fieldWidth, child: child);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Filtros', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  field(
                    dropdown(
                      'Sector',
                      sector,
                      jsonList(widget.options['sectors']),
                      (v) => sector = v,
                    ),
                  ),
                  if (workerEnabled)
                    field(
                      dropdown(
                        'Trabajador',
                        worker,
                        jsonList(widget.options['workers']),
                        (v) => worker = v,
                      ),
                    ),
                  field(
                    DateFilter(
                      label: 'Desde',
                      value: start,
                      onChanged: (v) => setState(() => start = v),
                    ),
                  ),
                  field(
                    DateFilter(
                      label: 'Hasta',
                      value: end,
                      onChanged: (v) => setState(() => end = v),
                    ),
                  ),
                  if (reportStates.containsKey(widget.kind))
                    field(
                      dropdown('Estado', status, [
                        for (final key in reportStates[widget.kind]!)
                          {
                            'id': key,
                            'name': reportStateLabel(widget.kind, key),
                          },
                      ], (v) => status = v),
                    ),
                  if (widget.kind == 'campaigns') ...[
                    field(
                      dropdown('Campaña', campaign, campaigns, (v) {
                        campaign = v;
                        round = null;
                      }),
                    ),
                    if (campaign != null)
                      field(dropdown('Ronda', round, rounds, (v) => round = v)),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: apply,
                    icon: const Icon(Icons.filter_alt_outlined),
                    label: const Text('Aplicar filtros'),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        sector = worker = start = end = status = campaign =
                            round = null;
                      });
                      apply();
                    },
                    child: const Text('Limpiar'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
