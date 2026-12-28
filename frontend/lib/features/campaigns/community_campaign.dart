import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../territory/map_canvas.dart';
import '../territory/territory_api.dart';
import 'campaign_api.dart';
import 'campaign_status.dart';

/// Community read-only view, never uses the operational task map endpoint.
class CommunityCampaignPage extends StatefulWidget {
  const CommunityCampaignPage({
    super.key,
    required this.service,
    required this.campaign,
  });
  final CampaignApi service;
  final Json campaign;

  @override
  State<CommunityCampaignPage> createState() => _CommunityCampaignPageState();
}

class _CommunityCampaignPageState extends State<CommunityCampaignPage> {
  String? sector, round;
  int offset = 0;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent != false) {
        refresh();
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  late Future<Json> data = load();
  late Future<MapSettings> settings = loadSettings();

  Future<MapSettings> loadSettings() =>
      TerritoryApi(widget.service.api).settings()..ignore();

  // Also handle immediate API rejection before the next frame subscribes.
  // AsyncPanel receives the original future (including its error).
  Future<Json> load() => widget.service.communityMap(
    widget.campaign['id'] as String,
    round: round,
    sector: sector,
    offset: offset,
  )..ignore();

  void refresh({bool reset = false}) => setState(() {
    if (reset) {
      offset = 0;
    }
    data = load();
  });

  Widget filter(
    String label,
    String? selected,
    List<Json> values,
    String all,
    ValueChanged<String?> changed,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('$label:$selected'),
    initialValue: selected ?? '',
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      DropdownMenuItem(value: '', child: Text(all)),
      for (final value in values)
        DropdownMenuItem(
          value: value['id'] as String,
          child: Text('${value['name']}', overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (value) => changed(value == '' ? null : value),
  );

  Widget progress(String title, Json value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        Text(
          '${value['performed'] ?? value['complete']} de ${value['total']} · '
          '${value['percent'] == null ? "Sin objetivos" : "${value['percent']} %"}',
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: ((value['percent'] ?? 0) as num).toDouble() / 100,
        ),
      ],
    ),
  );

  Widget map(Json result) => AsyncPanel(
    future: settings,
    retry: () => setState(() {
      settings = loadSettings();
    }),
    builder: (config) {
      final sectors = jsonList(result['sectors']);
      final polygons = sectors
          .map((s) => polygonPoints(s['boundary']))
          .where((ring) => ring.isNotEmpty)
          .toList();
      final markers = jsonList(result['markers']);
      // IDs below are only local display indices; the API exposes no task or home IDs.
      final display = [
        for (var i = 0; i < markers.length; i++) {...markers[i], 'id': '$i'},
      ];
      final points = markers.map(GeoPoint.fromJson).toList();
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TerritoryMap(
              settings: MapSettings(config.center, 15, config.tileUrl),
              focus: centerOf(
                points.isEmpty ? polygons.expand((p) => p).toList() : points,
                config.center,
              ),
              markers: display,
              polygons: polygons,
              height: 380,
              onOpen: (id) {
                final pin = display[int.parse(id)];
                showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text('${pin['code']}'),
                    content: InterventionBadge(pin['campaign_status']),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cerrar'),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            const Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                InterventionBadge('performed'),
                InterventionBadge('pending'),
              ],
            ),
            Text(
              round == null
                  ? 'Realizada: todas las rondas completadas. Pendiente: queda al menos una ronda.'
                  : 'Los marcadores representan solamente la ronda seleccionada.',
            ),
            const Text(
              'Se muestran tu vivienda y ubicaciones con autorización para publicar avance. Las demás están incluidas en los totales por sector. En una campaña finalizada, pendiente significa que quedó sin realizar.',
            ),
            if (markers.isEmpty)
              const EmptyBox('No hay ubicaciones autorizadas en este grupo.'),
            if (offset > 0 || result['has_more'] == true)
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: offset == 0
                        ? null
                        : () {
                            offset -= 100;
                            refresh();
                          },
                    child: const Text('Mapa anterior'),
                  ),
                  OutlinedButton(
                    onPressed: result['has_more'] != true
                        ? null
                        : () {
                            offset += 100;
                            refresh();
                          },
                    child: const Text('Mapa siguiente'),
                  ),
                ],
              ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Avance comunitario'),
      actions: [
        IconButton(
          tooltip: 'Actualizar avance',
          onPressed: () => refresh(reset: true),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeading(
                '${widget.campaign['name']}',
                'Avance y mapa de fumigación de tus sectores.',
              ),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    filter(
                      'Sector',
                      sector,
                      jsonList(widget.campaign['sectors']),
                      'Todos mis sectores',
                      (value) {
                        sector = value;
                        refresh(reset: true);
                      },
                    ),
                    const SizedBox(height: 12),
                    filter(
                      'Ronda',
                      round,
                      jsonList(widget.campaign['rounds']),
                      'Todas las rondas',
                      (value) {
                        round = value;
                        refresh(reset: true);
                      },
                    ),
                  ],
                ),
              ),
              AsyncPanel(
                future: data,
                retry: refresh,
                builder: (result) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          progress(
                            'Avance de la campaña',
                            result['progress'] as Json,
                          ),
                          progress(
                            'Viviendas con todas las rondas realizadas',
                            result['coverage'] as Json,
                          ),
                          const Divider(),
                          RecordPages<Json>(
                            items: jsonList(result['rounds']),
                            builder: (context, page, start) => Column(
                              children: [
                                for (final r in page)
                                  progress(
                                    '${r['name']} · ${r['schedule_date']}',
                                    r['progress'] as Json,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    map(result),
                    RecordPages<Json>(
                      items: jsonList(result['sectors']),
                      builder: (context, page, start) => Column(
                        children: [
                          for (final s in page)
                            Panel(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  progress(
                                    '${s['name']}',
                                    s['progress'] as Json,
                                  ),
                                  Text(
                                    'Tareas sin realizar: ${s['progress']['pending']}',
                                  ),
                                  Text(
                                    'Tareas sin marcador individual: ${s['without_marker']['total']} · '
                                    '${s['without_marker']['performed']} realizadas · ${s['without_marker']['pending']} pendientes',
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Text(
                      'La fumigación no certifica ausencia de riesgo ni informa casos de dengue.',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
