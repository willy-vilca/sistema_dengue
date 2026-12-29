import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../inspections/inspection_status.dart';
import '../prevention/prevention_status.dart';
import 'territory_api.dart';

/// Dedicated sanitized projection. Never loads the full operational property record.
class SharedPreventionPage extends StatefulWidget {
  const SharedPreventionPage({
    super.key,
    required this.service,
    required this.id,
  });
  final TerritoryApi service;
  final String id;

  @override
  State<SharedPreventionPage> createState() => _SharedPreventionPageState();
}

class _SharedPreventionPageState extends State<SharedPreventionPage> {
  int offset = 0;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent != false) {
        refresh();
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  // A fast rejection can arrive before the next frame attaches FutureBuilder.
  // Observe it immediately; the original future still delivers the error to
  // AsyncPanel, which replaces the shared details with an error/retry state.
  Future<Json> load() =>
      widget.service.sharedPrevention(widget.id, offset)..ignore();

  late Future<Json> data = load();
  void refresh() => setState(() {
    data = load();
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Prevención compartida'),
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'Actualizar ficha compartida',
          onPressed: () {
            offset = 0;
            refresh();
          },
        ),
      ],
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: AsyncPanel(
            future: data,
            retry: refresh,
            builder: (result) {
              final counts = result['counts'] as Json;
              final points = jsonList(result['points']);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PageHeading(
                    'Vivienda de mi comunidad',
                    'Información preventiva autorizada por su titular.',
                  ),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PreventionBadge(result['prevention_status']),
                        const SizedBox(height: 8),
                        Text(
                          '${counts['active']} puntos activos · ${counts['protected']} protegidos',
                        ),
                        Text(
                          '${counts['risk']} en riesgo · ${counts['pending']} pendientes',
                        ),
                        Text(
                          result['review_date'] == null
                              ? 'Sin revisión registrada'
                              : 'Última revisión: ${result['review_date']} · ${result['review_current'] == true ? "Vigente" : "Revisión pendiente"}',
                        ),
                        if (result['review_due'] != null)
                          Text('Próxima revisión: ${result['review_due']}'),
                        const SizedBox(height: 8),
                        const Text(
                          'Los datos corresponden al inventario registrado, no certifican ausencia de criaderos ni de dengue.',
                        ),
                      ],
                    ),
                  ),
                  Text(
                    'Puntos de agua',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (points.isEmpty)
                    const EmptyBox(
                      'No hay puntos activos registrados en esta página.',
                    ),
                  for (final point in points.take(recordPageSize))
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${point['type']} · ${point['space_type']}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          PreventionBadge(point['status'], point: true),
                          if (result['share_verification'] == true) ...[
                            Text(verificationLabel(point['verification'])),
                            if (point['observed_date'] != null)
                              Text(
                                'Última observación: ${pointStates[point['observed_status']] ?? "Sin evaluar"} · ${point['observed_date']}',
                              ),
                          ],
                        ],
                      ),
                    ),
                  Pagination(
                    offset: offset,
                    count: points.length,
                    change: (value) {
                      offset = value;
                      refresh();
                    },
                  ),
                  const Text(
                    'No se muestran identidades, direcciones, notas, fotografías ni datos sanitarios.',
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}
