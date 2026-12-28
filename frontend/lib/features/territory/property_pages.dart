import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../../core/theme.dart';
import '../../core/record_labels.dart';
import 'map_canvas.dart';
import 'property_editor.dart';
import 'territory_api.dart';
import '../prevention/home_prevention.dart';
import '../inspections/inspection_pages.dart';
import '../prevention/prevention_status.dart';
import '../cases/cases_page.dart';

String statusLabel(dynamic value) =>
    const {
      'active': 'Activo',
      'inactive': 'Inactivo',
      'archived': 'Archivado',
    }[value] ??
    'Estado no reconocido';
String linkLabel(dynamic value) =>
    const {
      'pending': 'Pendiente',
      'approved': 'Aprobado',
      'rejected': 'Rechazado',
      'revoked': 'Revocado',
    }[value] ??
    'Estado no reconocido';
String localDate(dynamic value) {
  final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  if (date == null) return '';
  String p(int n) => n.toString().padLeft(2, '0');
  return '${p(date.day)}/${p(date.month)}/${date.year} ${p(date.hour)}:${p(date.minute)}';
}

class PropertiesPage extends StatefulWidget {
  const PropertiesPage({super.key, required this.api, required this.role});
  final ApiClient api;
  final String role;
  @override
  State<PropertiesPage> createState() => _PropertiesPageState();
}

class _PropertiesPageState extends State<PropertiesPage> {
  late final service = TerritoryApi(widget.api);
  late Future<List<Json>> items = load();
  late Future<List<Json>> sectors = service.sectors();
  final search = TextEditingController();
  String? sector, status;
  int offset = 0;
  bool get citizen => widget.role == 'citizen';
  Future<List<Json>> load() => service.properties(
    sector: sector,
    status: status,
    search: search.text,
    offset: offset,
  );
  void refresh({bool reset = false}) => setState(() {
    if (reset) offset = 0;
    items = load();
  });
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> create() async {
    if (await openPropertyEditor(context, service, widget.role) == true &&
        mounted) {
      refresh(reset: true);
    }
  }

  Future<void> open(String id) async {
    await openProperty(context, service, widget.role, id);
    if (mounted) refresh();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeading(
        citizen ? 'Mi vivienda' : 'Padrón de inmuebles',
        citizen
            ? 'Administra tus viviendas vinculadas y sus espacios.'
            : 'Consulta y gestiona los inmuebles de tu territorio.',
        action: FilledButton.icon(
          onPressed: create,
          icon: const Icon(Icons.add_home_outlined),
          label: Text(citizen ? 'Registrar vivienda' : 'Nuevo inmueble'),
        ),
      ),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: search,
              decoration: InputDecoration(
                labelText: 'Buscar por dirección o código',
                suffixIcon: IconButton(
                  tooltip: 'Buscar',
                  onPressed: () => refresh(reset: true),
                  icon: const Icon(Icons.search),
                ),
              ),
              onSubmitted: (_) => refresh(reset: true),
            ),
            const SizedBox(height: 12),
            if (!citizen)
              AsyncPanel(
                future: sectors,
                retry: () => setState(() {
                  sectors = service.sectors();
                }),
                builder: (values) => DropdownButtonFormField<String>(
                  initialValue: sector ?? '',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Sector'),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Todos los sectores'),
                    ),
                    for (final s in values)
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
                    refresh(reset: true);
                  },
                ),
              ),
            if (!citizen) const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: status ?? '',
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Estado'),
              items: [
                const DropdownMenuItem(value: '', child: Text('Todos')),
                for (final e in ['active', 'inactive', 'archived'])
                  DropdownMenuItem(value: e, child: Text(statusLabel(e))),
              ],
              onChanged: (v) {
                status = v == '' ? null : v;
                refresh(reset: true);
              },
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      AsyncPanel(
        future: items,
        retry: () => refresh(),
        builder: (values) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (values.isEmpty)
              EmptyBox(
                citizen
                    ? 'No hay viviendas vinculadas. Registra la tuya o solicita un vínculo desde Vínculos.'
                    : 'No se encontraron inmuebles con estos filtros.',
              ),
            for (final p in values.take(recordPageSize))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  padding: const EdgeInsets.all(14),
                  child: RecordTile(
                    icon: Icons.home_outlined,
                    title: p['code'] as String,
                    subtitle:
                        '${p['address']} · ${p['sector_name']}\n${p['floors']} piso(s) · ${p['type_label']}',
                    actions: [
                      PreventionBadge(p['prevention_status']),
                      StatusChip(
                        p['status'] == 'active',
                        onText: 'Activo',
                        offText: statusLabel(p['status']),
                      ),
                      TextButton.icon(
                        onPressed: () => open(p['id'] as String),
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('Ver ficha'),
                      ),
                    ],
                  ),
                ),
              ),
            Row(
              children: [
                IconButton(
                  tooltip: 'Página anterior',
                  onPressed: offset == 0
                      ? null
                      : () {
                          offset -= recordPageSize;
                          refresh();
                        },
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    'Página ${offset ~/ recordPageSize + 1}',
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: 'Página siguiente',
                  onPressed: values.length <= recordPageSize
                      ? null
                      : () {
                          offset += recordPageSize;
                          refresh();
                        },
                  icon: const Icon(Icons.chevron_right),
                ),
                IconButton(
                  tooltip: 'Actualizar',
                  onPressed: () => refresh(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}

Future<void> openProperty(
  BuildContext context,
  TerritoryApi service,
  String role,
  String id,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => PropertyDetailPage(service: service, role: role, id: id),
  ),
);

class PropertyDetailPage extends StatefulWidget {
  const PropertyDetailPage({
    super.key,
    required this.service,
    required this.role,
    required this.id,
  });
  final TerritoryApi service;
  final String role, id;
  @override
  State<PropertyDetailPage> createState() => _PropertyDetailPageState();
}

class _PropertyDetailPageState extends State<PropertyDetailPage> {
  late Future<Json> future = widget.service.detail(widget.id);
  int historyOffset = 0;
  late Future<List<Json>> history = widget.service.history(
    widget.id,
    historyOffset,
  );
  late Future<MapSettings> settings = widget.service.settings();
  bool busy = false;
  bool get admin => widget.role == 'admin';
  bool get citizen => widget.role == 'citizen';
  void reload() => setState(() {
    future = widget.service.detail(widget.id);
    historyOffset = 0;
    history = widget.service.history(widget.id, historyOffset);
  });
  Future<void> edit(Json p) async {
    if (await openPropertyEditor(context, widget.service, widget.role, p) ==
            true &&
        mounted) {
      reload();
    }
  }

  Future<void> updateShare(
    Json p,
    bool enabled, {
    bool? sharePrevention,
    bool? shareCampaign,
  }) async {
    final preventive = enabled && (sharePrevention ?? p['share_prevention'] == true);
    final campaign = enabled && (shareCampaign ?? p['share_campaign'] == true);
    if (enabled &&
        (p['share_location'] != true ||
            (preventive && p['share_prevention'] != true) ||
            (campaign && p['share_campaign'] != true))) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(
            shareCampaign == true
                ? 'Compartir avance de fumigación'
                : preventive
                ? 'Compartir estado preventivo'
                : 'Compartir ubicación exacta',
          ),
          content: Text(
            shareCampaign == true
                ? 'Los vecinos autorizados podrán ver si tu vivienda ya recibió la intervención de una campaña o ronda. No verán datos personales, incidencias, trabajadores ni datos sanitarios. Puedes revocar este permiso.'
                : preventive
                ? 'Los ciudadanos de tu sector podrán ver el estado preventivo declarado en tu marcador. No se compartirán puntos individuales, identidad, evidencias o datos sanitarios. Puedes revocar este permiso.'
                : 'Los ciudadanos vinculados a otras viviendas de tu sector podrán ver un marcador de ubicación, sin nombre, dirección, historial ni datos sanitarios. Puedes revocar esta autorización en cualquier momento.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Autorizar'),
            ),
          ],
        ),
      );
      if (yes != true) return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    try {
      await widget.service.api.request(
        'PATCH',
        '/properties/${widget.id}/share',
        body: {
          'version': p['version'],
          'share_location': enabled,
          'share_prevention': preventive,
          'share_campaign': campaign,
        },
      );
      if (mounted) reload();
    } catch (e) {
      if (mounted) notifyUser(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> changeStatus(Json p) async {
    final ok = await editDialog(
      context,
      'Cambiar estado del inmueble',
      [
        FieldSpec(
          'status',
          'Estado',
          initial: p['status'],
          options: const {
            'active': 'Activo',
            'inactive': 'Inactivo',
            'archived': 'Archivado',
          },
        ),
        const FieldSpec(
          'reason',
          'Motivo (se conserva el historial)',
          minLength: 3,
          maxLength: 300,
        ),
      ],
      (v) async {
        await widget.service.api.request(
          'PATCH',
          '/properties/${widget.id}/status',
          body: {...v, 'version': p['version']},
        );
      },
    );
    if (ok == true && mounted) reload();
  }

  Future<void> resolve(Json p) async {
    final ok = await editDialog(
      context,
      'Resolver duplicado',
      [
        const FieldSpec(
          'code',
          'Código del inmueble principal',
          minLength: 8,
          maxLength: 32,
        ),
        const FieldSpec(
          'reason',
          'Motivo del archivado; vínculos e historial previos permanecen',
          minLength: 3,
          maxLength: 300,
        ),
      ],
      (v) async {
        final candidates = await widget.service.properties(
          search: v['code'].toString(),
          status: 'active',
        );
        final canonical = candidates
            .where((e) => e['code'] == v['code'].toString().toUpperCase())
            .firstOrNull;
        if (canonical == null) {
          throw const ApiFailure(
            'No se encontró el inmueble principal activo.',
          );
        }
        await widget.service.api.request(
          'POST',
          '/properties/${widget.id}/resolve-duplicate',
          body: {
            'canonical_id': canonical['id'],
            'version': p['version'],
            'reason': v['reason'],
          },
        );
      },
      saveLabel: 'Archivar duplicado',
    );
    if (ok == true && mounted) reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Ficha del inmueble'),
      actions: [
        IconButton(
          tooltip: 'Actualizar ficha',
          onPressed: reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: AsyncPanel(
      future: future,
      retry: reload,
      builder: (p) => SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeading(
                  p['code'] as String,
                  '${p['sector_name']} · ${p['type_label']}',
                ),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 5,
                        children: [
                          StatusChip(
                            p['status'] == 'active',
                            onText: 'Activo',
                            offText: statusLabel(p['status']),
                          ),
                          PreventionBadge(p['prevention_status']),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        p['address'] as String,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if ((p['reference'] as String).isNotEmpty)
                        Text(p['reference'] as String),
                      Text(
                        '${p['floors']} piso(s) · origen: ${p['location_source'] == 'gps' ? 'GPS' : 'Manual'}',
                      ),
                      Text(
                        'Alta: ${p['created_at_local'] ?? localDate(p['created_at'])} · ${p['created_by']}',
                      ),
                      Text(
                        'Último cambio: ${p['updated_at_local'] ?? localDate(p['updated_at'])} · ${p['updated_by']}',
                      ),
                      if (p['duplicate_of_id'] != null)
                        const Text(
                          'Archivado como duplicado. El historial permanece.',
                        ),
                      if ((p['overlapping_sectors'] as List?)?.isNotEmpty ==
                          true)
                        Text(
                          'Coincide también con: ${(p['overlapping_sectors'] as List).join(', ')}',
                        ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (p['status'] != 'archived' ||
                              (admin && p['duplicate_of_id'] == null))
                            FilledButton.icon(
                              onPressed: () => edit(p),
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('Editar ficha'),
                            ),
                          if (admin)
                            OutlinedButton(
                              onPressed: () => changeStatus(p),
                              child: const Text('Cambiar estado'),
                            ),
                          if (admin && p['duplicate_of_id'] == null)
                            OutlinedButton(
                              onPressed: () => resolve(p),
                              child: const Text('Resolver duplicado'),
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
                        'Prevención e inventario',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (p['prevention_counts'] is Map)
                        Text(
                          '${p['prevention_counts']['active']} activo(s) · ${p['prevention_counts']['protected']} protegido(s) · ${p['prevention_counts']['risk']} en riesgo · ${p['prevention_counts']['pending']} pendiente(s)',
                        ),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => HomePreventionPage(
                                api: widget.service.api,
                                id: widget.id,
                              ),
                            ),
                          );
                          if (mounted) reload();
                        },
                        icon: const Icon(Icons.water_drop_outlined),
                        label: const Text('Puntos de agua y revisión'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => InspectionHomePage(
                                api: widget.service.api,
                                role: widget.role,
                                propertyId: widget.id,
                              ),
                            ),
                          );
                          if (mounted) reload();
                        },
                        icon: const Icon(Icons.assignment_outlined),
                        label: const Text('Inspecciones y seguimientos'),
                      ),
                      if (citizen) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => Scaffold(
                                appBar: AppBar(
                                  title: const Text('Casos de mi vivienda'),
                                ),
                                body: SingleChildScrollView(
                                  padding: const EdgeInsets.all(16),
                                  child: CasesPage(
                                    api: widget.service.api,
                                    role: widget.role,
                                    staff: false,
                                    verify: false,
                                    property: p,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.health_and_safety_outlined),
                          label: const Text('Reportes de dengue'),
                        ),
                      ],
                    ],
                  ),
                ),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Ubicación',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text('${p['latitude']}, ${p['longitude']}'),
                      const SizedBox(height: 8),
                      AsyncPanel(
                        future: settings,
                        retry: () => setState(() {
                          settings = widget.service.settings();
                        }),
                        builder: (config) => TerritoryMap(
                          settings: MapSettings(
                            config.center,
                            16,
                            config.tileUrl,
                          ),
                          focus: GeoPoint.fromJson(p),
                          selected: GeoPoint.fromJson(p),
                          height: 260,
                        ),
                      ),
                      if (citizen &&
                          p['can_share'] == true &&
                          p['share_location'] == true)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Compartir estado preventivo'),
                          subtitle: const Text(
                            'Opcional: solo el estado declarado del inmueble, sin detalle privado.',
                          ),
                          value: p['share_prevention'] == true,
                          onChanged: busy
                              ? null
                              : (v) => updateShare(p, true, sharePrevention: v),
                        ),
                      if (citizen && p['can_share'] == true && p['share_location'] == true)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Compartir avance de fumigación'),
                          subtitle: const Text('Publicar solamente si se realizó la intervención en el mapa comunitario.'),
                          value: p['share_campaign'] == true,
                          onChanged: busy ? null : (v) => updateShare(p, true, shareCampaign: v),
                        ),
                      if (citizen &&
                          (p['can_share'] == true ||
                              p['share_location'] == true))
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Compartir ubicación con mi sector',
                          ),
                          subtitle: const Text(
                            'Solo un marcador, sin datos privados. Consentimiento revocable.',
                          ),
                          value: p['share_location'] == true,
                          onChanged: busy
                              ? null
                              : (v) {
                                  if (!v || p['can_share'] == true) {
                                    updateShare(p, v);
                                  }
                                },
                        ),
                    ],
                  ),
                ),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Pisos y espacios',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if ((p['spaces'] as List).isEmpty)
                        const Text('Todavía no hay espacios registrados.'),
                      RecordPages<Json>(
                        items: jsonList(p['spaces']),
                        builder: (context, page, start) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final s in page)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(
                                  Icons.meeting_room_outlined,
                                  color: teal,
                                ),
                                title: Text(s['name'] as String),
                                subtitle: Text(
                                  'Piso ${s['floor']} · ${s['type_label']}',
                                ),
                                trailing: s['active'] == true
                                    ? null
                                    : const Text('Archivado'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (!citizen)
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Ciudadanos vinculados',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        if ((p['residents'] as List?)?.isEmpty ?? true)
                          const Text('Aún sin vínculos aprobados.'),
                        RecordPages<Json>(
                          items: jsonList(p['residents'] ?? []),
                          builder: (context, page, start) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final r in page)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(Icons.person_outline),
                                  title: Text(r['name'] as String),
                                  subtitle: Text(
                                    '${r['email']}\n${r['phone'] ?? 'Sin teléfono'}',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Historial de registro',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      AsyncPanel(
                        future: history,
                        retry: () => setState(
                          () => history = widget.service.history(
                            widget.id,
                            historyOffset,
                          ),
                        ),
                        builder: (events) => Column(
                          children: [
                            for (final e in events.take(recordPageSize))
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.history),
                                title: Text(auditActionLabel(e['action'])),
                                subtitle: Text(
                                  '${e['actor'] ?? 'Sistema'} · ${e['occurred_at_local'] ?? localDate(e['occurred_at'])}',
                                ),
                              ),
                            if (events.isEmpty)
                              const Text('Todavía no hay eventos.'),
                            Pagination(
                              offset: historyOffset,
                              count: events.length,
                              change: (value) => setState(() {
                                historyOffset = value;
                                history = widget.service.history(
                                  widget.id,
                                  historyOffset,
                                );
                              }),
                            ),
                          ],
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
