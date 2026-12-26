import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../prevention/home_prevention.dart' show Pagination;
import 'followup_detail.dart';
import 'inspection_api.dart';
import 'inspection_status.dart';
import 'visit_detail.dart';

class InspectionMetrics extends StatelessWidget {
  const InspectionMetrics({super.key, required this.panel});
  final Json panel;
  @override
  Widget build(BuildContext context) {
    final v = panel['visits'] as Map, t = panel['tasks'] as Map;
    final metrics = <String, dynamic>{
      'Visitas programadas': v['scheduled'],
      'En curso': v['in_progress'],
      'Realizadas': v['completed'],
      'Parciales': v['partial'],
      'Sin acceso':
          (v['closed'] as int) +
          (v['uninhabited'] as int) +
          (v['denied'] as int),
      'Reprogramadas': v['rescheduled'],
      'Seguimientos pendientes': (t['pending'] as int) + (t['reopened'] as int),
      'Por verificar': t['done'],
      'Seguimientos verificados': t['verified'],
      'Sectores': panel['sectors'],
      'Revisiones vencidas': panel['expired_reviews'],
      'Inmuebles sin revisión vigente': panel['pending_homes'],
    };
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final entry in metrics.entries)
          SizedBox(
            width: 155,
            child: Panel(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${entry.value}',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(entry.key, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class InspectionHomePage extends StatelessWidget {
  const InspectionHomePage({
    super.key,
    required this.api,
    required this.role,
    required this.propertyId,
  });
  final ApiClient api;
  final String role, propertyId;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Inspecciones del inmueble')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1050),
          child: InspectionPage(api: api, role: role, propertyId: propertyId),
        ),
      ),
    ),
  );
}

class InspectionPage extends StatefulWidget {
  const InspectionPage({
    super.key,
    required this.api,
    required this.role,
    this.propertyId,
  });
  final ApiClient api;
  final String role;
  final String? propertyId;
  @override
  State<InspectionPage> createState() => _InspectionPageState();
}

class _InspectionPageState extends State<InspectionPage> {
  late final service = InspectionApi(widget.api);
  bool tasks = false;
  String status = '', sector = '', worker = '', from = '', to = '';
  final search = TextEditingController();
  int offset = 0;
  bool get admin => widget.role == 'admin';
  late Future<Json> panel = service.panel();
  late Future<List<Json>> data = load();
  late Future<List<Json>> sectors = service.sectors();
  late Future<List<Json>> workers = service.allWorkers();
  Future<List<Json>> load() => tasks
      ? service.tasks(
          property: widget.propertyId,
          status: status,
          offset: offset,
        )
      : service.visits(
          property: widget.propertyId,
          sector: sector,
          worker: worker,
          status: status,
          from: from,
          to: to,
          search: search.text.trim(),
          offset: offset,
        );
  void refresh({bool reset = false}) => setState(() {
    if (reset) offset = 0;
    data = load();
    if (widget.propertyId == null) panel = service.panel();
  });
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Widget filter(
    String label,
    String value,
    Map<String, String> options,
    ValueChanged<String> change,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('$label$value'),
    initialValue: options.containsKey(value) ? value : '',
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final e in options.entries)
        DropdownMenuItem(value: e.key, child: Text(e.value)),
    ],
    onChanged: (v) {
      change(v ?? '');
      refresh(reset: true);
    },
  );
  Widget dateButton(bool initial) => OutlinedButton.icon(
    icon: const Icon(Icons.calendar_today_outlined),
    label: Text(
      (initial ? from : to).isEmpty
          ? (initial ? 'Desde' : 'Hasta')
          : displayDate(initial ? from : to),
    ),
    onPressed: () async {
      final now = DateTime.now();
      final picked = await showDatePicker(
        context: context,
        initialDate: DateTime.tryParse(initial ? from : to) ?? now,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
      );
      if (picked == null || !mounted) return;
      final value = isoDate(picked);
      if (initial) {
        from = value;
      } else {
        to = value;
      }
      if (from.isNotEmpty && to.isNotEmpty && from.compareTo(to) > 0) {
        if (initial) {
          to = '';
        } else {
          from = '';
        }
      }
      refresh(reset: true);
    },
  );
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeading(
        'Inspecciones y seguimientos',
        widget.propertyId == null
            ? 'Organiza visitas, consulta hallazgos y comprueba las correcciones.'
            : 'Agenda, resultados e historial preventivo de este inmueble.',
        action: IconButton(
          tooltip: 'Actualizar inspecciones',
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
        ),
      ),
      if (widget.propertyId == null)
        AsyncPanel(
          future: panel,
          retry: refresh,
          builder: (p) => InspectionMetrics(panel: p),
        ),
      if (admin && widget.propertyId != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: FilledButton.icon(
            onPressed: () async {
              if (await assignActivity(context, service, widget.propertyId!) ==
                      true &&
                  mounted) {
                refresh(reset: true);
              }
            },
            icon: const Icon(Icons.event_available),
            label: const Text('Programar visita'),
          ),
        ),
      if (admin && widget.propertyId == null)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Para programar una visita, selecciona un inmueble en el padrón o el mapa territorial y abre sus inspecciones.',
          ),
        ),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  label: Text('Visitas'),
                  icon: Icon(Icons.assignment_outlined),
                ),
                ButtonSegment(
                  value: true,
                  label: Text('Seguimientos'),
                  icon: Icon(Icons.checklist),
                ),
              ],
              selected: {tasks},
              onSelectionChanged: (v) {
                tasks = v.first;
                status = '';
                refresh(reset: true);
              },
            ),
            const SizedBox(height: 12),
            filter('Estado', status, {
              '': 'Todos',
              ...(tasks ? taskStates : visitStates),
            }, (v) => status = v),
            if (!tasks) ...[
              const SizedBox(height: 8),
              if (widget.propertyId == null) ...[
                TextField(
                  controller: search,
                  decoration: InputDecoration(
                    labelText: 'Código o dirección del inmueble',
                    suffixIcon: IconButton(
                      tooltip: 'Buscar visitas',
                      icon: const Icon(Icons.search),
                      onPressed: () => refresh(reset: true),
                    ),
                  ),
                  onSubmitted: (_) => refresh(reset: true),
                ),
                const SizedBox(height: 8),
                AsyncPanel(
                  future: sectors,
                  retry: () => setState(() {
                    sectors = service.sectors();
                  }),
                  builder: (rows) => filter('Sector', sector, {
                    '': 'Todos',
                    for (final r in rows) '${r['id']}': '${r['name']}',
                  }, (v) => sector = v),
                ),
                if (admin) ...[
                  const SizedBox(height: 8),
                  AsyncPanel(
                    future: workers,
                    retry: () => setState(() {
                      workers = service.allWorkers();
                    }),
                    builder: (rows) => filter('Trabajador', worker, {
                      '': 'Todos',
                      for (final r in rows) '${r['id']}': '${r['name']}',
                    }, (v) => worker = v),
                  ),
                ],
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  dateButton(true),
                  dateButton(false),
                  TextButton(
                    onPressed: () {
                      from = '';
                      to = '';
                      search.clear();
                      worker = '';
                      sector = '';
                      status = '';
                      refresh(reset: true);
                    },
                    child: const Text('Limpiar filtros'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      AsyncPanel(
        future: data,
        retry: refresh,
        builder: (rows) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rows.isEmpty)
              EmptyBox(
                tasks
                    ? 'No hay seguimientos con estos filtros.'
                    : 'No hay visitas con estos filtros.',
              ),
            for (final r in rows)
              Panel(
                child: RecordTile(
                  icon: tasks ? Icons.checklist : visitIcon(r['status']),
                  title: tasks
                      ? '${r['finding']}'
                      : '${r['code']} · ${r['address']}',
                  subtitle: tasks
                      ? '${r['code']} · ${r['recommendation']}\nVence: ${displayDate(r['due_date'])}${r['overdue'] == true ? ' · Vencido' : ''}'
                      : '${r['sector']} · ${r['worker']}\nFecha de visita: ${displayDate(r['schedule_date'])}',
                  actions: [
                    tasks ? TaskBadge(r['status']) : VisitBadge(r['status']),
                    FilledButton.tonal(
                      onPressed: () async {
                        if (tasks) {
                          await openFollowup(
                            context,
                            service,
                            widget.role,
                            '${r['id']}',
                          );
                        } else {
                          await openVisit(
                            context,
                            service,
                            widget.role,
                            '${r['id']}',
                          );
                        }
                        if (mounted) refresh();
                      },
                      child: Text(tasks ? 'Ver seguimiento' : 'Ver visita'),
                    ),
                  ],
                ),
              ),
            Pagination(
              offset: offset,
              count: rows.length,
              change: (value) {
                offset = value;
                refresh();
              },
            ),
          ],
        ),
      ),
    ],
  );
}
