import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import 'location_native.dart'
    if (dart.library.js_interop) 'location_web.dart'
    as location;
import 'map_canvas.dart';
import 'territory_api.dart';

String newRequestId() {
  final r = Random.secure();
  final bytes = List.generate(16, (_) => r.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final s = bytes.map((e) => e.toRadixString(16).padLeft(2, '0')).join();
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
}

Future<bool?> openPropertyEditor(
  BuildContext context,
  TerritoryApi service,
  String role, [
  Json? existing,
]) => Navigator.of(context).push<bool>(
  MaterialPageRoute(
    builder: (_) =>
        PropertyEditor(service: service, role: role, existing: existing),
  ),
);

class _EditorData {
  const _EditorData(this.settings, this.sectors, this.types, this.spaceTypes);
  final MapSettings settings;
  final List<Json> sectors, types, spaceTypes;
}

class PropertyEditor extends StatefulWidget {
  const PropertyEditor({
    super.key,
    required this.service,
    required this.role,
    this.existing,
  });
  final TerritoryApi service;
  final String role;
  final Json? existing;
  @override
  State<PropertyEditor> createState() => _PropertyEditorState();
}

class _PropertyEditorState extends State<PropertyEditor> {
  final form = GlobalKey<FormState>();
  final requestId = newRequestId();
  Json? get old => widget.existing;
  bool get admin => widget.role == 'admin';
  late final address = TextEditingController(
    text: old?['address'] as String? ?? '',
  );
  late final reference = TextEditingController(
    text: old?['reference'] as String? ?? '',
  );
  late final floors = TextEditingController(text: '${old?['floors'] ?? 1}');
  late final lat = TextEditingController(
    text: old?['latitude']?.toString() ?? '',
  );
  late final lng = TextEditingController(
    text: old?['longitude']?.toString() ?? '',
  );
  final reason = TextEditingController();
  final duplicateReason = TextEditingController();
  late String? sectorId = old?['sector_id'] as String?;
  late String? typeId = old?['property_type_id'] as String?;
  late String source = old?['location_source'] as String? ?? 'manual';
  late List<Json> spaces = old == null
      ? []
      : jsonList(old!['spaces'])
            .where((s) => s['active'] == true)
            .map(
              (s) => {
                for (final k in ['id', 'name', 'floor', 'type_id']) k: s[k],
              },
            )
            .toList();
  late Future<_EditorData> future = load();
  GeoPoint? focus;
  String? error;
  String? gpsMessage;
  bool busy = false, locating = false, duplicate = false;
  Future<_EditorData> load() async {
    final values = await Future.wait([
      widget.service.settings(),
      widget.service.sectors(),
      widget.service.catalogs('property_type'),
      widget.service.catalogs('space_type'),
    ]);
    return _EditorData(
      values[0] as MapSettings,
      values[1] as List<Json>,
      values[2] as List<Json>,
      values[3] as List<Json>,
    );
  }

  GeoPoint? get point {
    final a = double.tryParse(lat.text.trim()),
        b = double.tryParse(lng.text.trim());
    return a != null &&
            b != null &&
            a.isFinite &&
            b.isFinite &&
            a.abs() <= 85 &&
            b.abs() <= 180
        ? GeoPoint(a, b)
        : null;
  }

  void choose(GeoPoint p, {String method = 'manual', bool recenter = false}) {
    setState(() {
      lat.text = p.lat.toStringAsFixed(6);
      lng.text = p.lng.toStringAsFixed(6);
      source = method;
      if (recenter) focus = p;
      duplicate = false;
      error = null;
    });
  }

  Future<void> gps() async {
    setState(() {
      locating = true;
      gpsMessage = null;
    });
    try {
      final result = await location.locateDevice();
      if (mounted) {
        choose(
          GeoPoint(result['latitude']!, result['longitude']!),
          method: 'gps',
          recenter: true,
        );
        setState(
          () => gpsMessage =
              'Ubicación obtenida. Comprueba el punto antes de guardar.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => gpsMessage = 'GPS no disponible o permiso denegado. Elige el punto manualmente.',
        );
      }
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  @override
  void dispose() {
    for (final c in [
      address,
      reference,
      floors,
      lat,
      lng,
      reason,
      duplicateReason,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  TextFormField field(
    TextEditingController controller,
    String label, {
    int max = 200,
    bool required = true,
    TextInputType? keyboard,
    FormFieldValidator<String>? validate,
    ValueChanged<String>? changed,
  }) => TextFormField(
    controller: controller,
    decoration: InputDecoration(labelText: label),
    maxLength: max,
    keyboardType: keyboard,
    onChanged: changed,
    validator:
        validate ??
        (v) => required && (v ?? '').trim().isEmpty
            ? 'Completa este campo.'
            : null,
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(old == null ? 'Registrar inmueble' : 'Editar inmueble'),
    ),
    body: AsyncPanel(
      future: future,
      retry: () => setState(() {
        future = load();
      }),
      builder: (data) {
        final sectorOptions = data.sectors
            .where((s) => s['active'] == true && s['boundary'] != null)
            .toList();
        final chosen = sectorOptions
            .where((s) => s['id'] == sectorId)
            .firstOrNull;
        final boundary = polygonPoints(chosen?['boundary']);
        final typeOptions = Map<String, String>.fromEntries(
          data.types.map(
            (s) => MapEntry(s['id'] as String, s['label'] as String),
          ),
        );
        if (old != null && !typeOptions.containsKey(old!['property_type_id'])) {
          typeOptions[old!['property_type_id'] as String] =
              old!['type_label'] as String;
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeading(
                      old == null
                          ? 'Ubica y registra tu inmueble'
                          : 'Actualizar ficha',
                      'Los datos precisos solo son visibles para personas autorizadas.',
                    ),
                    if (sectorOptions.isEmpty)
                      const ErrorBox(
                        'No hay sectores con perímetro configurado. Comunícate con administración.',
                      ),
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '1. Datos del inmueble',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 14),
                          DropdownButtonFormField<String>(
                            initialValue: chosen?['id'] as String?,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Sector',
                            ),
                            items: [
                              for (final s in sectorOptions)
                                DropdownMenuItem(
                                  value: s['id'] as String,
                                  child: Text(
                                    s['name'] as String,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: old != null && widget.role == 'citizen'
                                ? null
                                : (v) => setState(() {
                                    sectorId = v;
                                    final ring = polygonPoints(
                                      sectorOptions.firstWhere(
                                        (s) => s['id'] == v,
                                      )['boundary'],
                                    );
                                    focus = centerOf(
                                      ring,
                                      data.settings.center,
                                    );
                                  }),
                            validator: (v) =>
                                v == null ? 'Selecciona el sector.' : null,
                          ),
                          const SizedBox(height: 12),
                          field(
                            address,
                            'Dirección o referencia de ubicación',
                            validate: (v) => (v ?? '').trim().length < 3
                                ? 'Ingresa al menos 3 caracteres.'
                                : null,
                          ),
                          field(
                            reference,
                            'Referencia adicional (opcional)',
                            required: false,
                            max: 250,
                          ),
                          DropdownButtonFormField<String>(
                            initialValue: typeOptions.containsKey(typeId)
                                ? typeId
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Tipo de inmueble',
                            ),
                            items: [
                              for (final e in typeOptions.entries)
                                DropdownMenuItem(
                                  value: e.key,
                                  child: Text(
                                    e.value,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (v) => setState(() => typeId = v),
                            validator: (v) =>
                                v == null ? 'Selecciona un tipo.' : null,
                          ),
                          const SizedBox(height: 12),
                          field(
                            floors,
                            'Número de pisos',
                            max: 2,
                            keyboard: TextInputType.number,
                            validate: (v) {
                              final count = int.tryParse(v ?? '');
                              return count == null || count < 1 || count > 50
                                  ? 'Indica de 1 a 50 pisos.'
                                  : null;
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
                            '2. Ubicación en el mapa',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Toca el mapa, usa GPS o escribe las coordenadas. El punto debe estar dentro del sector.',
                          ),
                          const SizedBox(height: 12),
                          TerritoryMap(
                            settings: MapSettings(
                              data.settings.center,
                              16,
                              data.settings.tileUrl,
                            ),
                            focus: focus ?? (old != null ? point : null),
                            polygons: [if (boundary.isNotEmpty) boundary],
                            selected: point,
                            onPick: (p) => choose(p),
                            height: 310,
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: locating ? null : gps,
                            icon: const Icon(Icons.my_location),
                            label: Text(
                              locating
                                  ? 'Buscando ubicación…'
                                  : 'Usar mi ubicación GPS',
                            ),
                          ),
                          if (gpsMessage != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(gpsMessage!),
                            ),
                          const SizedBox(height: 10),
                          field(
                            lat,
                            'Latitud',
                            max: 20,
                            keyboard: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            validate: (v) =>
                                point == null ? 'Coordenadas inválidas.' : null,
                            changed: (_) => setState(() => source = 'manual'),
                          ),
                          field(
                            lng,
                            'Longitud',
                            max: 20,
                            keyboard: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            validate: (v) =>
                                point == null ? 'Coordenadas inválidas.' : null,
                            changed: (_) => setState(() => source = 'manual'),
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Chip(
                                label: Text(
                                  source == 'gps'
                                      ? 'Origen: GPS'
                                      : 'Origen: selección manual',
                                ),
                              ),
                              OutlinedButton(
                                onPressed: point == null
                                    ? null
                                    : () => setState(() => focus = point),
                                child: const Text('Centrar punto'),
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
                            '3. Pisos y espacios',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Personaliza las áreas que podrás revisar más adelante.',
                          ),
                          RecordPages<Json>(
                            items: spaces,
                            builder: (context, page, start) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (
                                  var i = start;
                                  i < start + page.length;
                                  i++
                                )
                                  RecordTile(
                                    icon: Icons.meeting_room_outlined,
                                    title: spaces[i]['name'] as String,
                                    subtitle: 'Piso ${spaces[i]['floor']}',
                                    actions: [
                                      IconButton(
                                        tooltip: 'Editar espacio',
                                        onPressed: () => editSpace(data, i),
                                        icon: const Icon(Icons.edit_outlined),
                                      ),
                                      IconButton(
                                        tooltip: 'Retirar espacio',
                                        onPressed: () =>
                                            setState(() => spaces.removeAt(i)),
                                        icon: const Icon(Icons.delete_outline),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => editSpace(data, null),
                            icon: const Icon(Icons.add),
                            label: const Text('Agregar espacio'),
                          ),
                        ],
                      ),
                    ),
                    if (old != null)
                      Panel(
                        child: field(
                          reason,
                          'Motivo del cambio',
                          max: 300,
                          validate: (v) => (v ?? '').trim().length < 3
                              ? 'Explica el cambio.'
                              : null,
                        ),
                      ),
                    if (duplicate && admin)
                      Panel(
                        child: field(
                          duplicateReason,
                          'Justificación de coincidencia (solo admin)',
                          max: 300,
                          validate: (v) => (v ?? '').trim().length < 3
                              ? 'Justifica por qué son inmuebles distintos.'
                              : null,
                        ),
                      ),
                    if (error != null) ErrorBox(error!),
                    if (duplicate && widget.role == 'citizen')
                      OutlinedButton.icon(
                        onPressed: busy ? null : requestLink,
                        icon: const Icon(Icons.link),
                        label: const Text('Solicitar vínculo con estos datos'),
                      ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: busy || sectorOptions.isEmpty ? null : save,
                      icon: const Icon(Icons.save_outlined),
                      label: Text(busy ? 'Guardando…' : 'Guardar inmueble'),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
  Future<void> editSpace(_EditorData data, int? index) async {
    final s = index == null ? null : spaces[index];
    final options = {
      for (final item in data.spaceTypes)
        item['id'] as String: item['label'] as String,
    };
    if (s != null && !options.containsKey(s['type_id'])) {
      options[s['type_id'] as String] = 'Tipo histórico';
    }
    if (options.isEmpty) {
      notifyUser(context, 'No hay tipos de espacios disponibles.');
      return;
    }
    await editDialog(
      context,
      index == null ? 'Agregar espacio' : 'Editar espacio',
      [
        FieldSpec(
          'name',
          'Nombre del espacio',
          initial: s?['name'],
          minLength: 2,
          maxLength: 120,
        ),
        FieldSpec(
          'type_id',
          'Tipo',
          initial: s?['type_id'] ?? options.keys.first,
          options: options,
        ),
        FieldSpec(
          'floor',
          'Piso',
          initial: '${s?['floor'] ?? 1}',
          maxLength: 2,
        ),
      ],
      (v) async {
        final floor = int.tryParse(v['floor'].toString());
        if (floor == null ||
            floor < 1 ||
            floor > (int.tryParse(floors.text) ?? 0)) {
          throw const ApiFailure('Selecciona un piso existente.');
        }
        final name = v['name'].toString().trim();
        if (spaces.asMap().entries.any(
          (e) =>
              e.key != index &&
              e.value['floor'] == floor &&
              e.value['name'].toString().toLowerCase() == name.toLowerCase(),
        )) {
          throw const ApiFailure(
            'Ya hay un espacio con ese nombre en el piso.',
          );
        }
        final value = {
          'type_id': v['type_id'],
          'name': name,
          'floor': floor,
          if (s?['id'] != null) 'id': s!['id'],
        };
        setState(() {
          if (index == null) {
            spaces.add(value);
          } else {
            spaces[index] = value;
          }
        });
      },
      saveLabel: 'Confirmar',
    );
  }

  Json locationBody() => {
    'sector_id': sectorId,
    'address': address.text.trim(),
    'latitude': point!.lat,
    'longitude': point!.lng,
  };
  Future<void> requestLink() async {
    if (point == null || sectorId == null) return;
    setState(() => busy = true);
    try {
      await widget.service.linkAt(locationBody());
      if (mounted) {
        notifyUser(
          context,
          'Solicitud enviada. El administrador debe aprobarla.',
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (!form.currentState!.validate() || sectorId == null || point == null) {
      return;
    }
    final count = int.parse(floors.text);
    if (spaces.any((s) => (s['floor'] as int) > count)) {
      setState(
        () => error =
            'Hay espacios en pisos que ya no existen. Corrige los espacios.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final check = await widget.service.check(locationBody());
      final overlaps = (check['overlapping_sectors'] as List?) ?? [];
      if (overlaps.isNotEmpty && mounted) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Perímetros coincidentes'),
            content: Text(
              'También coincide con ${overlaps.join(', ')}. ¿Confirmas el sector seleccionado?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Revisar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Confirmar'),
              ),
            ],
          ),
        );
        if (proceed != true) return;
      }
      final body = {
        ...locationBody(),
        'reference': reference.text.trim(),
        'property_type_id': typeId,
        'location_source': source,
        'floors': count,
        'spaces': spaces,
        if (old == null)
          'request_id': requestId
        else ...{
          'version': old!['version'],
          'reason': reason.text.trim(),
        },
        if (admin && duplicateReason.text.trim().isNotEmpty)
          'duplicate_reason': duplicateReason.text.trim(),
      };
      await widget.service.save(body, id: old?['id'] as String?);
      if (mounted) {
        notifyUser(context, 'Inmueble guardado.');
        Navigator.pop(context, true);
      }
    } on ApiFailure catch (e) {
      if (mounted) {
        setState(() {
          duplicate = e.code == 'possible_duplicate';
          error = e.message;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
