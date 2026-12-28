import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../../core/theme.dart';
import 'report_filters.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key, required this.api});
  final ApiClient api;
  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  Map<String, String> filters = {};
  late Future<Json> options = widget.api.get('/admin/report-options');
  late Future<Json> data = load();
  Timer? timer;
  Future<Json> load() => widget.api.get('/admin/dashboard', query: filters);
  void refresh() => setState(() => data = load());
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent != false) refresh();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  String percent(dynamic value) => value == null ? 'Sin datos' : '$value %';
  int sum(Map values) =>
      values.values.fold(0, (total, value) => total + (value as num).toInt());
  Widget metric(
    String label,
    dynamic value,
    IconData icon, {
    Color color = teal,
  }) => Panel(
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color),
        const SizedBox(height: 9),
        Text(
          '${value ?? '—'}',
          style: TextStyle(
            fontSize: 25,
            color: color,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(label, style: const TextStyle(fontSize: 13)),
      ],
    ),
  );
  Widget grid(List<Widget> items) => LayoutBuilder(
    builder: (context, constraints) {
      final n = constraints.maxWidth >= 900
          ? 4
          : constraints.maxWidth >= 440
          ? 3
          : 2;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in items)
            SizedBox(
              width: (constraints.maxWidth - (n - 1) * 8) / n,
              child: item,
            ),
        ],
      );
    },
  );
  Widget bar(String label, dynamic value, {Color color = teal}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text(
              percent(value),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 5),
        LinearProgressIndicator(
          value: (value as num? ?? 0).toDouble().clamp(0, 100) / 100,
          minHeight: 9,
          borderRadius: BorderRadius.circular(12),
          color: color,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeading(
        'Panel de control',
        'Prevención, trabajo de campo y seguimiento territorial.',
        action: OutlinedButton.icon(
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Actualizar'),
        ),
      ),
      AsyncPanel(
        future: options,
        retry: () =>
            setState(() => options = widget.api.get('/admin/report-options')),
        builder: (value) => ReportFilters(
          options: value,
          kind: 'dashboard',
          onApply: (v) => setState(() {
            filters = v;
            data = load();
          }),
        ),
      ),
      FutureBuilder<Json>(
        future: data,
        builder: (context, snap) {
          if (snap.hasError) {
            return ErrorBox(errorMessage(snap.error!), retry: refresh);
          }
          if (!snap.hasData) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(30),
                child: CircularProgressIndicator(),
              ),
            );
          }
          final result = snap.data!;
          final s = result['snapshot'] as Map;
          final v = result['visits'] as Map;
          final t = result['tasks'] as Map;
          final applied = result['filters'] as Map;
          final cases = result['cases'] as Map?;
          final sectors = jsonList(result['sectors']);
          final trend = jsonList(result['trend']);
          final expiry = jsonList(result['expiry'] ?? []);
          final taskCount = sum(t);
          final performed = t['performed'] as int? ?? 0;
          final taskPct = taskCount == 0
              ? null
              : (1000 * performed / taskCount).round() / 10;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (snap.connectionState != ConnectionState.done)
                const LinearProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                'Situación actual',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text('${result['snapshot_basis']}'),
              const SizedBox(height: 8),
              grid([
                metric(
                  'Sectores activos',
                  result['sectors_active'],
                  Icons.map_outlined,
                ),
                metric(
                  'Viviendas activas',
                  s['registered'],
                  Icons.home_work_outlined,
                ),
                metric(
                  'Viviendas evaluadas',
                  s['evaluated'],
                  Icons.fact_check_outlined,
                ),
                metric(
                  'Revisiones vencidas',
                  s['review_expired'],
                  Icons.event_busy_outlined,
                  color: Colors.brown,
                ),
                metric(
                  'Puntos activos',
                  s['active'],
                  Icons.water_drop_outlined,
                ),
                metric(
                  'Puntos en riesgo',
                  s['risk'],
                  Icons.warning_amber_rounded,
                  color: const Color(0xffa04937),
                ),
                metric(
                  'Protegidos declarados',
                  s['protected'],
                  Icons.shield_outlined,
                ),
                metric(
                  'Puntos pendientes',
                  s['pending'],
                  Icons.pending_actions,
                  color: Colors.brown,
                ),
              ]),
              Text(
                'Padrón total (incluye inactivos): ${result['registered_total']}',
              ),
              const SizedBox(height: 12),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Cobertura y protección',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    bar('Cobertura de viviendas', s['coverage_percent']),
                    bar('Protección vigente', s['protection_percent']),
                    bar(
                      'Puntos evaluados en riesgo',
                      s['risk_percent'],
                      color: const Color(0xffa04937),
                    ),
                    const Text(
                      'Cobertura = revisiones completas vigentes / viviendas activas. Protección = puntos protegidos con revisión vigente / puntos evaluados. Riesgo = puntos en riesgo / puntos evaluados. Sin datos si el denominador es cero.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Actividad operativa',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(
                'Período: ${applied['date_from']} — ${applied['date_to']} · Sector: ${applied['sector']} · Trabajador: ${applied['worker']}',
              ),
              Text('${result['period_basis']}'),
              grid([
                metric(
                  'Trabajadores activos',
                  result['workers_active'],
                  Icons.people_outline,
                ),
                metric(
                  'Visitas programadas (total)',
                  sum(v),
                  Icons.assignment_outlined,
                ),
                metric(
                  'Visitas finalizadas o parciales',
                  (v['completed'] ?? 0) + (v['partial'] ?? 0),
                  Icons.task_alt,
                ),
                metric(
                  'Campañas con tareas',
                  result['campaigns'],
                  Icons.event_note,
                ),
                metric('Tareas de fumigación', taskCount, Icons.checklist),
                metric(
                  'Tareas realizadas',
                  performed,
                  Icons.check_circle_outline,
                ),
              ]),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Avance de fumigación',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    bar('Realizadas / tareas previstas', taskPct),
                    Wrap(
                      spacing: 7,
                      children: [
                        for (final entry in t.entries)
                          Chip(
                            label: Text(
                              '${reportStateLabel('campaigns', entry.key)}: ${entry.value}',
                            ),
                          ),
                      ],
                    ),
                    Text(
                      'Visitas por estado',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Wrap(
                      spacing: 7,
                      children: [
                        for (final entry in v.entries)
                          Chip(
                            label: Text(
                              '${reportStateLabel('inspections', entry.key)}: ${entry.value}',
                            ),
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
                      'Casos de dengue',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (cases == null)
                      const Text(
                        'Consulta únicamente los datos agrupados del módulo Casos de dengue. Las cifras exactas requieren autorización sanitaria.',
                      )
                    else ...[
                      const Text(
                        'Por fecha de diagnóstico, no incluye descartados. Datos declarados, no cifras oficiales.',
                      ),
                      grid([
                        for (final entry in cases.entries)
                          metric(
                            '${entry.key}',
                            entry.value,
                            Icons.health_and_safety_outlined,
                          ),
                      ]),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Comparación de sectores',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (sectors.isEmpty)
                const EmptyBox('No hay sectores disponibles.'),
              RecordPages<Json>(
                items: sectors,
                builder: (context, page, start) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final sector in page)
                      Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '${sector['name']}',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              '${sector['registered']} viviendas activas · ${sector['evaluated']} evaluadas · ${sector['review_expired']} revisiones vencidas',
                            ),
                            bar('Cobertura', sector['coverage_percent']),
                            bar(
                              'Protección vigente',
                              sector['protection_percent'],
                            ),
                            bar(
                              'Riesgo',
                              sector['risk_percent'],
                              color: const Color(0xffa04937),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Revisiones actualmente vencidas',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Text(
                'Distribución por fecha de vencimiento de la última revisión. No representa un inventario histórico retroactivo.',
              ),
              if (expiry.isEmpty) const EmptyBox('No hay revisiones vencidas.'),
              RecordPages<Json>(
                items: expiry,
                builder: (context, page, start) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final day in page)
                      Panel(
                        child: Text(
                          '${day['date']} · ${day['homes']} viviendas',
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Evolución de revisiones',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Text(
                'Eventos de revisión por día: un inmueble puede aparecer varias veces. Los porcentajes reflejan los puntos registrados en esos eventos, no inventarios históricos únicos. La cobertura diaria usa viviendas distintas revisadas ese día sobre el padrón activo de hoy.',
              ),
              if (trend.isEmpty)
                const EmptyBox('No hay revisiones en el período.'),
              RecordPages<Json>(
                items: trend.reversed,
                builder: (context, page, start) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final day in page)
                      Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '${day['date']} · ${day['reviews']} revisiones',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              'Protegidos: ${day['protected']} · Riesgo: ${day['risk']} · Pendientes: ${day['pending']}',
                            ),
                            bar(
                              'Cobertura sobre padrón actual',
                              day['coverage_current_roster'],
                            ),
                            bar(
                              'Protección declarada',
                              day['protection_percent'],
                            ),
                            bar(
                              'Riesgo declarado',
                              day['risk_percent'],
                              color: const Color(0xffa04937),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ],
  );
}
