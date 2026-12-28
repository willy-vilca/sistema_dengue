import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import 'location_native.dart'
    if (dart.library.js_interop) 'location_web.dart'
    as location;
import 'map_canvas.dart';
import 'property_pages.dart';
import 'shared_prevention_page.dart';
import 'territory_api.dart';
import '../prevention/prevention_status.dart';
import '../inspections/inspection_status.dart';
import '../cases/case_api.dart';
import '../cases/cases_page.dart';
import '../reporting/campaign_map_layer.dart';
import '../reporting/report_filters.dart' show DateFilter;

class MapPage extends StatefulWidget {
  const MapPage({
    super.key,
    required this.api,
    required this.role,
    this.caseAccess = false,
    this.caseVerify = false,
  });
  final ApiClient api;
  final String role;
  final bool caseAccess, caseVerify;
  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  late final service = TerritoryApi(widget.api);
  late Future<MapSettings> settings = service.settings();
  late Future<Json> data = service.map(layer: layer);
  String? sector, from, to;
  String layer = 'properties';
  GeoPoint? focus;
  bool locating = false;
  bool get citizen => widget.role == 'citizen';
  Future<void> openMarker(String id) async {
    if (citizen && layer == 'properties' && id.startsWith('shared:')) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => SharedPreventionPage(
            service: service,
            id: id.substring('shared:'.length),
          ),
        ),
      );
    } else if (layer == 'cases' && widget.caseAccess && !citizen) {
      try {
        final property = await service.detail(id);
        if (!mounted) return;
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(title: const Text('Casos del inmueble')),
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: CasesPage(
                  api: widget.api,
                  role: widget.role,
                  staff: true,
                  verify: widget.caseVerify,
                  property: property,
                ),
              ),
            ),
          ),
        );
      } catch (e) {
        if (mounted) notifyUser(context, errorMessage(e));
      }
    } else {
      await openProperty(context, service, widget.role, id);
    }
    if (mounted) refresh();
  }

  void refresh() => setState(() {
    data = service.map(
      sector: sector,
      layer: layer == 'campaigns' ? 'properties' : layer,
      from: (layer == 'inspections' || layer == 'cases') ? from : null,
      to: (layer == 'inspections' || layer == 'cases') ? to : null,
    );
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
                        key: const ValueKey('territory-map-layer'),
                        initialValue: layer,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Capa'),
                        items: [
                          const DropdownMenuItem(
                            value: 'properties',
                            child: Text('Prevención y padrón de inmuebles'),
                          ),
                          const DropdownMenuItem(
                            value: 'sectors',
                            child: Text('Resumen de sectores'),
                          ),
                          if (widget.role == 'admin')
                            const DropdownMenuItem(
                              value: 'campaigns',
                              child: Text('Campañas de fumigación'),
                            ),
                          if (!citizen)
                            const DropdownMenuItem(
                              value: 'inspections',
                              child: Text('Visitas de inspección'),
                            ),
                          if (widget.role != 'worker' || widget.caseAccess)
                            const DropdownMenuItem(
                              value: 'cases',
                              child: Text('Casos de dengue'),
                            ),
                        ],
                        onChanged: (v) {
                          layer = v ?? 'properties';
                          from = to = null;
                          refresh();
                        },
                      ),
                      if (layer == 'inspections' ||
                          (layer == 'cases' &&
                              widget.caseAccess &&
                              !citizen)) ...[
                        const SizedBox(height: 12),
                        Text(
                          layer == 'cases'
                              ? 'Fecha de diagnóstico (por defecto trimestre actual)'
                              : 'Fecha programada de visita',
                        ),
                        DateFilter(
                          label: 'Desde',
                          value: from,
                          onChanged: (v) => setState(() => from = v),
                        ),
                        DateFilter(
                          label: 'Hasta',
                          value: to,
                          onChanged: (v) => setState(() => to = v),
                        ),
                        OutlinedButton(
                          onPressed: () {
                            if (from != null &&
                                to != null &&
                                from!.compareTo(to!) > 0) {
                              notifyUser(
                                context,
                                'Selecciona un período válido.',
                              );
                            } else {
                              refresh();
                            }
                          },
                          child: const Text('Aplicar período'),
                        ),
                      ],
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
                if (layer == 'campaigns')
                  CampaignMapLayer(
                    api: widget.api,
                    settings: config,
                    sector: sector,
                  )
                else ...[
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
                      onOpen: openMarker,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 14,
                    runSpacing: 8,
                    children: [
                      if (layer == 'cases') ...[
                        const _Legend(
                          Icons.crop_square,
                          'Sector con datos agregados',
                        ),
                        if (widget.caseAccess && !citizen)
                          const _Legend(
                            Icons.home,
                            'Vivienda con reporte (acceso restringido)',
                          ),
                      ] else ...[
                        const _Legend(Icons.home, 'Inmueble autorizado'),
                        const _Legend(
                          Icons.location_on_outlined,
                          'Ubicación compartida',
                        ),
                        if (citizen && layer == 'properties')
                          const _Legend(
                            Icons.shield_outlined,
                            'Ficha preventiva compartida',
                          ),
                        const _Legend(
                          Icons.crop_square,
                          'Perímetro configurado',
                        ),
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
                    ],
                  ),
                  if (citizen && layer == 'properties')
                    const Text(
                      'Toca un marcador o una ficha del listado para consultar la prevención que su titular ha autorizado.',
                    ),
                  const SizedBox(height: 12),
                  if (layer == 'cases')
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Período: ${result['period_from']} – ${result['period_to']}. $caseNotice',
                      ),
                    ),
                  RecordPages<Json>(
                    items: sectors,
                    builder: (context, page, start) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final s in page)
                          Panel(
                            child: RecordTile(
                              icon: Icons.map_outlined,
                              title: s['name'] as String,
                              subtitle: layer == 'cases'
                                  ? caseSummaryText(s)
                                  : '${s['registered']} inmueble(s) registrado(s) · ${s['evaluated']} con revisión vigente completa\n'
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
                      ],
                    ),
                  ),
                  if (pins.any((p) => p['id'] != null) &&
                      (!citizen || layer == 'properties'))
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            citizen
                                ? 'Viviendas con ficha disponible'
                                : 'Inmuebles visibles',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          RecordPages<Json>(
                            items: pins.where((p) => p['id'] != null),
                            builder: (context, page, start) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final p in page)
                                  if (p['id'] != null)
                                    ListTile(
                                      leading: Icon(
                                        layer == 'inspections'
                                            ? visitIcon(p['inspection_status'])
                                            : Icons.home_outlined,
                                      ),
                                      title: Text(p['code'] as String),
                                      subtitle: layer == 'inspections'
                                          ? Text(
                                              visitLabel(
                                                p['inspection_status'],
                                              ),
                                            )
                                          : layer == 'cases'
                                          ? Text('${p['reported']} reportados')
                                          : citizen
                                          ? Text(
                                              preventionLabel(
                                                p['prevention_status'],
                                              ),
                                            )
                                          : null,
                                      trailing: const Icon(Icons.chevron_right),
                                      onTap: () =>
                                          openMarker(p['id'] as String),
                                    ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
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
