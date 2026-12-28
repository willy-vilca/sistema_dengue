import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import 'property_pages.dart';

class LinksPage extends StatefulWidget {
  const LinksPage({super.key, required this.api, required this.admin});
  final ApiClient api;
  final bool admin;
  @override
  State<LinksPage> createState() => _LinksPageState();
}

class _LinksPageState extends State<LinksPage> {
  String? status;
  int offset = 0;
  late Future<List<Json>> future = load();
  Future<List<Json>> load() => widget.api.list(
    '/household-links',
    query: {
      'status': ?status,
      'offset': '$offset',
      'limit': '$recordFetchSize',
    },
  );
  void refresh() => setState(() {
    future = load();
  });
  Future<void> requestLink() async {
    final ok = await editDialog(
      context,
      'Solicitar vínculo a una vivienda',
      [
        const FieldSpec(
          'code',
          'Código de inmueble facilitado por el titular o trabajador',
          minLength: 8,
          maxLength: 32,
        ),
      ],
      (v) async {
        await widget.api.request('POST', '/household-links', body: v);
      },
      saveLabel: 'Enviar solicitud',
    );
    if (ok == true && mounted) {
      notifyUser(
        context,
        'Solicitud enviada; espera la revisión del administrador.',
      );
      refresh();
    }
  }

  Future<void> decide(Json link, String decision) async {
    final ok = await editDialog(
      context,
      '${linkLabel(decision)} · solicitud',
      [
        const FieldSpec(
          'reason',
          'Motivo de la decisión',
          minLength: 3,
          maxLength: 300,
        ),
      ],
      (v) async {
        await widget.api.request(
          'PATCH',
          '/household-links/${link['id']}',
          body: {...v, 'status': decision},
        );
      },
    );
    if (ok == true && mounted) refresh();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeading(
        widget.admin ? 'Vínculos domiciliarios' : 'Mis vínculos',
        widget.admin
            ? 'Revisa las solicitudes antes de conceder acceso a una vivienda.'
            : 'Solicita acceso a una vivienda ya registrada o consulta el estado de tus solicitudes.',
        action: widget.admin
            ? IconButton(
                tooltip: 'Actualizar vínculos',
                onPressed: refresh,
                icon: const Icon(Icons.refresh),
              )
            : FilledButton.icon(
                onPressed: requestLink,
                icon: const Icon(Icons.link),
                label: const Text('Solicitar vínculo'),
              ),
      ),
      Panel(
        child: DropdownButtonFormField<String>(
          initialValue: status ?? '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Estado de solicitud'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Todos')),
            for (final s in ['pending', 'approved', 'rejected', 'revoked'])
              DropdownMenuItem(value: s, child: Text(linkLabel(s))),
          ],
          onChanged: (v) {
            status = v == '' ? null : v;
            offset = 0;
            refresh();
          },
        ),
      ),
      const SizedBox(height: 10),
      AsyncPanel(
        future: future,
        retry: refresh,
        builder: (items) => Column(
          children: [
            if (items.isEmpty)
              const EmptyBox('No hay solicitudes en este estado.'),
            for (final link in items.take(recordPageSize))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  child: RecordTile(
                    icon: Icons.link,
                    title: widget.admin
                        ? link['citizen_name'] as String
                        : link['sector_name'] as String,
                    subtitle: widget.admin
                        ? '${link['email']} · ${link['code']}\n${link['address']}\n${linkLabel(link['status'])} · ${link['updated_at_local'] ?? localDate(link['updated_at'])}'
                        : '${link['code'] ?? 'Solicitud privada'} · ${link['updated_at_local'] ?? localDate(link['updated_at'])}',
                    actions: [
                      Chip(label: Text(linkLabel(link['status']))),
                      if (widget.admin && link['status'] == 'pending') ...[
                        FilledButton(
                          onPressed: () => decide(link, 'approved'),
                          child: const Text('Aprobar'),
                        ),
                        OutlinedButton(
                          onPressed: () => decide(link, 'rejected'),
                          child: const Text('Rechazar'),
                        ),
                      ],
                      if (widget.admin && link['status'] == 'approved')
                        OutlinedButton(
                          onPressed: () => decide(link, 'revoked'),
                          child: const Text('Revocar'),
                        ),
                    ],
                  ),
                ),
              ),
            Row(
              children: [
                IconButton(
                  tooltip: 'Anterior',
                  onPressed: offset == 0
                      ? null
                      : () {
                          offset -= recordPageSize;
                          refresh();
                        },
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    'Página ${offset ~/ recordPageSize + 1}',
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: 'Siguiente',
                  onPressed: items.length <= recordPageSize
                      ? null
                      : () {
                          offset += recordPageSize;
                          refresh();
                        },
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}
