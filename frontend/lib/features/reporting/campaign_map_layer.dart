import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../campaigns/campaign_api.dart';
import '../campaigns/campaign_status.dart';
import '../campaigns/campaign_task.dart';
import '../territory/map_canvas.dart';

class CampaignMapLayer extends StatefulWidget {
  const CampaignMapLayer({
    super.key,
    required this.api,
    required this.settings,
    this.sector,
  });
  final ApiClient api;
  final MapSettings settings;
  final String? sector;

  @override
  State<CampaignMapLayer> createState() => _CampaignMapLayerState();
}

class _CampaignMapLayerState extends State<CampaignMapLayer> {
  late final CampaignApi service = CampaignApi(widget.api);
  late Future<Json> options = widget.api.get('/admin/report-options');
  String? campaign, round;
  Future<Json>? data;
  int offset = 0;
  void load() {
    if (campaign != null && round != null) {
      data = service.map(
        campaign!,
        round!,
        sector: widget.sector,
        offset: offset,
      );
    } else {
      data = null;
    }
  }

  @override
  void didUpdateWidget(covariant CampaignMapLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sector != widget.sector) {
      offset = 0;
      load();
    }
  }

  Future<void> open(String id) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => CampaignTaskPage(service: service, id: id),
      ),
    );
    if (mounted) setState(load);
  }

  Widget choose(
    String label,
    String? value,
    List<Json> options,
    ValueChanged<String?> change,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('$label-$value'),
    initialValue: value ?? '',
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      const DropdownMenuItem(value: '', child: Text('Seleccionar')),
      for (final item in options)
        DropdownMenuItem(
          value: item['id'] as String,
          child: Text('${item['name']}', overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) => setState(() {
      change(v == '' ? null : v);
      offset = 0;
      load();
    }),
  );

  @override
  Widget build(BuildContext context) => Panel(
    child: AsyncPanel(
      future: options,
      retry: () =>
          setState(() => options = widget.api.get('/admin/report-options')),
      builder: (value) {
        final campaigns = jsonList(value['campaigns'] ?? []);
        final rounds = jsonList(
          campaigns.where((c) => c['id'] == campaign).firstOrNull?['rounds'] ??
              [],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Intervenciones por ronda',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Text(
              'Selecciona una campaña y su ronda. El estado corresponde solo a esa ronda.',
            ),
            const SizedBox(height: 10),
            choose('Campaña', campaign, campaigns, (v) {
              campaign = v;
              final selected = campaigns.where((c) => c['id'] == v).firstOrNull;
              round =
                  jsonList(selected?['rounds'] ?? []).firstOrNull?['id']
                      as String?;
            }),
            if (campaign != null) ...[
              const SizedBox(height: 10),
              choose('Ronda', round, rounds, (v) => round = v),
            ],
            if (data == null)
              const EmptyBox(
                'Selecciona una campaña y ronda para consultar el mapa.',
              ),
            if (data != null)
              AsyncPanel(
                future: data!,
                retry: () => setState(load),
                builder: (result) {
                  final markers = jsonList(result['markers']);
                  final polygons = jsonList(result['sectors'])
                      .map((s) => polygonPoints(s['boundary']))
                      .where((p) => p.isNotEmpty)
                      .toList();
                  final config = widget.settings;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 12),
                      TerritoryMap(
                        settings: MapSettings(
                          config.center,
                          15,
                          config.tileUrl,
                        ),
                        focus: centerOf(
                          markers.map(GeoPoint.fromJson).toList(),
                          config.center,
                        ),
                        markers: markers,
                        polygons: polygons,
                        height: 420,
                        onOpen: open,
                      ),
                      Wrap(
                        spacing: 5,
                        children: [
                          for (final key in interventionStates.keys)
                            if (key != 'removed') InterventionBadge(key),
                        ],
                      ),
                      if (markers.isEmpty)
                        const EmptyBox('No hay marcadores en esta selección.'),
                      RecordPages<Json>(
                        items: jsonList(result['tasks']),
                        builder: (context, page, start) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final t in page)
                              ListTile(
                                leading: Icon(
                                  interventionIcon(t['status']),
                                  color: interventionColor(t['status']),
                                ),
                                title: Text(
                                  '${t['code']} · ${interventionLabel(t['status'])}',
                                ),
                                subtitle: Text('${t['address']}'),
                                onTap: () => open(t['id'] as String),
                              ),
                          ],
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: offset == 0
                                ? null
                                : () => setState(() {
                                    offset -= 100;
                                    load();
                                  }),
                            child: const Text('Mapa anterior'),
                          ),
                          OutlinedButton(
                            onPressed: result['has_more'] != true
                                ? null
                                : () => setState(() {
                                    offset += 100;
                                    load();
                                  }),
                            child: const Text('Mapa siguiente'),
                          ),
                          TextButton.icon(
                            onPressed: () => setState(load),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Actualizar ronda'),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
          ],
        );
      },
    ),
  );
}
