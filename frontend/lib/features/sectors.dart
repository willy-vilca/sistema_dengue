import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/components.dart';
import 'territory/boundary_editor.dart';

class SectorsPage extends StatefulWidget {
  const SectorsPage({super.key, required this.api, required this.admin});
  final ApiClient api;
  final bool admin;
  @override
  State<SectorsPage> createState() => _SectorsPageState();
}

class _SectorsPageState extends State<SectorsPage> {
  late Future<List<Json>> future;
  @override
  void initState() {
    super.initState();
    future = widget.api.list('/sectors');
  }

  void refresh() => setState(() {
    future = widget.api.list('/sectors');
  });
  Future<void> edit(List<Json> items, [Json? sector]) async {
    final choices = {
      '': 'Sin territorio superior',
      for (final s in items.where(
        (x) => x['active'] == true && x['id'] != sector?['id'],
      ))
        s['id'] as String: s['name'] as String,
    };
    final old = sector?['parent_id'] as String? ?? '';
    final ok = await editDialog(
      context,
      sector == null ? 'Nuevo territorio' : 'Editar territorio',
      [
        FieldSpec(
          'name',
          'Nombre',
          initial: sector?['name'],
          minLength: 2,
          maxLength: 120,
        ),
        FieldSpec(
          'code',
          'Código único',
          initial: sector?['code'],
          maxLength: 32,
        ),
        FieldSpec(
          'kind',
          'Tipo de territorio',
          initial: sector?['kind'] ?? 'Sector',
          minLength: 2,
          maxLength: 40,
        ),
        FieldSpec(
          'parent_id',
          'Territorio superior',
          initial: choices.containsKey(old) ? old : '',
          options: choices,
        ),
        FieldSpec(
          'active',
          'Activo',
          initial: sector?['active'] ?? true,
          type: 'bool',
        ),
      ],
      (v) async {
        if (v['parent_id'] == '') v['parent_id'] = null;
        await widget.api.request(
          sector == null ? 'POST' : 'PUT',
          sector == null ? '/sectors' : '/sectors/${sector['id']}',
          body: v,
        );
      },
    );
    if (ok == true) refresh();
  }

  @override
  Widget build(BuildContext context) => AsyncPanel(
    future: future,
    retry: refresh,
    builder: (items) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          widget.admin ? 'Sectores y territorio' : 'Mis sectores',
          widget.admin
              ? 'Configura los niveles y sectores de la organización.'
              : 'Consulta los territorios a los que tienes acceso.',
          action: widget.admin
              ? FilledButton.icon(
                  onPressed: () => edit(items),
                  icon: const Icon(Icons.add_location_alt_outlined),
                  label: const Text('Nuevo territorio'),
                )
              : null,
        ),
        if (items.isEmpty)
          EmptyBox(
            widget.admin
                ? 'Todavía no hay territorios. Crea el primero.'
                : 'Aún no tienes territorios disponibles.',
          ),
        RecordPages<Json>(
          items: items,
          builder: (context, page, start) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final s in page)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Panel(
                    padding: const EdgeInsets.all(14),
                    child: RecordTile(
                      icon: Icons.location_on_outlined,
                      title: s['name'] as String,
                      subtitle:
                          '${s['kind']} · ${s['code']}\n${s['boundary'] == null ? 'Sin perímetro' : 'Perímetro configurado'}',
                      actions: [
                        StatusChip(s['active'] == true),
                        if (widget.admin)
                          IconButton(
                            tooltip: 'Editar',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => edit(items, s),
                          ),
                        if (widget.admin)
                          TextButton.icon(
                            onPressed: () async {
                              if (await editBoundary(context, widget.api, s) ==
                                      true &&
                                  mounted) {
                                refresh();
                              }
                            },
                            icon: const Icon(Icons.draw_outlined),
                            label: const Text('Perímetro'),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
