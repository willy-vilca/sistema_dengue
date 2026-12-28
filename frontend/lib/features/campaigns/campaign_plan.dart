import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../inspections/inspection_status.dart' show isoDate;
import '../territory/property_editor.dart' show newRequestId;
import 'campaign_api.dart';

class _RoundDraft {
  _RoundDraft(String name, String date)
    : name = TextEditingController(text: name),
      date = TextEditingController(text: date);
  final TextEditingController name, date;
  void dispose() {
    name.dispose();
    date.dispose();
  }
}

class CampaignPlanPage extends StatefulWidget {
  const CampaignPlanPage({super.key, required this.service, this.existing});
  final CampaignApi service;
  final Json? existing;
  @override
  State<CampaignPlanPage> createState() => _CampaignPlanPageState();
}

class _CampaignPlanPageState extends State<CampaignPlanPage> {
  final form = GlobalKey<FormState>();
  final requestId = newRequestId();
  late final fields = <String, TextEditingController>{
    for (final name in [
      'name',
      'reason',
      'description',
      'notes',
      'announcement',
      'start_date',
      'end_date',
    ])
      name: TextEditingController(
        text:
            widget.existing?[name]?.toString() ??
            (name.endsWith('_date') ? isoDate(DateTime.now()) : ''),
      ),
  };
  late final rounds = widget.existing == null
      ? [_RoundDraft('Ronda 1', fields['start_date']!.text)]
      : jsonList(widget.existing!['rounds'])
            .map((r) => _RoundDraft('${r['name']}', '${r['schedule_date']}'))
            .toList();
  late final selected = widget.existing == null
      ? <String>{}
      : jsonList(widget.existing!['sectors'])
            .map((s) => s['id'] as String)
            .toSet();
  late Future<List<Json>> sectors = widget.service.api.list('/sectors');
  bool busy = false;
  String? error;

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    for (final r in rounds) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> pick(TextEditingController controller) async {
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDate: DateTime.tryParse(controller.text) ?? DateTime.now(),
    );
    if (date != null && mounted) {
      setState(() => controller.text = isoDate(date));
    }
  }

  Widget field(
    TextEditingController controller,
    String label, {
    bool required = false,
    bool date = false,
    int max = 140,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: controller,
      enabled: !busy,
      maxLength: date ? 10 : max,
      maxLines: lines,
      decoration: InputDecoration(
        labelText: label,
        hintText: date ? 'AAAA-MM-DD' : null,
        suffixIcon: date
            ? IconButton(
                tooltip: 'Elegir fecha',
                onPressed: busy ? null : () => pick(controller),
                icon: const Icon(Icons.calendar_today),
              )
            : null,
      ),
      validator: (v) {
        final text = v?.trim() ?? '';
        if (required && text.length < 2) return 'Completa este campo.';
        if (date && (DateTime.tryParse(text) == null || text.length != 10)) {
          return 'Indica una fecha válida.';
        }
        return null;
      },
    ),
  );

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    for (var i = 0; i < rounds.length; i++) {
      final r = rounds[i];
      if (r.name.text.trim().length < 2 ||
          r.date.text.length != 10 ||
          DateTime.tryParse(r.date.text) == null) {
        setState(
          () => error = 'Completa el nombre y la fecha de la ronda ${i + 1}.',
        );
        return;
      }
    }
    if (selected.isEmpty) {
      setState(() => error = 'Selecciona al menos un sector.');
      return;
    }
    final body = <String, dynamic>{
      'request_id': requestId,
      for (final entry in fields.entries) entry.key: entry.value.text.trim(),
      'sector_ids': selected.toList()..sort(),
      'rounds': [
        for (final r in rounds)
          {'name': r.name.text.trim(), 'schedule_date': r.date.text},
      ],
      if (widget.existing != null) 'version': widget.existing!['version'],
    };
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.service.save(body, id: widget.existing?['id'] as String?);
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
      appBar: AppBar(
        title: Text(
          widget.existing == null ? 'Nueva campaña' : 'Editar planificación',
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PageHeading(
                    'Planificación',
                    'Define la jornada, las fechas y las rondas. Después selecciona el padrón objetivo.',
                  ),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        field(
                          fields['name']!,
                          'Nombre de la campaña (visible al ciudadano)',
                          required: true,
                        ),
                        field(
                          fields['reason']!,
                          'Motivo interno',
                          required: true,
                          max: 500,
                          lines: 2,
                        ),
                        field(
                          fields['description']!,
                          'Descripción interna',
                          max: 1000,
                          lines: 2,
                        ),
                        field(
                          fields['notes']!,
                          'Observaciones internas',
                          max: 1000,
                          lines: 2,
                        ),
                        field(
                          fields['announcement']!,
                          'Aviso público (sin datos personales o sanitarios)',
                          max: 500,
                          lines: 2,
                        ),
                        field(
                          fields['start_date']!,
                          'Fecha de inicio',
                          required: true,
                          date: true,
                        ),
                        field(
                          fields['end_date']!,
                          'Fecha de fin',
                          required: true,
                          date: true,
                        ),
                      ],
                    ),
                  ),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sectores',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        AsyncPanel(
                          future: sectors,
                          retry: () => setState(() {
                            sectors = widget.service.api.list('/sectors');
                          }),
                          builder: (items) => RecordPages<Json>(
                            items: items.where((s) => s['active'] == true),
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
                        ),
                      ],
                    ),
                  ),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Rondas',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Text(
                          'Registra las fechas en orden cronológico, dentro del período de la campaña.',
                        ),
                        RecordPages<_RoundDraft>(
                          items: rounds,
                          builder: (context, page, start) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (
                                var index = start;
                                index < start + page.length;
                                index++
                              ) ...[
                                const Divider(),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Ronda ${index + 1}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                    ),
                                    if (rounds.length > 1 &&
                                            widget.existing?['coverage']?['total'] ==
                                                0 ||
                                        rounds.length > 1 &&
                                            widget.existing == null)
                                      IconButton(
                                        tooltip: 'Quitar ronda',
                                        onPressed: busy
                                            ? null
                                            : () => setState(() {
                                                rounds
                                                    .removeAt(index)
                                                    .dispose();
                                              }),
                                        icon: const Icon(Icons.delete_outline),
                                      ),
                                  ],
                                ),
                                field(
                                  rounds[index].name,
                                  'Nombre de jornada',
                                  required: true,
                                  max: 100,
                                ),
                                field(
                                  rounds[index].date,
                                  'Fecha de ronda',
                                  required: true,
                                  date: true,
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (rounds.length < 20 &&
                            (widget.existing == null ||
                                widget.existing?['coverage']?['total'] == 0))
                          OutlinedButton.icon(
                            onPressed: busy
                                ? null
                                : () => setState(
                                    () => rounds.add(
                                      _RoundDraft(
                                        'Ronda ${rounds.length + 1}',
                                        rounds.last.date.text,
                                      ),
                                    ),
                                  ),
                            icon: const Icon(Icons.add),
                            label: const Text('Añadir ronda'),
                          ),
                      ],
                    ),
                  ),
                  if (error != null) ErrorBox(error!),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: busy ? null : save,
                    icon: const Icon(Icons.save_outlined),
                    label: Text(busy ? 'Guardando...' : 'Guardar borrador'),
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
