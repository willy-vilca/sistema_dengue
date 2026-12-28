import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../territory/property_editor.dart' show newRequestId;
import 'prevention_api.dart';

class ReviewEditor extends StatefulWidget {
  const ReviewEditor({
    super.key,
    required this.service,
    required this.homeId,
    required this.summary,
    required this.spaces,
  });
  final PreventionApi service;
  final String homeId;
  final Json summary;
  final List<Json> spaces;
  @override
  State<ReviewEditor> createState() => _ReviewEditorState();
}

class _ReviewEditorState extends State<ReviewEditor> {
  final Set<String> checked = {};
  final requestId = newRequestId();
  bool noPoints = false, saving = false;
  String? error;
  bool get empty => widget.summary['active'] == 0;
  bool get canSave =>
      widget.spaces.isNotEmpty &&
      checked.length == widget.spaces.length &&
      (!empty || noPoints);

  Future<void> save() async {
    if (!canSave || saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.service.review(widget.homeId, {
        'request_id': requestId,
        'inventory_revision': widget.summary['inventory_revision'],
        'space_ids': widget.spaces
            .where((s) => checked.contains(s['id']))
            .map((s) => s['id'])
            .toList(),
        'no_points': noPoints,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Revisión de espacios')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Confirma cada espacio que revisaste. Registra los puntos hallados antes de finalizar. Esta es una declaración, no una inspección de campo.',
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${checked.length} de ${widget.spaces.length} espacios revisados',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  RecordPages<Json>(
                    items: widget.spaces,
                    builder: (context, page, start) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final space in page)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('${space['name']}'),
                            subtitle: Text('Piso ${space['floor']}'),
                            value: checked.contains(space['id']),
                            onChanged: saving
                                ? null
                                : (v) => setState(() {
                                    if (v == true) {
                                      checked.add(space['id'] as String);
                                    } else {
                                      checked.remove(space['id']);
                                    }
                                  }),
                          ),
                      ],
                    ),
                  ),
                  if (empty)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: noPoints,
                      title: const Text(
                        'Declaro que no identifiqué puntos de agua en los espacios revisados',
                      ),
                      onChanged: saving
                          ? null
                          : (v) => setState(() => noPoints = v == true),
                    )
                  else
                    Text(
                      '${widget.summary['active']} punto(s) activo(s), ${widget.summary['pending']} pendiente(s). Los pendientes seguirán visibles.',
                    ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: canSave && !saving ? save : null,
                    icon: const Icon(Icons.fact_check_outlined),
                    label: Text(saving ? 'Guardando…' : 'Confirmar revisión'),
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
