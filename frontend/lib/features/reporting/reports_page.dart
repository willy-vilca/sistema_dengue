import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import 'report_filters.dart';
import 'save_file.dart'
    if (dart.library.js_interop) 'save_file_web.dart'
    as file;

class ReportsPage extends StatefulWidget {
  const ReportsPage({
    super.key,
    required this.api,
    required this.caseAccess,
    this.supervision = false,
  });
  final ApiClient api;
  final bool caseAccess, supervision;
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  late String kind = widget.supervision ? 'workers' : 'homes';
  Map<String, String> filters = {};
  int offset = 0;
  bool exporting = false;
  late Future<Json> options = widget.api.get('/admin/report-options');
  late Future<Json> data = load();
  Future<Json> load() => widget.api.get(
    '/admin/reports/$kind',
    query: {...filters, 'offset': '$offset', 'limit': '$recordPageSize'},
  );
  void refresh() => setState(() => data = load());
  void select(String value) => setState(() {
    kind = value;
    offset = 0;
    filters = {};
    data = load();
  });

  Future<void> export(String format) async {
    setState(() => exporting = true);
    try {
      final result = await widget.api.request(
        'POST',
        '/admin/reports/$kind/export',
        query: {...filters, 'format': format},
      ) as Map;
      final saved = await file.saveReport(
        result['filename'] as String,
        result['mime'] as String,
        base64Decode(result['data'] as String),
      );
      if (mounted) {
        notifyUser(
          context,
          saved
              ? 'Archivo generado: ${result['filename']}'
              : 'Guardado cancelado.',
        );
      }
    } catch (e) {
      if (mounted) notifyUser(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  String display(dynamic value) =>
      value == null || value == '' ? '—' : '$value';

  Widget table(Json result) {
    final columns = (result['columns'] as List).cast<String>();
    final rows = (result['rows'] as List).cast<List>();
    return LayoutBuilder(
      builder: (context, constraints) {
        if (rows.isEmpty) {
          return const EmptyBox('No hay registros para los filtros aplicados.');
        }
        if (constraints.maxWidth < 650) {
          return Column(
            children: [
              for (final row in rows)
                Card(
                  child: ExpansionTile(
                    title: Text(display(row.first)),
                    subtitle: Text(
                      row.skip(1).take(2).map(display).join(' · '),
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    children: [
                      for (var i = 0; i < columns.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  columns[i],
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(child: SelectableText(display(row[i]))),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          );
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowColor: WidgetStatePropertyAll(
              Theme.of(context).colorScheme.surfaceContainerHighest,
            ),
            columns: [for (final col in columns) DataColumn(label: Text(col))],
            rows: [
              for (final row in rows)
                DataRow(
                  cells: [
                    for (final cell in row)
                      DataCell(
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 220),
                          child: Text(
                            display(cell),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeading(
        widget.supervision ? 'Supervisión de personal' : 'Reportes operativos',
        widget.supervision
            ? 'Consulta responsabilidades, resultados y actividad atribuible por período y sector.'
            : 'Consulta información consolidada y exporta los resultados con sus filtros.',
        action: IconButton(
          tooltip: 'Actualizar',
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
        ),
      ),
      if (!widget.supervision)
        Panel(
          child: DropdownButtonFormField<String>(
            initialValue: kind,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Tipo de reporte'),
            items: [
              for (final item in reportTitles.entries)
                if (item.key != 'cases' || widget.caseAccess)
                  DropdownMenuItem(value: item.key, child: Text(item.value)),
            ],
            onChanged: exporting
                ? null
                : (value) {
                    if (value != null) select(value);
                  },
          ),
        ),
      if (!widget.caseAccess && !widget.supervision)
        const Text(
          'Los reportes de casos requieren autorización sanitaria específica.',
        ),
      AsyncPanel(
        future: options,
        retry: () =>
            setState(() => options = widget.api.get('/admin/report-options')),
        builder: (value) => ReportFilters(
          key: ValueKey(kind),
          options: value,
          kind: kind,
          onApply: (query) {
            setState(() {
              filters = query;
              offset = 0;
              data = load();
            });
          },
        ),
      ),
      const SizedBox(height: 12),
      AsyncPanel(
        future: data,
        retry: refresh,
        builder: (result) {
          final total = result['total'] as int;
          final totals = result['totals'] as Map;
          final applied = result['filters'] as Map;
          final shown = (result['rows'] as List).length;
          return Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  result['title'] as String,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(result['basis'] as String),
                const SizedBox(height: 8),
                Text(
                  'Sector: ${applied['sector']} · ${applied['date_from']} — ${applied['date_to']} · Trabajador: ${applied['worker']}',
                ),
                if (kind != 'workers')
                  Text('Estado: ${reportStateLabel(kind, applied['status'])}'),
                if (kind == 'campaigns')
                  Text(
                    'Campaña: ${applied['campaign'] ?? 'Todas'} · Ronda: ${applied['round'] ?? 'Todas'}',
                  ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in totals.entries)
                      Chip(
                        label: Text('${entry.key}: ${display(entry.value)}'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: exporting ? null : () => export('pdf'),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('Exportar PDF'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: exporting ? null : () => export('xlsx'),
                      icon: const Icon(Icons.table_view_outlined),
                      label: const Text('Exportar Excel'),
                    ),
                  ],
                ),
                if (exporting) const LinearProgressIndicator(),
                const Text(
                  'Los archivos incluyen todos los registros del filtro (hasta 3000), no solo la página visible.',
                ),
                const SizedBox(height: 12),
                table(result),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      total == 0
                          ? '0 registros'
                          : '${offset + 1}–${offset + shown} de $total',
                    ),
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
                      onPressed: offset + shown >= total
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
          );
        },
      ),
    ],
  );
}
