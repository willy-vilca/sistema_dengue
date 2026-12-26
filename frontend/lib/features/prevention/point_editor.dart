import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../territory/property_editor.dart' show newRequestId;
import 'prevention_api.dart';
import 'prevention_status.dart';

class PointEditor extends StatefulWidget {
  const PointEditor({
    super.key,
    required this.service,
    required this.homeId,
    required this.spaces,
    required this.categories,
    this.existing,
  });
  final PreventionApi service;
  final String homeId;
  final List<Json> spaces, categories;
  final Json? existing;
  @override
  State<PointEditor> createState() => _PointEditorState();
}

class _PointEditorState extends State<PointEditor> {
  final form = GlobalKey<FormState>();
  final requestId = newRequestId();
  Json? get old => widget.existing;
  late final name = TextEditingController(text: old?['name'] as String? ?? '');
  late final notes = TextEditingController(
    text: old?['notes'] as String? ?? '',
  );
  final action = TextEditingController();
  late String? space =
      old?['space_id'] as String? ??
      widget.spaces.firstOrNull?['id'] as String?;
  late String? category =
      old?['type_id'] as String? ??
      widget.categories.firstOrNull?['id'] as String?;
  late String status = old?['status'] as String? ?? 'pending';
  Json? photo;
  bool saving = false;
  String? error;

  @override
  void dispose() {
    name.dispose();
    notes.dispose();
    action.dispose();
    super.dispose();
  }

  Future<void> pickPhoto() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 75,
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      final png =
          bytes.length >= 8 &&
          bytes[0] == 137 &&
          bytes[1] == 80 &&
          bytes[2] == 78 &&
          bytes[3] == 71;
      final jpeg =
          bytes.length >= 3 &&
          bytes[0] == 255 &&
          bytes[1] == 216 &&
          bytes[2] == 255;
      if (bytes.length > 500000 || (!png && !jpeg)) {
        throw const ApiFailure(
          'Selecciona una imagen PNG o JPG de hasta 500 KB.',
        );
      }
      if (mounted) {
        setState(() {
          photo = {
            'content_type': png ? 'image/png' : 'image/jpeg',
            'base64_data': base64Encode(bytes),
          };
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    }
  }

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.service.savePoint(widget.homeId, {
        'name': name.text.trim(),
        'space_id': space,
        'type_id': category,
        'status': status,
        'notes': notes.text.trim(),
        'action_note': action.text.trim(),
        'request_id': requestId,
        if (old != null) 'version': old!['version'],
        if (photo != null) 'photo': photo,
      }, pointId: old?['id'] as String?);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedCategory = widget.categories
        .where((c) => c['id'] == category)
        .firstOrNull;
    final validCategory =
        selectedCategory != null || old?['type_id'] == category;
    final validSpace = widget.spaces.any((s) => s['id'] == space);
    return PopScope(
      canPop: !saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            old == null ? 'Nuevo punto de agua' : 'Actualizar punto de agua',
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Panel(
                child: Form(
                  key: form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Declara lo que observas. No equivale a una verificación de campo.',
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: name,
                        enabled: !saving,
                        maxLength: 120,
                        decoration: const InputDecoration(
                          labelText: 'Nombre del punto',
                        ),
                        validator: (v) => (v ?? '').trim().length < 2
                            ? 'Ingresa un nombre de al menos 2 caracteres.'
                            : null,
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: validCategory ? category : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Tipo de recipiente o punto',
                        ),
                        items: [
                          for (final c in widget.categories)
                            DropdownMenuItem(
                              value: c['id'] as String,
                              child: Text(
                                '${c['label']}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          if (selectedCategory == null && old != null)
                            DropdownMenuItem(
                              value: old!['type_id'] as String,
                              child: Text('${old!['type_label']} (anterior)'),
                            ),
                        ],
                        onChanged: saving
                            ? null
                            : (v) => setState(() => category = v),
                        validator: (v) =>
                            v == null ? 'Selecciona un tipo.' : null,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: validSpace ? space : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Espacio y piso',
                        ),
                        items: [
                          for (final s in widget.spaces)
                            DropdownMenuItem(
                              value: s['id'] as String,
                              child: Text(
                                '${s['name']} · Piso ${s['floor']}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: saving
                            ? null
                            : (v) => setState(() => space = v),
                        validator: (v) =>
                            v == null ? 'Selecciona un espacio activo.' : null,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: status,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Estado declarado',
                        ),
                        items: [
                          for (final s in pointStates.entries)
                            if (old != null || s.key != 'eliminated')
                              DropdownMenuItem(
                                value: s.key,
                                child: Text(s.value),
                              ),
                        ],
                        onChanged: saving
                            ? null
                            : (v) => setState(() => status = v!),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            preventionRecommendation(
                              '${selectedCategory?['code'] ?? old?['type_code'] ?? ''}',
                              selectedCategory?['description'] as String?,
                            ),
                          ),
                        ),
                      ),
                      if (status == 'eliminated')
                        const Text(
                          'El punto dejará de contar como activo; el historial se conserva.',
                        ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: notes,
                        enabled: !saving,
                        maxLength: 1000,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Observaciones (opcional)',
                        ),
                      ),
                      TextFormField(
                        controller: action,
                        enabled: !saving,
                        maxLength: 1000,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Acción realizada o motivo del cambio',
                        ),
                        validator: (v) =>
                            old != null &&
                                status != old!['status'] &&
                                (v ?? '').trim().isEmpty
                            ? 'Describe la acción o el motivo.'
                            : null,
                      ),
                      const Text(
                        'Foto opcional del punto. No incluyas personas, documentos ni información sanitaria.',
                      ),
                      const SizedBox(height: 8),
                      if (photo != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.memory(
                            base64Decode(photo!['base64_data'] as String),
                            height: 140,
                            fit: BoxFit.contain,
                          ),
                        ),
                        TextButton(
                          onPressed: saving
                              ? null
                              : () => setState(() => photo = null),
                          child: const Text('Quitar foto'),
                        ),
                      ],
                      OutlinedButton.icon(
                        onPressed: saving ? null : pickPhoto,
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Adjuntar foto'),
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
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: saving ? null : save,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(saving ? 'Guardando…' : 'Guardar punto'),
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
}
