import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../inspections/inspection_forms.dart';
import '../territory/map_canvas.dart';
import '../territory/territory_api.dart';
import 'campaign_api.dart';
import 'community_campaign.dart';
import 'campaign_plan.dart';
import 'campaign_roster.dart';
import 'campaign_status.dart';
import 'campaign_task.dart';

class CampaignsPage extends StatefulWidget {
  const CampaignsPage({super.key, required this.api, required this.role});
  final ApiClient api;
  final String role;
  @override
  State<CampaignsPage> createState() => _CampaignsPageState();
}

class _CampaignsPageState extends State<CampaignsPage> {
  late final service = CampaignApi(widget.api);
  int offset = 0;
  late Future<List<Json>> data = service.list(offset);
  Timer? timer;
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

  void refresh() => setState(() {
    data = service.list(offset);
  });
  Future<void> create() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => CampaignPlanPage(service: service)),
    );
    if (mounted && saved == true) {
      offset = 0;
      refresh();
    }
  }

  Future<void> open(Json c) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CampaignDetailPage(
          service: service,
          id: c['id'] as String,
          role: widget.role,
        ),
      ),
    );
    if (mounted) refresh();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeading(
        widget.role == 'citizen'
            ? 'Campañas de mi zona'
            : 'Campañas de fumigación',
        widget.role == 'admin'
            ? 'Planifica jornadas, coordina brigadas y supervisa la cobertura por ronda.'
            : widget.role == 'worker'
            ? 'Consulta tus tareas asignadas y registra cada visita.'
            : 'Consulta jornadas anunciadas y la agenda de tu vivienda vinculada.',
        action: Wrap(
          spacing: 8,
          children: [
            IconButton(
              tooltip: 'Actualizar campañas',
              onPressed: refresh,
              icon: const Icon(Icons.refresh),
            ),
            if (widget.role == 'admin')
              FilledButton.icon(
                onPressed: create,
                icon: const Icon(Icons.add),
                label: const Text('Nueva campaña'),
              ),
          ],
        ),
      ),
      AsyncPanel(
        future: data,
        retry: refresh,
        builder: (items) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (items.isEmpty)
              const EmptyBox('No hay campañas disponibles en este momento.'),
            for (final c in items.take(recordPageSize))
              Panel(
                child: RecordTile(
                  icon: Icons.event_note_outlined,
                  title: '${c['name']}',
                  subtitle:
                      '${campaignLabel(c['status'])} · ${c['start_date']} — ${c['end_date']}\n${jsonList(c['sectors']).map((s) => s['name']).join(', ')}\n${jsonList(c['rounds']).length} rondas',
                  actions: [
                    OutlinedButton.icon(
                      onPressed: () => open(c),
                      icon: const Icon(Icons.arrow_forward),
                      label: const Text('Ver campaña'),
                    ),
                  ],
                ),
              ),
            Pagination(
              offset: offset,
              count: items.length,
              change: (v) {
                offset = v;
                refresh();
              },
            ),
          ],
        ),
      ),
    ],
  );
}

class CampaignDetailPage extends StatefulWidget {
  const CampaignDetailPage({
    super.key,
    required this.service,
    required this.id,
    required this.role,
  });
  final CampaignApi service;
  final String id, role;
  @override
  State<CampaignDetailPage> createState() => _CampaignDetailPageState();
}

class _CampaignDetailPageState extends State<CampaignDetailPage> {
  bool get admin => widget.role == 'admin';
  bool get citizen => widget.role == 'citizen';
  late Future<Json> data = widget.service.detail(widget.id);
  String? round, sector, status, worker;
  int offset = 0, mapOffset = 0;
  bool mapMode = false, removed = false;
  Future<Json>? mapData;
  Future<MapSettings>? settings;
  late Future<List<Json>> tasks = loadTasks();
  Timer? timer;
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

  Future<List<Json>> loadTasks() => widget.service.tasks(
    widget.id,
    round: round,
    sector: sector,
    status: status,
    worker: worker,
    removed: removed,
    offset: offset,
  );
  void loadMap() {
    if (round != null) {
      mapData = widget.service.map(
        widget.id,
        round!,
        sector: sector,
        offset: mapOffset,
      );
      settings ??= TerritoryApi(widget.service.api).settings();
    }
  }

  void refresh({bool reset = false}) => setState(() {
    if (reset) {
      offset = 0;
      mapOffset = 0;
    }
    data = widget.service.detail(widget.id);
    tasks = loadTasks();
    if (mapMode) loadMap();
  });
  void rowsChanged() => setState(() {
    offset = 0;
    mapOffset = 0;
    tasks = loadTasks();
    if (mapMode) loadMap();
  });
  Future<void> openPage(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) refresh();
  }

  Future<void> openTask(String id) =>
      openPage(CampaignTaskPage(service: widget.service, id: id));
  bool editable(Json c) =>
      admin && ['draft', 'scheduled', 'in_progress'].contains(c['status']);

  Future<void> transition(Json c, String next) async {
    final closing = next == 'completed';
    final pending = c['progress']?['pending'] ?? 0;
    final saved = await commandForm(
      context,
      title: campaignLabel(next),
      submitLabel: closing ? 'Confirmar cierre' : 'Confirmar cambio',
      description: closing
          ? 'Quedarán $pending tareas sin realizar. No se modificarán sus estados.'
          : next == 'scheduled'
          ? 'La campaña será visible para los ciudadanos y trabajadores asignados. Las tareas aún no se pueden ejecutar.'
          : next == 'cancelled'
          ? 'Conserva el historial y bloquea nuevas operaciones.'
          : 'Habilita el registro de las jornadas cuando llegue su fecha.',
      fields: [
        if (closing && pending != 0)
          const CommandField(
            'ack',
            'Confirmación de pendientes',
            options: {'yes': 'Entiendo: las pendientes seguirán sin realizar'},
          ),
        CommandField(
          'reason',
          'Motivo u observación',
          required: next == 'cancelled' || (closing && pending != 0),
          lines: 3,
        ),
      ],
      onSubmit: (body) => widget.service.command(widget.id, 'transition', {
        'request_id': body['request_id'],
        'version': c['version'],
        'status': next,
        'reason': body['reason'],
        'acknowledge_pending': body['ack'] == 'yes',
      }),
    );
    if (mounted && saved == true) refresh();
  }

  Future<void> remove(Json c, Json t) async {
    final saved = await commandForm(
      context,
      title: 'Retirar vivienda objetivo',
      submitLabel: 'Retirar del padrón',
      description:
          'Se retira ${t['code']} de todas las rondas, sin borrar su historial. No se permite retirar una vivienda con una intervención realizada válida.',
      fields: const [CommandField('reason', 'Motivo del retiro', lines: 3)],
      onSubmit: (body) => widget.service.command(widget.id, 'targets', {
        ...body,
        'version': c['version'],
        'mode': 'remove',
        'property_ids': [t['property_id']],
      }),
    );
    if (mounted && saved == true) refresh();
  }

  Widget select(
    String title,
    String? value,
    List<Json> values,
    ValueChanged<String?> onChanged,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('$title:$value'),
    initialValue: values.any((v) => v['id'] == value) ? value : null,
    isExpanded: true,
    decoration: InputDecoration(labelText: title),
    items: [
      const DropdownMenuItem<String>(value: null, child: Text('Todos')),
      for (final item in values)
        DropdownMenuItem(
          value: item['id'] as String,
          child: Text('${item['name']}', overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: onChanged,
  );

  Widget progress(Json p, String title) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 5),
      Text(
        '${p['performed'] ?? p['complete']} de ${p['total']} · ${p['percent'] == null ? 'Sin objetivos' : "${p['percent']}%"}',
      ),
      const SizedBox(height: 5),
      LinearProgressIndicator(
        value: ((p['percent'] ?? 0) as num).toDouble() / 100,
      ),
    ],
  );

  Widget summary(Json c) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          campaignLabel(c['status']),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text('${c['start_date']} — ${c['end_date']}'),
        Text(jsonList(c['sectors']).map((s) => s['name']).join(', ')),
        if ('${c['announcement'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Aviso: ${c['announcement']}'),
        ],
        if (admin) ...[
          const SizedBox(height: 8),
          Text('Motivo: ${c['reason']}'),
          if ('${c['description']}'.isNotEmpty) Text('${c['description']}'),
          if ('${c['notes']}'.isNotEmpty) Text('Observaciones: ${c['notes']}'),
        ],
        if (!citizen) ...[
          const Divider(),
          progress(
            c['progress'] as Json,
            admin
                ? 'Avance de tareas de todas las rondas'
                : 'Avance de mis tareas',
          ),
          if (admin) ...[
            const SizedBox(height: 12),
            progress(
              c['coverage'] as Json,
              'Viviendas con todas las rondas realizadas',
            ),
            Text(
              'Tareas sin realizar: ${c['progress']['pending']} · Sin responsable: ${c['unassigned']}',
            ),
          ],
        ],
        const SizedBox(height: 12),
        Text('Jornadas', style: Theme.of(context).textTheme.titleMedium),
        RecordPages<Json>(
          items: jsonList(c['rounds']),
          builder: (context, page, start) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final r in page)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_available),
                  title: Text('${r['name']} · ${r['schedule_date']}'),
                  subtitle: citizen
                      ? null
                      : Text(
                          '${r['progress']['performed']} de ${r['progress']['total']} realizadas',
                        ),
                ),
            ],
          ),
        ),
        if (admin)
          ExpansionTile(
            title: const Text('Avance por sector y trabajador'),
            children: [
              RecordPages<Json>(
                items: jsonList(c['sectors']),
                builder: (context, page, start) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final s in page)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: progress(s['progress'] as Json, '${s['name']}'),
                      ),
                  ],
                ),
              ),
              RecordPages<Json>(
                items: jsonList(c['workers']),
                builder: (context, page, start) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final w in page)
                      ListTile(
                        title: Text('${w['name']}'),
                        subtitle: Text(
                          'Asignadas: ${w['assigned']['total']} · Realizadas en sus tareas: ${w['assigned']['performed']} · Ejecución personal: ${w['executed']}',
                        ),
                      ),
                  ],
                ),
              ),
              const Text(
                'Una tarea de brigada se cuenta una vez en el total; el ejecutor individual se distingue de los responsables asignados.',
              ),
            ],
          ),
        if (admin) ...[
          const Divider(),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (c['status'] == 'draft')
                OutlinedButton.icon(
                  onPressed: () => openPage(
                    CampaignPlanPage(service: widget.service, existing: c),
                  ),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Editar borrador'),
                ),
              if (editable(c)) ...[
                FilledButton.icon(
                  onPressed: () => openPage(
                    CampaignRosterPage(service: widget.service, campaign: c),
                  ),
                  icon: const Icon(Icons.add_location_alt_outlined),
                  label: const Text('Añadir viviendas'),
                ),
                OutlinedButton.icon(
                  onPressed: () => openPage(
                    CampaignAssignmentPage(
                      service: widget.service,
                      campaign: c,
                    ),
                  ),
                  icon: const Icon(Icons.groups_outlined),
                  label: const Text('Asignar responsables'),
                ),
              ],
              if (c['status'] == 'draft')
                FilledButton(
                  onPressed: () => transition(c, 'scheduled'),
                  child: const Text('Programar'),
                ),
              if (c['status'] == 'scheduled')
                FilledButton(
                  onPressed: () => transition(c, 'in_progress'),
                  child: const Text('Iniciar campaña'),
                ),
              if (c['status'] == 'in_progress')
                FilledButton(
                  onPressed: () => transition(c, 'completed'),
                  child: const Text('Cerrar campaña'),
                ),
              if (editable(c))
                OutlinedButton(
                  onPressed: () => transition(c, 'cancelled'),
                  child: const Text('Cancelar campaña'),
                ),
              OutlinedButton.icon(
                onPressed: () => openPage(
                  CampaignHistoryPage(service: widget.service, id: widget.id),
                ),
                icon: const Icon(Icons.history),
                label: const Text('Historial'),
              ),
            ],
          ),
        ],
      ],
    ),
  );

  Widget taskList(Json c) => AsyncPanel(
    future: tasks,
    retry: rowsChanged,
    builder: (items) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (items.isEmpty)
          EmptyBox(
            citizen
                ? 'No hay intervenciones previstas para tu vivienda en esta campaña.'
                : 'No hay tareas para esta selección.',
          ),
        for (final t in items.take(recordPageSize))
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${t['code']}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (!citizen)
                  Text('${t['address']} · ${t['sector']} · ${t['round']}'),
                if (citizen)
                  Text(
                    '${jsonList(c['rounds']).firstWhere((r) => r['id'] == t['round_id'])['name']}',
                  ),
                Text('Fecha prevista: ${t['schedule_date']}'),
                if (t['next_date'] != null)
                  Text('Reprogramada: ${t['next_date']}'),
                InterventionBadge(
                  t['active'] == false ? 'removed' : t['status'],
                ),
                if (!citizen) ...[
                  Text(
                    'Responsables: ${jsonList(t['assignees']).map((w) => w['name']).join(', ').isEmpty ? 'Sin asignar' : jsonList(t['assignees']).map((w) => w['name']).join(', ')}',
                  ),
                  if (t['executor'] != null) Text('Ejecutor: ${t['executor']}'),
                  if (t['location_changed'] == true)
                    const Text('Ubicación/estado modificado; revisar padrón.'),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () => openTask(t['id'] as String),
                        child: const Text('Ver intervención'),
                      ),
                      if (editable(c) &&
                          t['active'] == true &&
                          t['status'] != 'performed') ...[
                        TextButton(
                          onPressed: () => openPage(
                            CampaignAssignmentPage(
                              service: widget.service,
                              campaign: c,
                              task: t,
                            ),
                          ),
                          child: const Text('Asignar vivienda'),
                        ),
                        TextButton(
                          onPressed: () => remove(c, t),
                          child: const Text('Retirar del padrón'),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        Pagination(
          offset: offset,
          count: items.length,
          change: (v) => setState(() {
            offset = v;
            tasks = loadTasks();
          }),
        ),
      ],
    ),
  );

  Widget map(Json c) => AsyncPanel(
    future: mapData!,
    retry: () => setState(loadMap),
    builder: (value) => AsyncPanel(
      future: settings!,
      retry: () => setState(() {
        settings = TerritoryApi(widget.service.api).settings();
      }),
      builder: (config) {
        final markers = jsonList(value['markers']);
        final polygons = jsonList(value['sectors'])
            .map((s) => polygonPoints(s['boundary']))
            .where((p) => p.isNotEmpty)
            .toList();
        return Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TerritoryMap(
                settings: MapSettings(config.center, 15, config.tileUrl),
                focus: centerOf(
                  markers.map(GeoPoint.fromJson).toList(),
                  config.center,
                ),
                markers: markers,
                polygons: polygons,
                height: 420,
                onOpen: openTask,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final key in interventionStates.keys)
                    if (key != 'removed' && (key != 'outside' || admin))
                      InterventionBadge(key),
                ],
              ),
              const Text(
                'Solo se representa la ronda seleccionada. Los resultados no equivalen a estados preventivos ni casos de dengue.',
              ),
              if (markers.isEmpty)
                const EmptyBox('No hay marcadores para esta selección.'),
              RecordPages<Json>(
                items: jsonList(value['tasks']),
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
                        onTap: () => openTask(t['id'] as String),
                      ),
                  ],
                ),
              ),
              Wrap(
                spacing: 10,
                children: [
                  OutlinedButton(
                    onPressed: mapOffset == 0
                        ? null
                        : () => setState(() {
                            mapOffset -= 100;
                            loadMap();
                          }),
                    child: const Text('Mapa anterior'),
                  ),
                  OutlinedButton(
                    onPressed: value['has_more'] != true
                        ? null
                        : () => setState(() {
                            mapOffset += 100;
                            loadMap();
                          }),
                    child: const Text('Mapa siguiente'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Detalle de campaña'),
      actions: [
        IconButton(
          tooltip: 'Actualizar',
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: AsyncPanel(
            future: data,
            retry: refresh,
            builder: (c) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeading(
                  '${c['name']}',
                  citizen
                      ? 'Información de tu sector y vivienda.'
                      : 'Seguimiento por ronda e inmueble.',
                ),
                summary(c),
                if (citizen)
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Avance comunitario',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Text(
                          'Consulta las intervenciones de tu zona, por campaña y ronda.',
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: () => openPage(
                            CommunityCampaignPage(
                              service: widget.service,
                              campaign: c,
                            ),
                          ),
                          icon: const Icon(Icons.map_outlined),
                          label: const Text('Ver mapa y avance'),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  citizen ? 'Agenda de mi vivienda' : 'Padrón y tareas',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (!citizen)
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('Listado'),
                              selected: !mapMode,
                              onSelected: (_) =>
                                  setState(() => mapMode = false),
                            ),
                            ChoiceChip(
                              label: const Text('Mapa por ronda'),
                              selected: mapMode,
                              onSelected: (_) => setState(() {
                                mapMode = true;
                                round ??=
                                    jsonList(c['rounds']).first['id'] as String;
                                mapOffset = 0;
                                loadMap();
                                tasks = loadTasks();
                              }),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        select('Ronda', round, jsonList(c['rounds']), (v) {
                          round = mapMode && v == null
                              ? jsonList(c['rounds']).first['id'] as String
                              : v;
                          rowsChanged();
                        }),
                        const SizedBox(height: 8),
                        select('Sector', sector, jsonList(c['sectors']), (v) {
                          sector = v;
                          rowsChanged();
                        }),
                        if (!mapMode) ...[
                          const SizedBox(height: 8),
                          select(
                            'Resultado',
                            status,
                            [
                              for (final e in interventionStates.entries)
                                if (!['outside', 'removed'].contains(e.key))
                                  {'id': e.key, 'name': e.value},
                            ],
                            (v) {
                              status = v;
                              rowsChanged();
                            },
                          ),
                          if (admin) ...[
                            const SizedBox(height: 8),
                            select(
                              'Responsable',
                              worker,
                              jsonList(c['workers']),
                              (v) {
                                worker = v;
                                rowsChanged();
                              },
                            ),
                            SwitchListTile(
                              title: const Text('Incluir objetivos retirados'),
                              value: removed,
                              onChanged: (v) {
                                removed = v;
                                rowsChanged();
                              },
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                if (mapMode && mapData != null) map(c) else taskList(c),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
