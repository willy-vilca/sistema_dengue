import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/components.dart';

const roles = {
  'admin': 'Administrador',
  'worker': 'Trabajador',
  'citizen': 'Ciudadano',
};

class UsersPage extends StatefulWidget {
  const UsersPage({super.key, required this.api});
  final ApiClient api;
  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  late Future<List<Json>> future;
  final search = TextEditingController();
  String role = '';
  int offset = 0;
  static const pageSize = recordPageSize;
  @override
  void initState() {
    super.initState();
    future = load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<List<Json>> load() => widget.api.list(
    '/admin/users',
    query: {
      'search': search.text.trim(),
      'offset': '$offset',
      'limit': '$recordFetchSize',
      if (role.isNotEmpty) 'role': role,
    },
  );
  void refresh() => setState(() {
    future = load();
  });
  Future<void> add() async {
    if (await editDialog(
          context,
          'Nuevo usuario',
          const [
            FieldSpec('name', 'Nombre completo', minLength: 2, maxLength: 120),
            FieldSpec(
              'email',
              'Correo electrónico',
              type: 'email',
              maxLength: 254,
            ),
            FieldSpec(
              'phone',
              'Teléfono (opcional)',
              required: false,
              maxLength: 30,
            ),
            FieldSpec(
              'role',
              'Rol',
              initial: 'worker',
              options: {'worker': 'Trabajador', 'admin': 'Administrador'},
            ),
            FieldSpec(
              'password',
              'Contraseña temporal',
              type: 'secret',
              minLength: 10,
              maxLength: 128,
            ),
            FieldSpec(
              'case_access',
              'Autorizar acceso restringido a casos',
              type: 'bool',
            ),
            FieldSpec(
              'case_verify',
              'Autorizar verificación sanitaria (requiere acceso a casos)',
              type: 'bool',
            ),
          ],
          (v) async {
            await widget.api.request('POST', '/admin/users', body: v);
          },
        ) ==
        true) {
      refresh();
    }
  }

  Future<void> edit(Json u) async {
    if (await editDialog(
          context,
          'Editar usuario',
          [
            FieldSpec(
              'name',
              'Nombre completo',
              initial: u['name'],
              minLength: 2,
              maxLength: 120,
            ),
            FieldSpec(
              'email',
              'Correo electrónico',
              initial: u['email'],
              type: 'email',
              maxLength: 254,
            ),
            FieldSpec(
              'phone',
              'Teléfono',
              initial: u['phone'],
              required: false,
              maxLength: 30,
            ),
            FieldSpec('role', 'Rol', initial: u['role'], options: roles),
            FieldSpec(
              'active',
              'Cuenta activa',
              initial: u['active'],
              type: 'bool',
            ),
            FieldSpec(
              'case_access',
              'Autorizar acceso restringido a casos',
              initial: u['case_access'],
              type: 'bool',
            ),
            FieldSpec(
              'case_verify',
              'Autorizar verificación sanitaria (requiere acceso a casos)',
              initial: u['case_verify'] == true,
              type: 'bool',
            ),
            const FieldSpec(
              'reason',
              'Motivo del cambio',
              minLength: 3,
              maxLength: 300,
            ),
          ],
          (v) async {
            await widget.api.request(
              'PATCH',
              '/admin/users/${u['id']}',
              body: v,
            );
          },
        ) ==
        true) {
      refresh();
    }
  }

  Future<void> reset(Json u) async {
    if (await editDialog(
              context,
              'Restablecer acceso',
              const [
                FieldSpec(
                  'temporary_password',
                  'Contraseña temporal',
                  type: 'secret',
                  minLength: 10,
                  maxLength: 128,
                ),
                FieldSpec('reason', 'Motivo', minLength: 3, maxLength: 300),
              ],
              (v) async {
                await widget.api.request(
                  'POST',
                  '/admin/users/${u['id']}/reset-password',
                  body: v,
                );
              },
              saveLabel: 'Restablecer',
            ) ==
            true &&
        mounted) {
      notifyUser(
        context,
        'Contraseña cambiada; el usuario deberá actualizarla.',
      );
      refresh();
    }
  }

  Future<void> revoke(Json u) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Revocar sesiones'),
        content: Text(
          'Se cerrarán las sesiones activas de ${u['name']}. ¿Continuar?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Revocar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.request(
        'POST',
        '/admin/users/${u['id']}/revoke-sessions',
      );
      if (mounted) notifyUser(context, 'Sesiones revocadas.');
    } catch (e) {
      if (mounted) notifyUser(context, errorMessage(e));
    }
  }

  Future<void> assignments(Json u) async {
    try {
      final sectors = await widget.api.list('/sectors');
      final assigned = await widget.api.get('/admin/users/${u['id']}/sectors');
      if (!mounted) return;
      final selection = (assigned['sector_ids'] as List).cast<String>().toSet();
      final available = sectors.where((s) => s['active'] == true).toList();
      final result = await showDialog<List<String>>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: Text('Sectores de ${u['name']}'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (available.isEmpty)
                      const Text(
                        'Crea primero un territorio activo en Sectores.',
                      ),
                    RecordPages<Json>(
                      items: available,
                      builder: (context, page, start) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final s in page)
                            CheckboxListTile(
                              value: selection.contains(s['id']),
                              title: Text(s['name'] as String),
                              subtitle: Text(s['kind'] as String),
                              onChanged: (v) => setLocal(
                                () => v == true
                                    ? selection.add(s['id'] as String)
                                    : selection.remove(s['id'] as String),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(
                  ctx,
                  selection
                      .where((s) => available.any((e) => e['id'] == s))
                      .toList(),
                ),
                child: const Text('Guardar'),
              ),
            ],
          ),
        ),
      );
      if (result != null) {
        await widget.api.request(
          'PUT',
          '/admin/users/${u['id']}/sectors',
          body: {'sector_ids': result},
        );
        if (mounted) notifyUser(context, 'Asignaciones actualizadas.');
      }
    } catch (e) {
      if (mounted) notifyUser(context, errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeading(
        'Usuarios',
        'Administra cuentas, roles y permisos.',
        action: FilledButton.icon(
          onPressed: add,
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('Nuevo usuario'),
        ),
      ),
      Panel(
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 280,
              child: TextField(
                controller: search,
                onSubmitted: (_) {
                  offset = 0;
                  refresh();
                },
                decoration: InputDecoration(
                  labelText: 'Buscar por nombre o correo',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    tooltip: 'Buscar',
                    onPressed: () {
                      offset = 0;
                      refresh();
                    },
                    icon: const Icon(Icons.arrow_forward),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 200,
              child: DropdownButtonFormField<String>(
                initialValue: role,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Rol'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Todos')),
                  for (final r in roles.entries)
                    DropdownMenuItem(
                      value: r.key,
                      child: Text(r.value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) {
                  role = v ?? '';
                  offset = 0;
                  refresh();
                },
              ),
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
              const EmptyBox('No hay usuarios que coincidan con la búsqueda.'),
            for (final u in items.take(recordPageSize))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  padding: const EdgeInsets.all(14),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final actions = Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          StatusChip(u['active'] == true),
                          IconButton(
                            tooltip: 'Editar',
                            onPressed: () => edit(u),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'Más acciones',
                            onSelected: (v) {
                              if (v == 'assign') assignments(u);
                              if (v == 'reset') reset(u);
                              if (v == 'revoke') revoke(u);
                            },
                            itemBuilder: (_) => [
                              if (u['role'] == 'worker')
                                const PopupMenuItem(
                                  value: 'assign',
                                  child: Text('Asignar sectores'),
                                ),
                              const PopupMenuItem(
                                value: 'reset',
                                child: Text('Restablecer contraseña'),
                              ),
                              const PopupMenuItem(
                                value: 'revoke',
                                child: Text('Revocar sesiones'),
                              ),
                            ],
                          ),
                        ],
                      );
                      final info = Row(
                        children: [
                          CircleAvatar(
                            child: Icon(
                              u['role'] == 'admin'
                                  ? Icons.admin_panel_settings_outlined
                                  : u['role'] == 'worker'
                                  ? Icons.badge_outlined
                                  : Icons.person_outline,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  u['name'] as String,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                                Text(
                                  '${u['email']} · ${roleLabel(u['role'] as String)}',
                                ),
                                if (u['must_change_password'] == true)
                                  const Text(
                                    'Contraseña temporal',
                                    style: TextStyle(fontSize: 12),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      );
                      return box.maxWidth > 560
                          ? Row(
                              children: [
                                Expanded(child: info),
                                actions,
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                info,
                                const SizedBox(height: 6),
                                actions,
                              ],
                            );
                    },
                  ),
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Anterior',
                  onPressed: offset > 0
                      ? () {
                          offset -= pageSize;
                          refresh();
                        }
                      : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Text('Página ${offset ~/ pageSize + 1}'),
                IconButton(
                  tooltip: 'Siguiente',
                  onPressed: items.length > pageSize
                      ? () {
                          offset += pageSize;
                          refresh();
                        }
                      : null,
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
