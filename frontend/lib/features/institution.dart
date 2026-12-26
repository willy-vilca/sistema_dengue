import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api.dart';
import '../core/session.dart';
import '../core/components.dart';
import '../core/theme.dart';

class InstitutionPage extends StatefulWidget {
  const InstitutionPage({super.key, required this.session});
  final SessionController session;
  @override
  State<InstitutionPage> createState() => _InstitutionPageState();
}

class _InstitutionPageState extends State<InstitutionPage> {
  late Future<Json> future;
  bool logoBusy = false;
  int logoRevision = 0;
  ApiClient get api => widget.session.api;
  @override
  void initState() {
    super.initState();
    future = api.get('/institution');
  }

  void refresh() => setState(() {
    future = api.get('/institution');
  });
  Future<void> edit(Json value) async {
    final result = await editDialog(
      context,
      'Configurar institución',
      [
        FieldSpec(
          'name',
          'Nombre institucional',
          initial: value['name'],
          minLength: 2,
        ),
        FieldSpec(
          'locality',
          'Localidad',
          initial: value['locality'],
          minLength: 2,
        ),
        FieldSpec(
          'contact',
          'Contacto de atención',
          initial: value['contact'],
          required: false,
          maxLength: 200,
        ),
        FieldSpec(
          'timezone',
          'Zona horaria IANA',
          initial: value['timezone'],
          maxLength: 80,
        ),
        FieldSpec(
          'map_lat',
          'Latitud del mapa',
          initial: value['map_lat'],
          type: 'double',
        ),
        FieldSpec(
          'map_lng',
          'Longitud del mapa',
          initial: value['map_lng'],
          type: 'double',
        ),
        FieldSpec(
          'map_zoom',
          'Zoom inicial (1–19)',
          initial: value['map_zoom'],
          type: 'int',
        ),
        FieldSpec(
          'territory_labels',
          'Niveles territoriales (separados por coma)',
          initial: (value['territory_labels'] as List).join(', '),
          maxLength: 320,
        ),
        FieldSpec(
          'review_days',
          'Frecuencia de revisión, días',
          initial: value['review_days'],
          type: 'int',
        ),
        FieldSpec(
          'case_threshold',
          'Umbral mínimo de hogares para agregados (5 o más)',
          initial: value['case_threshold'],
          type: 'int',
        ),
      ],
      (v) async {
        v['territory_labels'] = (v['territory_labels'] as String)
            .split(',')
            .map((x) => x.trim())
            .where((x) => x.isNotEmpty)
            .toList();
        await api.request('PUT', '/institution', body: v);
        await widget.session.loadInstitution();
      },
    );
    if (result == true && mounted) refresh();
  }

  Future<void> logo({bool remove = false}) async {
    setState(() => logoBusy = true);
    try {
      if (remove) {
        await api.request('DELETE', '/institution/logo');
      } else {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 512,
          maxHeight: 512,
          imageQuality: 85,
        );
        if (picked == null) return;
        final bytes = await picked.readAsBytes();
        if (bytes.length > 500000) {
          throw const ApiFailure('El logotipo no puede superar 500 KB.');
        }
        final png =
            bytes.length >= 4 &&
            bytes[0] == 137 &&
            bytes[1] == 80 &&
            bytes[2] == 78 &&
            bytes[3] == 71;
        final jpg =
            bytes.length >= 3 &&
            bytes[0] == 255 &&
            bytes[1] == 216 &&
            bytes[2] == 255;
        if (!png && !jpg) {
          throw const ApiFailure('Selecciona una imagen PNG o JPG.');
        }
        await api.request(
          'PUT',
          '/institution/logo',
          body: {
            'content_type': png ? 'image/png' : 'image/jpeg',
            'base64_data': base64Encode(bytes),
          },
        );
      }
      await widget.session.loadInstitution();
      if (mounted) {
        logoRevision++;
        refresh();
        notifyUser(context, 'Logotipo actualizado.');
      }
    } catch (e) {
      if (mounted) notifyUser(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => logoBusy = false);
    }
  }

  Widget detail(String label, dynamic value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),
        Text(
          '$value',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => AsyncPanel(
    future: future,
    retry: refresh,
    builder: (value) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          'Configuración',
          'Identidad, territorio y parámetros de prevención.',
          action: FilledButton.icon(
            onPressed: () => edit(value),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Editar configuración'),
          ),
        ),
        Panel(
          child: Wrap(
            spacing: 22,
            runSpacing: 15,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (value['has_logo'] == true)
                SizedBox(
                  width: 80,
                  height: 80,
                  child: Image.network(
                    '${api.logoUrl}?v=$logoRevision',
                    errorBuilder: (_, _, _) => const BrandMark(size: 80),
                  ),
                )
              else
                const BrandMark(size: 80),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value['name'] as String,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(value['locality'] as String),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        onPressed: logoBusy ? null : () => logo(),
                        icon: const Icon(Icons.image_outlined),
                        label: const Text('Cambiar logotipo'),
                      ),
                      if (value['has_logo'] == true)
                        TextButton(
                          onPressed: logoBusy ? null : () => logo(remove: true),
                          child: const Text('Retirar'),
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Identidad y territorio',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Divider(),
              detail(
                'Contacto',
                value['contact'] == '' ? 'No configurado' : value['contact'],
              ),
              detail('Zona horaria', value['timezone']),
              detail(
                'Niveles territoriales',
                (value['territory_labels'] as List).join(' / '),
              ),
              detail(
                'Centro cartográfico',
                '${value['map_lat']}, ${value['map_lng']} · Zoom ${value['map_zoom']}',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Parámetros', style: Theme.of(context).textTheme.titleLarge),
              const Divider(),
              detail('Frecuencia de revisión', '${value['review_days']} días'),
              detail(
                'Umbral de privacidad',
                '${value['case_threshold']} hogares distintos',
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
