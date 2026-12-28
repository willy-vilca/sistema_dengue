import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../territory/map_canvas.dart';
import '../territory/property_editor.dart' show newRequestId;
import '../territory/territory_api.dart';
import 'campaign_api.dart';

/// One selection command, with a stable request ID and an explicit adjustment reason.
class CampaignRosterPage extends StatefulWidget {
  const CampaignRosterPage({
    super.key,
    required this.service,
    required this.campaign,
  });
  final CampaignApi service;
  final Json campaign;
  @override
  State<CampaignRosterPage> createState() => _CampaignRosterPageState();
}

class _CampaignRosterPageState extends State<CampaignRosterPage> {
  late final territory = TerritoryApi(widget.service.api);
  final requestId = newRequestId();
  final reason = TextEditingController();
  final selected = <String>{};
  final properties = <String>{};
  List<GeoPoint> vertices = [];
  GeoPoint? focus;
  String mode = 'sector';
  String? sector;
  int offset = 0;
  bool busy = false;
  String? error;
  late Future<List<Json>> homes = loadHomes();
  late Future<MapSettings> settings = territory.settings();
  int candidateOffset = 0;
  Future<Json>? candidates;
  void loadCandidates() {
    candidates = widget.service.candidates(
      widget.campaign["id"] as String,
      candidateOffset,
    );
  }

  late Future<List<Json>> sectors = territory.sectors();
  List<Json> get options => jsonList(widget.campaign['sectors']);

  Future<List<Json>> loadHomes() => territory.properties(
    sector: sector ?? options.first['id'] as String,
    status: 'active',
    offset: offset,
  );
  void reloadHomes() => setState(() {
    homes = loadHomes();
  });

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> manualVertex() async {
    await editDialog(
      context,
      'Agregar vértice',
      const [FieldSpec('lat', 'Latitud'), FieldSpec('lng', 'Longitud')],
      (v) async {
        final lat = double.tryParse('${v['lat']}'),
            lng = double.tryParse('${v['lng']}');
        if (lat == null ||
            lng == null ||
            !lat.isFinite ||
            !lng.isFinite ||
            lat.abs() > 85 ||
            lng.abs() > 180) {
          throw const ApiFailure('Coordenadas inválidas.');
        }
        setState(() {
          vertices = [...vertices, GeoPoint(lat, lng)];
          focus = GeoPoint(lat, lng);
        });
      },
      saveLabel: 'Agregar',
    );
  }

  Future<void> submit() async {
    if (busy) return;
    if (reason.text.trim().length < 2 ||
        (mode == 'sector' && selected.isEmpty) ||
        (mode == 'individual' && properties.isEmpty) ||
        (mode == 'perimeter' && vertices.length < 3)) {
      setState(() => error = 'Completa la selección y el motivo del ajuste.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.service.command(widget.campaign['id'] as String, 'targets', {
        'request_id': requestId,
        'version': widget.campaign['version'],
        'mode': mode,
        'reason': reason.text.trim(),
        if (mode == 'sector') 'sector_ids': selected.toList()..sort(),
        if (mode == 'individual') 'property_ids': properties.toList()..sort(),
        if (mode == 'perimeter')
          'boundary': {
            'type': 'Polygon',
            'coordinates': [
              [...vertices.map((v) => v.geoJson), vertices.first.geoJson],
            ],
          },
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Añadir viviendas objetivo')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const PageHeading(
                  'Definir padrón',
                  'La selección se congela al guardar. Las viviendas nuevas requieren una adición explícita.',
                ),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: mode,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Método de selección',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'sector',
                            child: Text('Todas las viviendas de sector'),
                          ),
                          DropdownMenuItem(
                            value: 'individual',
                            child: Text('Selección individual'),
                          ),
                          DropdownMenuItem(
                            value: 'perimeter',
                            child: Text('Dibujar perímetro'),
                          ),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(() => mode = v!),
                      ),
                      const SizedBox(height: 12),
                      if (mode == 'sector')
                        RecordPages<Json>(
                          items: options,
                          builder: (context, page, _) => Wrap(
                            spacing: 8,
                            children: [
                              for (final s in page)
                                FilterChip(
                                  label: Text('${s['name']}'),
                                  selected: selected.contains(s['id']),
                                  onSelected: busy
                                      ? null
                                      : (v) => setState(() {
                                          if (v) {
                                            selected.add(s['id'] as String);
                                          } else {
                                            selected.remove(s['id']);
                                          }
                                        }),
                                ),
                            ],
                          ),
                        ),
                      if (mode == 'individual') ...[
                        DropdownButtonFormField<String>(
                          initialValue: sector ?? options.first['id'] as String,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Sector',
                          ),
                          items: [
                            for (final s in options)
                              DropdownMenuItem(
                                value: s['id'] as String,
                                child: Text('${s['name']}'),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (v) {
                                  sector = v;
                                  offset = 0;
                                  reloadHomes();
                                },
                        ),
                        Text('${properties.length} viviendas seleccionadas'),
                        AsyncPanel(
                          future: homes,
                          retry: reloadHomes,
                          builder: (items) => Column(
                            children: [
                              if (items.isEmpty)
                                const EmptyBox(
                                  'No hay viviendas en este sector.',
                                ),
                              for (final h in items.take(recordPageSize))
                                CheckboxListTile(
                                  value: properties.contains(h['id']),
                                  title: Text('${h['code']}'),
                                  subtitle: Text('${h['address']}'),
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(() {
                                          if (v == true) {
                                            properties.add(h['id'] as String);
                                          } else {
                                            properties.remove(h['id']);
                                          }
                                        }),
                                ),
                              Pagination(
                                offset: offset,
                                count: items.length,
                                change: (v) {
                                  offset = v;
                                  reloadHomes();
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (mode == 'perimeter') ...[
                        const Text(
                          'Toca el mapa para añadir al menos tres vértices. Solo se incluirán inmuebles activos de los sectores de la campaña.',
                        ),
                        AsyncPanel(
                          future: sectors,
                          retry: () => setState(() {
                            sectors = territory.sectors();
                          }),
                          builder: (all) => AsyncPanel(
                            future: settings,
                            retry: () => setState(() {
                              settings = territory.settings();
                            }),
                            builder: (config) {
                              final polygons = all
                                  .where(
                                    (s) =>
                                        options.any((o) => o['id'] == s['id']),
                                  )
                                  .map((s) => polygonPoints(s['boundary']))
                                  .where((p) => p.isNotEmpty)
                                  .toList();
                              candidates ??= widget.service.candidates(
                                widget.campaign['id'] as String,
                                candidateOffset,
                              );
                              return AsyncPanel(
                                future: candidates!,
                                retry: () => setState(loadCandidates),
                                builder: (preview) => Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    TerritoryMap(
                                      settings: MapSettings(
                                        config.center,
                                        15,
                                        config.tileUrl,
                                      ),
                                      focus:
                                          focus ??
                                          centerOf(
                                            polygons.expand((p) => p).toList(),
                                            config.center,
                                          ),
                                      polygons: polygons,
                                      markers: jsonList(preview["markers"]),
                                      vertices: vertices,
                                      editingPolygon: true,
                                      height: 380,
                                      onPick: busy
                                          ? null
                                          : (p) => setState(() {
                                              if (vertices.length < 150) {
                                                vertices = [...vertices, p];
                                              }
                                            }),
                                    ),
                                    Wrap(
                                      spacing: 8,
                                      children: [
                                        OutlinedButton(
                                          onPressed: candidateOffset == 0
                                              ? null
                                              : () => setState(() {
                                                  candidateOffset -= 200;
                                                  loadCandidates();
                                                }),
                                          child: const Text(
                                            'Marcadores anteriores',
                                          ),
                                        ),
                                        OutlinedButton(
                                          onPressed: preview['has_more'] != true
                                              ? null
                                              : () => setState(() {
                                                  candidateOffset += 200;
                                                  loadCandidates();
                                                }),
                                          child: const Text('Más marcadores'),
                                        ),
                                      ],
                                    ),
                                    const Text(
                                      'Los marcadores son una referencia paginada; se seleccionan todas las viviendas del perímetro, no solo las visibles.',
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                        Text('${vertices.length} vértices'),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: busy || vertices.isEmpty
                                  ? null
                                  : () => setState(
                                      () => vertices = vertices.sublist(
                                        0,
                                        vertices.length - 1,
                                      ),
                                    ),
                              child: const Text('Deshacer'),
                            ),
                            OutlinedButton(
                              onPressed: busy || vertices.isEmpty
                                  ? null
                                  : () => setState(() => vertices = []),
                              child: const Text('Limpiar'),
                            ),
                            OutlinedButton(
                              onPressed: busy || vertices.length >= 150
                                  ? null
                                  : manualVertex,
                              child: const Text('Agregar coordenadas'),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: reason,
                        enabled: !busy,
                        maxLength: 1000,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Motivo de la selección',
                        ),
                      ),
                      if (error != null) ErrorBox(error!),
                      FilledButton.icon(
                        onPressed: busy ? null : submit,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(
                          busy ? 'Guardando...' : 'Guardar selección',
                        ),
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

class CampaignAssignmentPage extends StatefulWidget {
  const CampaignAssignmentPage({
    super.key,
    required this.service,
    required this.campaign,
    this.task,
  });
  final CampaignApi service;
  final Json campaign;
  final Json? task;
  @override
  State<CampaignAssignmentPage> createState() => _CampaignAssignmentPageState();
}

class _CampaignAssignmentPageState extends State<CampaignAssignmentPage> {
  final requestId = newRequestId();
  final reason = TextEditingController();
  late final selected = widget.task == null
      ? <String>{}
      : jsonList(widget.task!['assignees'])
            .map((w) => w['id'] as String)
            .toSet();
  late String scope = widget.task == null ? 'campaign' : 'property';
  String? round, sector;
  int offset = 0;
  bool busy = false;
  String? error;
  late Future<List<Json>> workers = widget.service.workers(offset);
  void reload() => setState(() {
    workers = widget.service.workers(offset);
  });
  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (reason.text.trim().length < 2 ||
        (scope == 'round' && round == null) ||
        (scope == 'sector' && sector == null)) {
      setState(() => error = 'Selecciona el ámbito e indica el motivo.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.service.command(
        widget.campaign['id'] as String,
        'assignments',
        {
          'request_id': requestId,
          'version': widget.campaign['version'],
          'scope': scope,
          'worker_ids': selected.toList()..sort(),
          'reason': reason.text.trim(),
          if (widget.task != null) 'property_id': widget.task!['property_id'],
          if (round != null) 'round_id': round,
          if (scope == 'sector') 'sector_id': sector,
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Asignar responsables')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PageHeading(
                    'Asignación o brigada',
                    'Reemplaza los responsables de las tareas seleccionadas. Todos deben tener acceso territorial.',
                  ),
                  if (widget.task != null)
                    Text('Vivienda: ${widget.task!['code']}'),
                  if (widget.task == null)
                    DropdownButtonFormField<String>(
                      initialValue: scope,
                      decoration: const InputDecoration(labelText: 'Ámbito'),
                      items: const [
                        DropdownMenuItem(
                          value: 'campaign',
                          child: Text('Toda la campaña'),
                        ),
                        DropdownMenuItem(
                          value: 'round',
                          child: Text('Por ronda'),
                        ),
                        DropdownMenuItem(
                          value: 'sector',
                          child: Text('Por sector'),
                        ),
                      ],
                      onChanged: busy
                          ? null
                          : (v) => setState(() {
                              scope = v!;
                              round = null;
                              sector = null;
                            }),
                    ),
                  const SizedBox(height: 12),
                  if (scope == 'sector')
                    DropdownButtonFormField<String>(
                      initialValue: sector,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Sector'),
                      items: [
                        for (final s in jsonList(widget.campaign['sectors']))
                          DropdownMenuItem(
                            value: s['id'] as String,
                            child: Text('${s['name']}'),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (v) => setState(() => sector = v),
                    ),
                  if (scope != 'campaign')
                    DropdownButtonFormField<String>(
                      initialValue: round,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Ronda'),
                      items: [
                        if (scope != 'round')
                          const DropdownMenuItem(
                            value: null,
                            child: Text('Todas las rondas'),
                          ),
                        for (final r in jsonList(widget.campaign['rounds']))
                          DropdownMenuItem(
                            value: r['id'] as String,
                            child: Text('${r['name']} · ${r['schedule_date']}'),
                          ),
                      ],
                      onChanged: busy ? null : (v) => setState(() => round = v),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    '${selected.length} responsables (0 = dejar sin asignar)',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  AsyncPanel(
                    future: workers,
                    retry: reload,
                    builder: (items) => Column(
                      children: [
                        if (items.isEmpty)
                          const EmptyBox('No hay trabajadores en esta página.'),
                        for (final w in items.take(recordPageSize))
                          CheckboxListTile(
                            value: selected.contains(w['id']),
                            title: Text('${w['name']}'),
                            onChanged: busy
                                ? null
                                : (v) => setState(() {
                                    if (v == true) {
                                      if (selected.length < 10) {
                                        selected.add(w['id'] as String);
                                      }
                                    } else {
                                      selected.remove(w['id']);
                                    }
                                  }),
                          ),
                        Pagination(
                          offset: offset,
                          count: items.length,
                          change: (v) {
                            offset = v;
                            reload();
                          },
                        ),
                      ],
                    ),
                  ),
                  TextField(
                    controller: reason,
                    enabled: !busy,
                    maxLength: 1000,
                    decoration: const InputDecoration(labelText: 'Motivo'),
                  ),
                  if (error != null) ErrorBox(error!),
                  FilledButton.icon(
                    onPressed: busy ? null : save,
                    icon: const Icon(Icons.groups_outlined),
                    label: Text(busy ? 'Guardando...' : 'Confirmar asignación'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
