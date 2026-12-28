import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/components.dart';
import '../core/session.dart';
import '../core/theme.dart';
import 'access.dart';
import 'users.dart';
import 'sectors.dart';
import 'catalogs.dart';
import 'institution.dart';
import 'audit.dart';
import 'territory/links_page.dart';
import 'territory/map_page.dart';
import 'territory/property_pages.dart';
import 'prevention/learn_page.dart';
import 'prevention/alerts_page.dart';
import 'inspections/inspection_pages.dart';
import 'inspections/inspection_api.dart';
import 'cases/cases_page.dart';
import 'campaigns/campaign_pages.dart';
import 'reporting/dashboard.dart';
import 'reporting/reports_page.dart';

class _Destination {
  const _Destination(this.label, this.icon, this.page);
  final String label;
  final IconData icon;
  final Widget page;
}

class Workspace extends StatefulWidget {
  const Workspace({super.key, required this.session});
  final SessionController session;
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  int selected = 0;
  SessionController get session => widget.session;
  bool get admin => session.user!['role'] == 'admin';
  bool get worker => session.user!['role'] == 'worker';
  List<_Destination> get destinations => [
    _Destination(
      'Inicio',
      Icons.dashboard_outlined,
      admin ? AdminDashboard(api: session.api) : Overview(session: session),
    ),
    if (admin)
      _Destination(
        'Usuarios',
        Icons.people_outline,
        UsersPage(api: session.api),
      ),
    if (admin || worker)
      _Destination(
        admin ? 'Sectores' : 'Mis sectores',
        Icons.map_outlined,
        SectorsPage(api: session.api, admin: admin),
      ),
    _Destination(
      admin || worker ? 'Inmuebles' : 'Mi vivienda',
      Icons.home_work_outlined,
      PropertiesPage(api: session.api, role: session.user!['role'] as String),
    ),
    _Destination(
      admin || worker ? 'Mapa territorial' : 'Mapa de mi zona',
      Icons.travel_explore,
      MapPage(
        api: session.api,
        role: session.user!['role'] as String,
        caseAccess: session.user!['case_access'] == true,
        caseVerify: session.user!['case_verify'] == true,
      ),
    ),
    _Destination(
      'Inspecciones y seguimientos',
      Icons.assignment_outlined,
      InspectionPage(api: session.api, role: session.user!['role'] as String),
    ),
    if (!worker || session.user!['case_access'] == true)
      _Destination(
        'Casos de dengue',
        Icons.health_and_safety_outlined,
        CasesPage(
          api: session.api,
          role: session.user!['role'] as String,
          staff: session.user!['case_access'] == true && (admin || worker),
          verify: session.user!['case_verify'] == true,
        ),
      ),
    _Destination(
      'Campañas',
      Icons.event_note_outlined,
      CampaignsPage(api: session.api, role: session.user!['role'] as String),
    ),
    if (!admin && !worker)
      _Destination(
        'Aprender y prevenir',
        Icons.school_outlined,
        LearnPage(api: session.api),
      ),
    _Destination(
      'Avisos y revisiones',
      Icons.notifications_outlined,
      AlertsPage(api: session.api, role: session.user!['role'] as String),
    ),
    if (!worker)
      _Destination(
        admin ? 'Vínculos' : 'Mis vínculos',
        Icons.link,
        LinksPage(api: session.api, admin: admin),
      ),
    if (admin)
      _Destination(
        'Catálogos',
        Icons.list_alt_outlined,
        CatalogsPage(api: session.api),
      ),
    if (admin)
      _Destination(
        'Configuración',
        Icons.settings_outlined,
        InstitutionPage(session: session),
      ),
    if (admin)
      _Destination(
        'Supervisión',
        Icons.groups_outlined,
        ReportsPage(
          key: const ValueKey('supervision'),
          api: session.api,
          caseAccess: session.user!['case_access'] == true,
          supervision: true,
        ),
      ),
    if (admin)
      _Destination(
        'Reportes',
        Icons.summarize_outlined,
        ReportsPage(
          key: const ValueKey('reports'),
          api: session.api,
          caseAccess: session.user!['case_access'] == true,
        ),
      ),
    if (admin)
      _Destination('Auditoría', Icons.history, AuditPage(api: session.api)),
    _Destination(
      'Mi perfil',
      Icons.account_circle_outlined,
      ProfilePage(session: session),
    ),
  ];
  Future<void> logout() async {
    try {
      await session.logout();
    } catch (e) {
      if (mounted) notifyUser(context, errorMessage(e));
    }
  }

  Widget nav(List<_Destination> pages, {bool drawer = false}) => SizedBox(
    width: 250,
    child: Material(
      color: Colors.white,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 16, 24),
              child: Row(
                children: [
                  if (session.institution['has_logo'] == true)
                    SizedBox(
                      width: 42,
                      height: 42,
                      child: Image.network(
                        '${session.api.logoUrl}?v=${session.institutionRevision}',
                        errorBuilder: (_, _, _) => const BrandMark(),
                      ),
                    )
                  else
                    const BrandMark(),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session.institution['name'] as String,
                          style: Theme.of(context).textTheme.titleLarge,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          session.institution['locality'] as String,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (var i = 0; i < pages.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        selected: selected == i,
                        selectedTileColor: mint,
                        selectedColor: teal,
                        leading: Icon(pages[i].icon),
                        title: Text(pages[i].label),
                        onTap: () {
                          setState(() => selected = i);
                          if (drawer) Navigator.pop(context);
                        },
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const CircleAvatar(child: Icon(Icons.person_outline)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session.user!['name'] as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          roleLabel(session.user!['role'] as String),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar sesión',
                    icon: const Icon(Icons.logout),
                    onPressed: logout,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final pages = destinations;
    if (selected >= pages.length) selected = 0;
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 860;
        final content = Column(
          children: [
            if (wide)
              Container(
                color: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 16,
                ),
                child: Row(
                  children: [
                    Text(
                      pages[selected].label,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    const Icon(
                      Icons.location_on_outlined,
                      size: 18,
                      color: teal,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        session.institution['locality'] as String,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 16),
                    StatusChip(
                      true,
                      onText: roleLabel(session.user!['role'] as String),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                key: ValueKey(selected),
                padding: EdgeInsets.all(wide ? 28 : 16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1180),
                    child: SizedBox(
                      width: double.infinity,
                      child: pages[selected].page,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
        return Scaffold(
          appBar: wide
              ? null
              : AppBar(
                  title: Text(pages[selected].label),
                  actions: [
                    IconButton(
                      tooltip: 'Cerrar sesión',
                      icon: const Icon(Icons.logout),
                      onPressed: logout,
                    ),
                  ],
                ),
          drawer: wide ? null : Drawer(child: nav(pages, drawer: true)),
          body: wide
              ? Row(
                  children: [
                    nav(pages),
                    const VerticalDivider(width: 1),
                    Expanded(child: content),
                  ],
                )
              : content,
        );
      },
    );
  }
}

class Overview extends StatefulWidget {
  const Overview({super.key, required this.session});
  final SessionController session;
  @override
  State<Overview> createState() => _OverviewState();
}

class _OverviewState extends State<Overview> {
  Future<Json>? summary;
  Future<List<Json>>? sectors;
  Future<Json>? inspectionPanel;
  String get role => widget.session.user!['role'] as String;
  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    if (role == 'admin') summary = widget.session.api.get('/admin/summary');
    if (role == 'worker') {
      sectors = widget.session.api.list('/sectors');
      inspectionPanel = InspectionApi(widget.session.api).panel();
    }
  }

  void refresh() => setState(load);
  Widget metric(String label, dynamic value, IconData icon) => Panel(
    child: Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: mint,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: teal),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$value',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
              Text(label),
            ],
          ),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        padding: const EdgeInsets.all(25),
        decoration: BoxDecoration(
          color: const Color(0xff103F36),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hola, ${(widget.session.user!['name'] as String).split(' ').first}',
                    style: const TextStyle(
                      fontSize: 27,
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    role == 'admin'
                        ? 'Gestiona el acceso y la organización territorial.'
                        : role == 'worker'
                        ? 'Consulta tus asignaciones y mantén tu cuenta al día.'
                        : 'Participa en la prevención del dengue desde tu comunidad.',
                    style: const TextStyle(
                      color: Color(0xffDDF6ED),
                      fontSize: 15,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const BrandMark(size: 60, light: true),
          ],
        ),
      ),
      const SizedBox(height: 24),
      if (role == 'admin') ...[
        PageHeading(
          'Resumen operativo',
          'Indicadores actuales de acceso y administración.',
          action: IconButton(
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh),
            onPressed: refresh,
          ),
        ),
        AsyncPanel(
          future: summary!,
          retry: refresh,
          builder: (v) => LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth >= 720
                  ? (box.maxWidth - 24) / 3
                  : box.maxWidth >= 450
                  ? (box.maxWidth - 12) / 2
                  : box.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final m in [
                    ('Ciudadanos', v['citizens'], Icons.groups_outlined),
                    ('Trabajadores', v['workers'], Icons.badge_outlined),
                    (
                      'Administradores',
                      v['admins'],
                      Icons.admin_panel_settings_outlined,
                    ),
                    (
                      'Sectores activos',
                      v['sectors'],
                      Icons.location_on_outlined,
                    ),
                    ('Eventos de auditoría', v['audit_events'], Icons.history),
                  ])
                    SizedBox(width: width, child: metric(m.$1, m.$2, m.$3)),
                ],
              );
            },
          ),
        ),
      ] else if (role == 'worker') ...[
        const PageHeading(
          'Trabajo de campo',
          'Estado de tus visitas, seguimientos y revisiones territoriales.',
        ),
        AsyncPanel(
          future: inspectionPanel!,
          retry: refresh,
          builder: (p) => InspectionMetrics(panel: p),
        ),
        const SizedBox(height: 18),
        PageHeading(
          'Asignaciones',
          'Sectores donde puedes operar.',
          action: IconButton(
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh),
            onPressed: refresh,
          ),
        ),
        AsyncPanel(
          future: sectors!,
          retry: refresh,
          builder: (items) => items.isEmpty
              ? const EmptyBox(
                  'El administrador todavía no te ha asignado sectores.',
                )
              : Panel(
                  child: Column(
                    children: [
                      RecordPages<Json>(
                        items: items,
                        builder: (context, page, start) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final s in page)
                              ListTile(
                                leading: const Icon(
                                  Icons.location_on_outlined,
                                  color: teal,
                                ),
                                title: Text(s['name'] as String),
                                subtitle: Text(s['kind'] as String),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ] else
        CitizenWelcome(api: widget.session.api),
    ],
  );
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key, required this.session});
  final SessionController session;
  @override
  Widget build(BuildContext context) {
    final u = session.user!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeading(
          'Mi perfil',
          'Gestiona tus datos y la seguridad de tu cuenta.',
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const CircleAvatar(
                radius: 30,
                child: Icon(Icons.person_outline, size: 34),
              ),
              const SizedBox(height: 12),
              Text(
                u['name'] as String,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(u['email'] as String),
              const SizedBox(height: 6),
              Text('Rol: ${roleLabel(u['role'] as String)}'),
              Text('Teléfono: ${u['phone'] ?? 'Sin registrar'}'),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Editar perfil'),
                    onPressed: () async {
                      final result = await editDialog(
                        context,
                        'Editar perfil',
                        [
                          FieldSpec(
                            'name',
                            'Nombre completo',
                            initial: u['name'],
                            minLength: 2,
                            maxLength: 120,
                          ),
                          FieldSpec(
                            'phone',
                            'Teléfono',
                            initial: u['phone'],
                            required: false,
                            maxLength: 30,
                          ),
                        ],
                        (v) async {
                          await session.api.request(
                            'PATCH',
                            '/auth/profile',
                            body: v,
                          );
                        },
                      );
                      if (result == true) await session.refreshUser();
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.lock_outline),
                    label: const Text('Cambiar contraseña'),
                    onPressed: () => changePassword(context, session),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
