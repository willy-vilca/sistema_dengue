import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../../core/theme.dart';
import 'point_editor.dart';
import 'prevention_api.dart';
import 'prevention_status.dart';
import '../inspections/inspection_status.dart';
import 'review_editor.dart';

class HomePreventionPage extends StatefulWidget {
  const HomePreventionPage({super.key, required this.api, required this.id});
  final ApiClient api;
  final String id;
  @override
  State<HomePreventionPage> createState() => _HomePreventionPageState();
}

class _Inventory {
  const _Inventory(this.home, this.summary, this.points, this.categories);
  final Json home, summary;
  final List<Json> points, categories;
  List<Json> get spaces =>
      jsonList(home['spaces']).where((s) => s['active'] == true).toList();
}

class _HomePreventionPageState extends State<HomePreventionPage> {
  late final service = PreventionApi(widget.api);
  late Future<_Inventory> data = load();
  bool historical = false;
  int offset = 0;

  Future<_Inventory> load() async {
    final values = await Future.wait<Object>([
      service.detail(widget.id),
      service.summary(widget.id),
      service.points(widget.id, offset, historical),
      service.categories(),
    ]);
    return _Inventory(
      values[0] as Json,
      values[1] as Json,
      values[2] as List<Json>,
      values[3] as List<Json>,
    );
  }

  void reload() => setState(() {
    data = load();
  });

  Future<void> edit(_Inventory value, [Json? point]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PointEditor(
          service: service,
          homeId: widget.id,
          categories: value.categories,
          spaces: value.spaces,
          existing: point,
        ),
      ),
    );
    if (mounted && saved == true) {
      offset = 0;
      reload();
      notifyUser(context, 'Punto guardado. Confirma la revisión de espacios.');
    }
  }

  Future<void> review(_Inventory value) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewEditor(
          service: service,
          homeId: widget.id,
          summary: value.summary,
          spaces: value.spaces,
        ),
      ),
    );
    if (mounted && saved == true) {
      reload();
      notifyUser(context, 'Revisión registrada correctamente.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Prevención en el inmueble'),
      actions: [
        IconButton(
          tooltip: 'Actualizar inventario',
          onPressed: reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: AsyncPanel(
      future: data,
      retry: reload,
      builder: (v) => SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeading(
                  'Puntos de agua',
                  '${v.home['code']} · ${v.home['address']}',
                ),
                PreventionSummary(v.summary),
                const SizedBox(height: 12),
                if (v.home['status'] != 'active')
                  const EmptyBox(
                    'Inmueble inactivo o archivado. Consulta su historial.',
                  ),
                if (v.home['status'] == 'active')
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Tu revisión preventiva',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          v.spaces.isEmpty
                              ? 'Agrega espacios desde la ficha del inmueble para iniciar.'
                              : 'Revisa los ${v.spaces.length} espacios activos y confirma el inventario. La frecuencia configurada es de ${v.summary['review_days']} día(s).',
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed:
                                  v.spaces.isEmpty || v.categories.isEmpty
                                  ? null
                                  : () => edit(v),
                              icon: const Icon(Icons.add),
                              label: const Text('Nuevo punto'),
                            ),
                            OutlinedButton.icon(
                              onPressed: v.spaces.isEmpty
                                  ? null
                                  : () => review(v),
                              icon: const Icon(Icons.fact_check_outlined),
                              label: const Text('Revisar espacios'),
                            ),
                            TextButton.icon(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ReviewHistory(
                                    service: service,
                                    id: widget.id,
                                  ),
                                ),
                              ),
                              icon: const Icon(Icons.history),
                              label: const Text('Historial de revisiones'),
                            ),
                          ],
                        ),
                        if (v.categories.isEmpty)
                          const Text(
                            'No hay tipos de puntos vigentes; solicita la configuración del catálogo.',
                          ),
                        RecordPages<dynamic>(
                          items: v.summary['alerts'] as List,
                          builder: (context, page, start) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final alert in page)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(
                                    Icons.notifications_active_outlined,
                                    color: teal,
                                  ),
                                  title: Text('$alert'),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Inventario por espacio',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Incluir puntos eliminados'),
                        value: historical,
                        onChanged: (v) {
                          historical = v;
                          offset = 0;
                          reload();
                        },
                      ),
                      if (v.points.isEmpty)
                        const EmptyBox(
                          'No hay puntos en esta vista. Un inventario vacío no significa que la vivienda haya sido evaluada.',
                        ),
                      for (final p in v.points.take(recordPageSize))
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    '${p['name']}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                  Text(
                                    '${p['type_label']} · ${p['space_name']} · Piso ${p['floor']}',
                                  ),
                                  Wrap(
                                    spacing: 6,
                                    children: [
                                      PreventionBadge(p['status'], point: true),
                                      Chip(
                                        label: Text(
                                          verificationLabel(p['verification']),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (p['last_verification'] is Map)
                                    Text(
                                      'Última observación: ${p['last_verification']['actor']} · ${p['last_verification']['at_local']}',
                                    ),
                                  if ('${p['notes']}'.isNotEmpty)
                                    Text('${p['notes']}'),
                                  Text(
                                    'Actualizado: ${p['updated_at_local']} · ${p['updated_by']}',
                                  ),
                                  if (p['status'] == 'risk' ||
                                      p['status'] == 'pending')
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text(
                                        preventionRecommendation(
                                          '${p['type_code']}',
                                          v.categories
                                                  .where(
                                                    (c) =>
                                                        c['id'] == p['type_id'],
                                                  )
                                                  .firstOrNull?['description']
                                              as String?,
                                        ),
                                      ),
                                    ),
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      if (v.home['status'] == 'active' &&
                                          p['status'] != 'eliminated')
                                        TextButton.icon(
                                          onPressed: () => edit(v, p),
                                          icon: const Icon(Icons.edit_outlined),
                                          label: const Text('Actualizar punto'),
                                        ),
                                      TextButton.icon(
                                        onPressed: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => PointHistory(
                                              service: service,
                                              homeId: widget.id,
                                              point: p,
                                            ),
                                          ),
                                        ),
                                        icon: const Icon(Icons.history),
                                        label: const Text('Ver historial'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      Pagination(
                        offset: offset,
                        count: v.points.length,
                        change: (next) {
                          offset = next;
                          reload();
                        },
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

class PreventionSummary extends StatelessWidget {
  const PreventionSummary(this.value, {super.key});
  final Json value;
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Resumen preventivo',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: PreventionBadge(value['status']),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in [
              ('Activos', 'active', Icons.water_drop_outlined, teal),
              (
                'Protegidos',
                'protected',
                Icons.shield_outlined,
                preventionColor('protected'),
              ),
              (
                'En riesgo',
                'risk',
                Icons.warning_amber_rounded,
                preventionColor('risk'),
              ),
              (
                'Pendientes',
                'pending',
                Icons.schedule,
                preventionColor('pending'),
              ),
            ])
              Container(
                width: 132,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: entry.$4.withValues(alpha: .07),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(entry.$3, color: entry.$4),
                    Text(
                      '${value[entry.$2] ?? 0}',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    Text(entry.$1),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Protección vigente: ${percentLabel(value['protection_percent'])} · ${value['current_protected']} de ${value['evaluated_points']} punto(s) evaluado(s)',
        ),
        Text(
          'Última revisión: ${value['last_review_at_local'] ?? 'Sin revisión'}',
        ),
        Text(
          'Próxima revisión: ${value['next_review_at_local'] ?? 'Por programar'}',
        ),
        const SizedBox(height: 8),
        const Text(
          'Estos datos son declaraciones preventivas, no certifican ausencia de dengue ni sustituyen una inspección.',
        ),
      ],
    ),
  );
}

class PointHistory extends StatefulWidget {
  const PointHistory({
    super.key,
    required this.service,
    required this.homeId,
    required this.point,
  });
  final PreventionApi service;
  final String homeId;
  final Json point;
  @override
  State<PointHistory> createState() => _PointHistoryState();
}

class _PointHistoryState extends State<PointHistory> {
  int offset = 0;
  String get id => widget.point['id'] as String;
  late Future<List<Json>> data = widget.service.history(
    widget.homeId,
    id,
    offset,
  );
  void reload() => setState(() {
    data = widget.service.history(widget.homeId, id, offset);
  });
  Future<void> photo(Json revision) async {
    final future = widget.service.photo(
      widget.homeId,
      id,
      revision['id'] as String,
    );
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Evidencia del punto'),
        content: FutureBuilder<Json>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.hasError) return Text(errorMessage(snapshot.error!));
            if (!snapshot.hasData) {
              return const SizedBox(
                height: 100,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return Image.memory(
              base64Decode(snapshot.data!['base64_data'] as String),
              fit: BoxFit.contain,
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Historial del punto')),
    body: AsyncPanel(
      future: data,
      retry: reload,
      builder: (events) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PageHeading(
            '${widget.point['name']}',
            'Cambios declarados y evidencias asociadas.',
          ),
          for (final e in events.take(recordPageSize))
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Versión ${e['version']} · ${e['occurred_at_local']}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text('${e['actor']} · ${roleLabel('${e['role']}')}'),
                  Text(
                    '${e['before'] == null ? 'Alta' : pointStates[e['before']['status']]} → ${pointStates[e['after']['status']]}',
                  ),
                  Text('Nombre registrado: ${e['after']['name']}'),
                  if ('${e['after']['notes']}'.isNotEmpty)
                    Text('Observación: ${e['after']['notes']}'),
                  if ('${e['note']}'.isNotEmpty) Text('Acción: ${e['note']}'),
                  if (e['has_photo'] == true)
                    TextButton.icon(
                      onPressed: () => photo(e),
                      icon: const Icon(Icons.image_outlined),
                      label: const Text('Ver evidencia'),
                    ),
                ],
              ),
            ),
          Pagination(
            offset: offset,
            count: events.length,
            change: (next) {
              offset = next;
              reload();
            },
          ),
        ],
      ),
    ),
  );
}

class ReviewHistory extends StatefulWidget {
  const ReviewHistory({super.key, required this.service, required this.id});
  final PreventionApi service;
  final String id;
  @override
  State<ReviewHistory> createState() => _ReviewHistoryState();
}

class _ReviewHistoryState extends State<ReviewHistory> {
  int offset = 0;
  late Future<List<Json>> data = widget.service.reviews(widget.id, offset);
  void reload() => setState(() {
    data = widget.service.reviews(widget.id, offset);
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Historial de revisiones')),
    body: AsyncPanel(
      future: data,
      retry: reload,
      builder: (reviews) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (reviews.isEmpty)
            const EmptyBox('Todavía no hay revisiones declaradas.'),
          for (final r in reviews.take(recordPageSize))
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${r['reviewed_at_local']} · ${r['actor']}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(roleLabel('${r['role']}')),
                  Text(
                    r['no_points'] == true
                        ? 'Sin puntos identificados'
                        : '${r['counts']['protected']} protegido(s) · ${r['counts']['risk']} en riesgo · ${r['counts']['pending']} pendiente(s)',
                  ),
                  RecordPages<Json>(
                    items: jsonList(r['spaces']),
                    builder: (context, page, start) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final s in page)
                          Text('• ${s['name']} · Piso ${s['floor']}'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          Pagination(
            offset: offset,
            count: reviews.length,
            change: (next) {
              offset = next;
              reload();
            },
          ),
        ],
      ),
    ),
  );
}
