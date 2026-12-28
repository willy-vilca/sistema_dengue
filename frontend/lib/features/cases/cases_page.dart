import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../inspections/inspection_status.dart' show isoDate;
import 'case_api.dart';
import 'case_create.dart';
import 'case_detail.dart';

class CasesPage extends StatefulWidget {
  const CasesPage({
    super.key,
    required this.api,
    required this.role,
    required this.staff,
    required this.verify,
    this.property,
  });
  final ApiClient api;
  final String role;
  final bool staff, verify;
  final Json? property;
  @override
  State<CasesPage> createState() => _CasesPageState();
}

class _CasesPageState extends State<CasesPage> {
  late final service = CaseApi(widget.api);
  bool get citizen => widget.role == 'citizen';
  bool get canRead => citizen || widget.staff;
  String? sector, status, from, to;
  int offset = 0;
  bool exporting = false;
  late Future<Json> totals = service.summary();
  late Future<List<Json>> reports = load();
  late final Timer timer;
  List<Json> sectorOptions = [];
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent != false) refresh();
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  Future<List<Json>> load() => service.reports(
    property: widget.property?['id'] as String?,
    sector: sector,
    status: status,
    from: from,
    to: to,
    offset: offset,
  );
  void refresh({bool reset = false}) => setState(() {
    if (reset) offset = 0;
    totals = service.summary(sector: sector, from: from, to: to);
    if (canRead) reports = load();
  });
  Future<void> create() async {
    final home = widget.property ?? await chooseCaseHome(context, widget.api);
    if (home == null || !mounted) return;
    if (await Navigator.push<bool>(
              context,
              MaterialPageRoute(
                builder: (_) => CaseCreatePage(
                  service: service,
                  home: home,
                  citizen: citizen,
                ),
              ),
            ) ==
            true &&
        mounted) {
      refresh(reset: true);
    }
  }

  Future<void> open(Json r) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => CaseDetailPage(
          service: service,
          id: r['id'] as String,
          staff: widget.staff,
          verify: widget.verify,
        ),
      ),
    );
    if (mounted) refresh();
  }

  Future<void> pick(bool start) async {
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse((start ? from : to) ?? '') ?? now,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (selected != null && mounted) {
      final value = isoDate(selected);
      if (start) {
        from = value;
      } else {
        to = value;
      }
      refresh(reset: true);
    }
  }

  Future<void> export() async {
    setState(() => exporting = true);
    try {
      final csv = await service.export(sector: sector, from: from, to: to);
      await Clipboard.setData(ClipboardData(text: csv));
      if (mounted) {
        notifyUser(
          context,
          'CSV agregado copiado. Puedes pegarlo en un archivo de texto o Excel.',
        );
      }
    } catch (e) {
      if (mounted) notifyUser(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeading(
        citizen ? 'Casos en mi hogar' : 'Reportes de dengue',
        citizen
            ? 'Registro privado y panorama comunitario.'
            : 'Seguimiento territorial con acceso restringido.',
        action: canRead
            ? FilledButton.icon(
                onPressed: create,
                icon: const Icon(Icons.add),
                label: const Text('Registrar reporte'),
              )
            : null,
      ),
      const Panel(child: Text(caseNotice)),
      const SizedBox(height: 12),
      if (widget.staff)
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Filtros territoriales y período',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey(sector),
                initialValue: sector ?? '',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Sector'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Todos los sectores autorizados'),
                  ),
                  for (final s in sectorOptions)
                    DropdownMenuItem(
                      value: s['id'] as String,
                      child: Text(s['name'] as String),
                    ),
                ],
                onChanged: (v) {
                  sector = v == '' ? null : v;
                  refresh(reset: true);
                },
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => pick(true),
                    icon: const Icon(Icons.calendar_today),
                    label: Text(from ?? 'Desde'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => pick(false),
                    icon: const Icon(Icons.calendar_today),
                    label: Text(to ?? 'Hasta'),
                  ),
                  TextButton(
                    onPressed: () {
                      from = null;
                      to = null;
                      sector = null;
                      refresh(reset: true);
                    },
                    child: const Text('Restablecer'),
                  ),
                ],
              ),
            ],
          ),
        ),
      const SizedBox(height: 12),
      PageHeading(
        'Panorama territorial',
        'Conteos del período visible; no son cifras oficiales.',
        action: Wrap(
          spacing: 8,
          children: [
            IconButton(
              tooltip: 'Actualizar reportes',
              onPressed: refresh,
              icon: const Icon(Icons.refresh),
            ),
            if (widget.staff)
              OutlinedButton.icon(
                onPressed: exporting ? null : export,
                icon: const Icon(Icons.copy),
                label: const Text('Copiar CSV agregado'),
              ),
          ],
        ),
      ),
      AsyncPanel(
        future: totals,
        retry: refresh,
        builder: (result) {
          final rows = jsonList(result['sectors']);
          if (sector == null && widget.staff) {
            // Options are derived from the server's authorized set. No additional query.
            if (sectorOptions.isEmpty && rows.isNotEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(() => sectorOptions = rows);
              });
            }
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Período: ${result['period_from']} – ${result['period_to']}',
              ),
              if (result['exact'] == false)
                Text(
                  'Vista comunitaria: mínimo ${result['threshold']} viviendas distintas con reportes. Cifras por intervalos; sin ubicaciones ni filtros de fechas.',
                ),
              const SizedBox(height: 8),
              if (rows.isEmpty)
                const EmptyBox('No hay sectores autorizados para consultar.'),
              RecordPages<Json>(
                items: rows,
                builder: (context, page, start) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final row in page)
                      Panel(
                        child: RecordTile(
                          icon: Icons.bar_chart,
                          title: row['name'] as String,
                          subtitle: caseSummaryText(row),
                          actions: const [],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Aviso comunitario: la ausencia de cifras publicadas no significa ausencia de dengue.',
              ),
            ],
          );
        },
      ),
      if (canRead) ...[
        const SizedBox(height: 20),
        PageHeading(
          citizen ? 'Reportes de mi hogar' : 'Registro operativo',
          'Consulta estados y seguimiento.',
        ),
        DropdownButtonFormField<String>(
          initialValue: status ?? '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Estado del reporte'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Todos')),
            for (final s in caseStates.entries)
              DropdownMenuItem(value: s.key, child: Text(s.value)),
          ],
          onChanged: (v) {
            status = v == '' ? null : v;
            refresh(reset: true);
          },
        ),
        const SizedBox(height: 12),
        AsyncPanel(
          future: reports,
          retry: refresh,
          builder: (items) => Column(
            children: [
              if (items.isEmpty)
                const EmptyBox('No hay reportes con estos filtros.'),
              for (final r in items.take(recordPageSize))
                Panel(
                  child: RecordTile(
                    icon: Icons.fact_check_outlined,
                    title: '${r['property_code']} · ${r['diagnosis_date']}',
                    subtitle:
                        '${caseLabel(r['status'])}\n${r['quantity']} declarados · ${r['verified']} verificados\n'
                        '${r['closed'] == true ? 'Seguimiento cerrado' : 'Seguimiento abierto'}',
                    actions: [
                      TextButton(
                        onPressed: () => open(r),
                        child: const Text('Ver reporte'),
                      ),
                    ],
                  ),
                ),
              Wrap(
                spacing: 12,
                children: [
                  OutlinedButton(
                    onPressed: offset == 0
                        ? null
                        : () {
                            offset -= recordPageSize;
                            refresh();
                          },
                    child: const Text('Anterior'),
                  ),
                  OutlinedButton(
                    onPressed: items.length <= recordPageSize
                        ? null
                        : () {
                            offset += recordPageSize;
                            refresh();
                          },
                    child: const Text('Siguiente'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ] else
        const EmptyBox(
          'El acceso a fichas y la verificación dependen de permisos específicos de casos.',
        ),
    ],
  );
}
