import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../../core/theme.dart';
import 'home_prevention.dart';
import '../inspections/inspection_pages.dart';
import '../campaigns/campaign_pages.dart';
import 'learn_page.dart';
import 'prevention_api.dart';

class CitizenWelcome extends StatefulWidget {
  const CitizenWelcome({super.key, required this.api});
  final ApiClient api;
  @override
  State<CitizenWelcome> createState() => _CitizenWelcomeState();
}

class _CitizenWelcomeState extends State<CitizenWelcome> {
  late Future<Json> tutorial = PreventionApi(widget.api).tutorial();
  void reload() => setState(() {
    tutorial = PreventionApi(widget.api).tutorial();
  });
  @override
  Widget build(BuildContext context) => AsyncPanel(
    future: tutorial,
    retry: reload,
    builder: (value) => value['completed'] == true
        ? AlertsPage(api: widget.api, embedded: true)
        : LearnPage(api: widget.api, onComplete: reload),
  );
}

class AlertsPage extends StatefulWidget {
  const AlertsPage({
    super.key,
    required this.api,
    this.embedded = false,
    this.role = 'citizen',
  });
  final ApiClient api;
  final bool embedded;
  final String role;
  @override
  State<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends State<AlertsPage> {
  late final service = PreventionApi(widget.api);
  int offset = 0;
  late Future<List<Json>> data = service.alerts(offset);
  void reload() => setState(() {
    data = service.alerts(offset);
  });
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeading(
        widget.embedded ? 'Mis próximas revisiones' : 'Avisos y revisiones',
        'Recordatorios según la frecuencia configurada y las tareas preventivas de los inmuebles autorizados.',
        action: IconButton(
          tooltip: 'Actualizar avisos',
          onPressed: reload,
          icon: const Icon(Icons.refresh),
        ),
      ),
      if (widget.role == 'citizen')
        Panel(
          child: ListTile(
            leading: const Icon(Icons.event_note_outlined),
            title: const Text('Campañas de mi zona'),
            subtitle: const Text(
              'Consulta los avisos y las jornadas de tu vivienda.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('Campañas')),
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: CampaignsPage(api: widget.api, role: widget.role),
                  ),
                ),
              ),
            ),
          ),
        ),
      AsyncPanel(
        future: data,
        retry: reload,
        builder: (items) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (items.isEmpty)
              const EmptyBox(
                'Registra o vincula un inmueble para recibir recordatorios.',
              ),
            for (final item in items.take(recordPageSize))
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${item['code']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if ((item['messages'] as List).isEmpty)
                      const ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.check_circle_outline, color: teal),
                        title: Text('Sin tareas preventivas pendientes'),
                      ),
                    RecordPages<dynamic>(
                      items: item['messages'] as List,
                      builder: (context, page, start) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final message in page)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.notifications_active_outlined,
                                color: teal,
                              ),
                              title: Text('$message'),
                            ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => HomePreventionPage(
                              api: widget.api,
                              id: item['property_id'] as String,
                            ),
                          ),
                        );
                        if (mounted) reload();
                      },
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Ver inventario y revisión'),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => InspectionHomePage(
                              api: widget.api,
                              role: widget.role,
                              propertyId: item['property_id'] as String,
                            ),
                          ),
                        );
                        if (mounted) reload();
                      },
                      icon: const Icon(Icons.assignment_outlined),
                      label: const Text('Ver inspecciones y seguimientos'),
                    ),
                  ],
                ),
              ),
            Pagination(
              offset: offset,
              count: items.length,
              change: (v) {
                offset = v;
                reload();
              },
            ),
          ],
        ),
      ),
    ],
  );
}
