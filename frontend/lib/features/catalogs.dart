import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/components.dart';

const categories = {
  'property_type': 'Tipos de inmueble',
  'space_type': 'Espacios',
  'water_point_type': 'Puntos de agua',
  'education': 'Textos educativos',
  'recommendation': 'Recomendaciones',
};

class CatalogsPage extends StatefulWidget {
  const CatalogsPage({super.key, required this.api});
  final ApiClient api;
  @override
  State<CatalogsPage> createState() => _CatalogsPageState();
}

class _CatalogsPageState extends State<CatalogsPage> {
  String category = 'property_type';
  int offset = 0;
  late Future<List<Json>> future;
  @override
  void initState() {
    super.initState();
    future = load();
  }

  Future<List<Json>> load() => widget.api.list(
    '/catalogs',
    query: {
      'category': category,
      'include_inactive': 'true',
      'limit': '50',
      'offset': '$offset',
    },
  );
  void refresh() => setState(() => future = load());
  Future<void> edit([Json? item]) async {
    final result = await editDialog(
      context,
      item == null ? 'Nuevo elemento' : 'Editar elemento',
      [
        if (item == null) FieldSpec('code', 'Código único', maxLength: 40),
        FieldSpec('label', 'Nombre', initial: item?['label'], minLength: 2),
        FieldSpec(
          'description',
          'Descripción',
          initial: item?['description'],
          required: false,
          maxLength: 3000,
          type: 'multiline',
        ),
        FieldSpec(
          'sort_order',
          'Orden',
          initial: item?['sort_order'] ?? 0,
          type: 'int',
        ),
        FieldSpec(
          'active',
          'Disponible en formularios',
          initial: item?['active'] ?? true,
          type: 'bool',
        ),
      ],
      (values) async {
        if (item == null) values['category'] = category;
        await widget.api.request(
          item == null ? 'POST' : 'PATCH',
          item == null ? '/catalogs' : '/catalogs/${item['id']}',
          body: values,
        );
      },
    );
    if (result == true) refresh();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeading(
        'Catálogos',
        'Personaliza las opciones del sistema.',
        action: FilledButton.icon(
          onPressed: () => edit(),
          icon: const Icon(Icons.add),
          label: const Text('Nuevo elemento'),
        ),
      ),
      Panel(
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in categories.entries)
              ChoiceChip(
                label: Text(c.value),
                selected: category == c.key,
                onSelected: (_) {
                  category = c.key;
                  offset = 0;
                  refresh();
                },
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      AsyncPanel(
        future: future,
        retry: refresh,
        builder: (items) => Column(
          children: [
            if (items.isEmpty)
              const EmptyBox('Este catálogo no tiene elementos.'),
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  padding: const EdgeInsets.all(14),
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.list_alt_outlined),
                    title: Text(item['label'] as String),
                    subtitle: Text(
                      '${item['code']} · Orden ${item['sort_order']}${(item['description'] as String).isNotEmpty ? '\n${item['description']}' : ''}',
                    ),
                    trailing: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusChip(item['active'] == true),
                        IconButton(
                          tooltip: 'Editar',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => edit(item),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Anterior',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: offset > 0
                      ? () {
                          offset -= 50;
                          refresh();
                        }
                      : null,
                ),
                Text('Página ${offset ~/ 50 + 1}'),
                IconButton(
                  tooltip: 'Siguiente',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: items.length == 50
                      ? () {
                          offset += 50;
                          refresh();
                        }
                      : null,
                ),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}
