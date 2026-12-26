import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import 'map_canvas.dart';
import 'territory_api.dart';

Future<bool?> editBoundary(BuildContext context, ApiClient api, Json sector) =>
    Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => BoundaryEditor(api: api, sector: sector),
      ),
    );

class BoundaryEditor extends StatefulWidget {
  const BoundaryEditor({super.key, required this.api, required this.sector});
  final ApiClient api;
  final Json sector;
  @override
  State<BoundaryEditor> createState() => _BoundaryEditorState();
}

class _BoundaryEditorState extends State<BoundaryEditor> {
  late final future = TerritoryApi(widget.api).settings();
  late List<GeoPoint> vertices = polygonPoints(widget.sector['boundary']);
  late GeoPoint? focus = vertices.isEmpty
      ? null
      : centerOf(vertices, const GeoPoint(-14.0678, -75.7286));
  bool saving = false;
  String? error;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Perímetro · ${widget.sector['name']}')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeading(
                'Delimitar sector',
                'Dibuja un perímetro configurado por la institución. No representa un límite oficial.',
              ),
              AsyncPanel(
                future: future,
                retry: () => setState(() {}),
                builder: (settings) => Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TerritoryMap(
                        settings: MapSettings(
                          settings.center,
                          16,
                          settings.tileUrl,
                        ),
                        focus: focus,
                        vertices: vertices,
                        editingPolygon: true,
                        height: 420,
                        onPick: (p) => setState(() {
                          if (vertices.length < 150) {
                            vertices = [...vertices, p];
                          }
                        }),
                      ),
                      const SizedBox(height: 12),
                      Text('${vertices.length} vértices · mínimo 3'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: vertices.isEmpty
                                ? null
                                : () => setState(
                                    () => vertices = vertices.sublist(
                                      0,
                                      vertices.length - 1,
                                    ),
                                  ),
                            icon: const Icon(Icons.undo),
                            label: const Text('Deshacer'),
                          ),
                          OutlinedButton.icon(
                            onPressed: vertices.isEmpty
                                ? null
                                : () => setState(() => vertices = []),
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Limpiar'),
                          ),
                          OutlinedButton.icon(
                            onPressed: vertices.length >= 150
                                ? null
                                : manualVertex,
                            icon: const Icon(Icons.edit_location_alt_outlined),
                            label: const Text('Agregar coordenadas'),
                          ),
                        ],
                      ),
                      if (vertices.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Último vértice: ${vertices.last.lat.toStringAsFixed(6)}, ${vertices.last.lng.toStringAsFixed(6)}',
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (error != null) ErrorBox(error!),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed:
                    saving || (vertices.isNotEmpty && vertices.length < 3)
                    ? null
                    : save,
                icon: const Icon(Icons.save_outlined),
                label: Text(saving ? 'Guardando…' : 'Guardar perímetro'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  Future<void> manualVertex() async {
    await editDialog(
      context,
      'Agregar vértice',
      [
        const FieldSpec('lat', 'Latitud', initial: '-14.0678'),
        const FieldSpec('lng', 'Longitud', initial: '-75.7286'),
      ],
      (v) async {
        final lat = double.tryParse(v['lat'].toString()),
            lng = double.tryParse(v['lng'].toString());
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

  Future<void> save() async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final body = {
        for (final key in ['name', 'code', 'kind', 'parent_id', 'active'])
          key: widget.sector[key],
        'boundary': vertices.isEmpty
            ? null
            : {
                'type': 'Polygon',
                'coordinates': [
                  [...vertices.map((p) => p.geoJson), vertices.first.geoJson],
                ],
              },
      };
      await widget.api.request(
        'PUT',
        '/sectors/${widget.sector['id']}',
        body: body,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}
