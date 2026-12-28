import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../prevention/evidence_picker.dart';
import '../territory/property_editor.dart' show newRequestId;
import 'inspection_status.dart';

/// Shared command form: keeps the same request ID and form contents on retry.
class CommandField {
  const CommandField(
    this.name,
    this.label, {
    this.initial = '',
    this.options,
    this.required = true,
    this.date = false,
    this.lines = 1,
  });
  final String name, label, initial;
  final Map<String, String>? options;
  final bool required, date;
  final int lines;
}

Future<bool?> commandForm(
  BuildContext context, {
  required String title,
  required String submitLabel,
  required List<CommandField> fields,
  required Future<void> Function(Json) onSubmit,
  List<Json> spaces = const [],
  bool evidence = false,
  String description = '',
}) => Navigator.push<bool>(
  context,
  MaterialPageRoute(
    builder: (_) => InspectionCommandForm(
      title: title,
      submitLabel: submitLabel,
      fields: fields,
      onSubmit: onSubmit,
      spaces: spaces,
      evidence: evidence,
      description: description,
    ),
  ),
);

class InspectionCommandForm extends StatefulWidget {
  const InspectionCommandForm({
    super.key,
    required this.title,
    required this.submitLabel,
    required this.fields,
    required this.onSubmit,
    this.spaces = const [],
    this.evidence = false,
    this.description = '',
  });
  final String title, submitLabel, description;
  final List<CommandField> fields;
  final Future<void> Function(Json) onSubmit;
  final List<Json> spaces;
  final bool evidence;
  @override
  State<InspectionCommandForm> createState() => _InspectionCommandFormState();
}

class _InspectionCommandFormState extends State<InspectionCommandForm> {
  final key = GlobalKey<FormState>();
  final requestId = newRequestId();
  late final controllers = {
    for (final f in widget.fields)
      if (f.options == null) f.name: TextEditingController(text: f.initial),
  };
  late final choices = {
    for (final f in widget.fields)
      if (f.options != null) f.name: f.initial,
  };
  final selected = <String>{};
  Json? photo;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> chooseDate(CommandField f) async {
    final now = DateTime.now();
    final raw = DateTime.tryParse(controllers[f.name]!.text);
    final first = DateTime(now.year - 1), last = DateTime(now.year + 3);
    final initial = raw != null && !raw.isBefore(first) && !raw.isAfter(last)
        ? raw
        : now;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (date != null && mounted) {
      setState(() => controllers[f.name]!.text = isoDate(date));
    }
  }

  Future<void> pick() async {
    try {
      final value = await chooseEvidence();
      if (value != null && mounted) {
        setState(() {
          photo = value;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    }
  }

  Future<void> save() async {
    if (busy || !key.currentState!.validate()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    final body = <String, dynamic>{
      'request_id': requestId,
      for (final f in widget.fields)
        f.name: f.options == null
            ? controllers[f.name]!.text.trim()
            : choices[f.name],
      if (widget.spaces.isNotEmpty) 'space_ids': selected.toList()..sort(),
      if (photo != null) 'photo': photo,
    };
    for (final f in widget.fields) {
      if (f.date && body[f.name] == '') body[f.name] = null;
    }
    try {
      await widget.onSubmit(body);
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
      appBar: AppBar(title: Text(widget.title)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 650),
            child: Panel(
              child: Form(
                key: key,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.description.isNotEmpty) ...[
                      Text(widget.description),
                      const SizedBox(height: 16),
                    ],
                    for (final f in widget.fields) ...[
                      if (f.options != null)
                        DropdownButtonFormField<String>(
                          initialValue: f.options!.containsKey(choices[f.name])
                              ? choices[f.name]
                              : null,
                          isExpanded: true,
                          decoration: InputDecoration(labelText: f.label),
                          items: [
                            for (final entry in f.options!.entries)
                              DropdownMenuItem(
                                value: entry.key,
                                child: Text(
                                  entry.value,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (v) =>
                                    setState(() => choices[f.name] = v ?? ''),
                          validator: (v) =>
                              f.required && (v == null || v.isEmpty)
                              ? 'Selecciona una opción.'
                              : null,
                        )
                      else
                        TextFormField(
                          controller: controllers[f.name],
                          enabled: !busy,
                          maxLength: f.date ? 10 : 1000,
                          maxLines: f.lines,
                          decoration: InputDecoration(
                            labelText: f.label,
                            hintText: f.date ? 'AAAA-MM-DD' : null,
                            suffixIcon: f.date
                                ? IconButton(
                                    tooltip: 'Elegir fecha',
                                    onPressed: busy
                                        ? null
                                        : () => chooseDate(f),
                                    icon: const Icon(Icons.calendar_today),
                                  )
                                : null,
                          ),
                          validator: (v) {
                            final text = (v ?? '').trim();
                            if (f.required && text.isEmpty) {
                              return 'Completa este campo.';
                            }
                            if (f.date && text.isNotEmpty) {
                              final value = DateTime.tryParse(text);
                              if (value == null || isoDate(value) != text) {
                                return 'Usa el formato AAAA-MM-DD.';
                              }
                            }
                            return null;
                          },
                        ),
                      const SizedBox(height: 10),
                    ],
                    if (widget.spaces.isNotEmpty) ...[
                      Text(
                        'Espacios inspeccionados',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const Text(
                        'Selecciona solo los espacios que revisaste. Para una visita realizada confirma todos.',
                      ),
                      RecordPages<Json>(
                        items: widget.spaces,
                        builder: (context, page, start) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final space in page)
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '${space['name']} · Piso ${space['floor']}',
                                ),
                                value: selected.contains(space['id']),
                                onChanged: busy
                                    ? null
                                    : (checked) => setState(
                                        () => checked == true
                                            ? selected.add(
                                                space['id'] as String,
                                              )
                                            : selected.remove(space['id']),
                                      ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (widget.evidence) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Evidencia opcional. No incluyas personas, documentos ni información sanitaria.',
                      ),
                      if (photo != null) ...[
                        Image.memory(
                          base64Decode(photo!['base64_data'] as String),
                          height: 130,
                          fit: BoxFit.contain,
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() => photo = null),
                          child: const Text('Quitar foto'),
                        ),
                      ],
                      OutlinedButton.icon(
                        onPressed: busy ? null : pick,
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Adjuntar foto'),
                      ),
                    ],
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: busy ? null : save,
                      icon: const Icon(Icons.check),
                      label: Text(busy ? 'Guardando…' : widget.submitLabel),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
