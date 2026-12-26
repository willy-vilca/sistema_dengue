import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import 'location_native.dart'
    if (dart.library.js_interop) 'location_web.dart'
    as location;
import 'map_canvas.dart';
import 'property_pages.dart';
import 'territory_api.dart';
import '../prevention/prevention_status.dart';
import '../inspections/inspection_status.dart';

class MapPage extends StatefulWidget {
  const MapPage({super.key, required this.api, required this.role});
  final ApiClient api;
  final String role;
  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  late final service = TerritoryApi(widget.api);
  late Future<MapSettings> settings = service.settings();
  late Future<Json> data = service.map(layer: layer);
  String? sector;
  String layer = 'properties';
  GeoPoint? focus;
  bool locating = false;
  bool get citizen => widget.role == 'citizen';
  void refresh() => setState(() {
    data = service.map(sector: sector, layer: layer);
  });
  Future<void> gps() async {
    setState(() => locating = true);
    try {
      final p = await location.locateDevice();
      if (mounted) {
        setState(() => focus = GeoPoint(p['latitude']!, p['longitude']!));
      }
    } catch (_) {
      if (mounted) {
        notifyUser(
          context,
          'No se pudo acceder al GPS. Puedes explorar el mapa manualmente.',
        );
      }
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  // Retain the last available filter options when a sector filter is active.
  List<Json> options = [];
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeading(
        citizen ? 'Mapa de mi zona' : 'Mapa territorial',
        citizen
            ? 'Consulta el padrón agregado de tus sectores y las ubicaciones autorizadas.'
            : 'Explora sectores y viviendas registradas en tu ámbito.',
        action: IconButton(
          tooltip: 'Actualizar mapa',
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
        ),
      ),
      AsyncPanel(
        future: settings,
        retry: () => setState(() {
          settings = service.settings();
        }),
        builder: (config) => AsyncPanel(
          future: data,
          retry: refresh,
          builder: (result) {
            final sectors = jsonList(result['sectors']);
            if (sector == null) options = sectors;
            final pins = jsonList(result['markers']);
            final selected = sectors
                .where((s) => s['id'] == sector)
                .firstOrNull;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: sector ?? '',
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Sector'),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Todos mis sectores'),
                          ),
                          for (final s in options)
                            DropdownMenuItem(
                              value: s['id'] as String,
                              child: Text(
                                s['name'] as String,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          sector = v == '' ? null : v;
                          final match = options
                              .where((s) => s['id'] == sector)
                              .firstOrNull;
                          focus = match == null
                              ? null
                              : centerOf(
                                  polygonPoints(match['boundary']),
                                  config.center,
                                );
                          refresh();
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: layer,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Capa'),
                        items: [
                          const DropdownMenuItem(
                            value: 'properties',
                            child: Text('Padrón de inmuebles'),
                          ),
                          const DropdownMenuItem(
                            value: 'sectors',
                            child: Text('Resumen de sectores'),
                          ),
                          if (!citizen)
                            const DropdownMenuItem(
                              value: 'inspections',
                              child: Text('Visitas de inspección'),
                            ),
                        ],
                        onChanged: (v) {
                          layer = v ?? 'properties';
                          refresh();
                        },
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: locating ? null : gps,
                        icon: const Icon(Icons.my_location),
                        label: Text(
                          locating ? 'Buscando…' : 'Centrar en mi GPS',
                        ),
                      ),
                    ],
                  ),
                ),
                if (sectors.isEmpty)
                  EmptyBox(
                    citizen
                        ? 'Registra o vincula una vivienda para consultar tu comunidad.'
                        : 'No hay sectores disponibles con este filtro.',
                  ),
                Panel(
                  padding: const EdgeInsets.all(8),
                  child: TerritoryMap(
                    settings: MapSettings(
                      config.center,
                      selected == null ? config.zoom : 16,
                      config.tileUrl,
                    ),
                    focus:
                        focus ??
                        (selected == null
                            ? null
                            : centerOf(
                                polygonPoints(selected['boundary']),
                                config.center,
                              )),
                    polygons: sectors
                        .map((s) => polygonPoints(s['boundary']))
                        .where((p) => p.isNotEmpty)
                        .toList(),
                    markers: pins,
                    height: 440,
                    onOpen: (id) async {
                      await openProperty(context, service, widget.role, id);
                      if (mounted) refresh();
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  runSpacing: 8,
                  children: [
                    const _Legend(Icons.home, 'Inmueble autorizado'),
                    const _Legend(
                      Icons.location_on_outlined,
                      'Ubicación compartida',
                    ),
                    const _Legend(Icons.crop_square, 'Perímetro configurado'),
                    if (layer == 'inspections')
                      for (final status in visitStates.keys)
                        _Legend(
                          visitIcon(status),
                          visitLabel(status),
                          color: visitColor(status),
                        )
                    else
                      for (final status in [
                        'risk',
                        'protected',
                        'pending',
                        'not_evaluated',
                        'no_points',
                      ])
                        _Legend(
                          preventionIcon(status),
                          preventionLabel(status),
                          color: preventionColor(status),
                        ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final s in sectors)
                  Panel(
                    child: RecordTile(
                      icon: Icons.map_outlined,
                      title: s['name'] as String,
                      subtitle:
                          '${s['registered']} inmueble(s) registrado(s) · ${s['evaluated']} con revisión vigente completa\n'
                          '${s['active'] ?? 0} punto(s) activo(s) · ${s['protected'] ?? 0} protegido(s) declarados · ${s['risk'] ?? 0} en riesgo · ${s['pending'] ?? 0} pendiente(s)\n'
                          'Cobertura: ${percentLabel(s['coverage_percent'])} · Protección vigente: ${percentLabel(s['protection_percent'])}\nEl padrón no representa todas las viviendas reales ni acredita ausencia de riesgo.',
                      actions: [
                        TextButton(
                          onPressed: () {
                            sector = s['id'] as String;
                            focus = centerOf(
                              polygonPoints(s['boundary']),
                              config.center,
                            );
                            refresh();
                          },
                          child: const Text('Centrar sector'),
                        ),
                      ],
                    ),
                  ),
                if (!citizen && pins.isNotEmpty)
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Inmuebles visibles',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        for (final p in pins.take(12))
                          if (p['id'] != null)
                            ListTile(
                              leading: Icon(
                                layer == 'inspections'
                                    ? visitIcon(p['inspection_status'])
                                    : Icons.home_outlined,
                              ),
                              title: Text(p['code'] as String),
                              subtitle: layer == 'inspections'
                                  ? Text(visitLabel(p['inspection_status']))
                                  : null,
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () async {
                                await openProperty(
                                  context,
                                  service,
                                  widget.role,
                                  p['id'] as String,
                                );
                                if (mounted) refresh();
                              },
                            ),
                        if (pins.length > 12)
                          const Text(
                            'Consulta todos los registros en el padrón de inmuebles.',
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ],
  );
}

class _Legend extends StatelessWidget {
  const _Legend(this.icon, this.label, {this.color = const Color(0xff14685b)});
  final IconData icon;
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 18, color: color),
      const SizedBox(width: 5),
      Text(label, style: const TextStyle(fontSize: 12)),
    ],
  );
}
