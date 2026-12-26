import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../prevention/home_prevention.dart' show Pagination;
import 'inspection_api.dart';
import 'inspection_status.dart';

class InspectionHistoryPage extends StatefulWidget {
  const InspectionHistoryPage({
    super.key,
    required this.service,
    required this.id,
    this.task = false,
  });
  final InspectionApi service;
  final String id;
  final bool task;
  @override
  State<InspectionHistoryPage> createState() => _InspectionHistoryPageState();
}

class _InspectionHistoryPageState extends State<InspectionHistoryPage> {
  int offset = 0;
  late Future<List<Json>> data = widget.service.history(
    widget.id,
    widget.task,
    offset,
  );
  void refresh() => setState(
    () => data = widget.service.history(widget.id, widget.task, offset),
  );
  Future<void> openPhoto(Json e) async {
    final future = widget.service.evidence(e['id'] as String);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Evidencia de campo'),
        content: FutureBuilder<Json>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.hasError) return Text(errorMessage(snapshot.error!));
            if (!snapshot.hasData) {
              return const SizedBox(
                height: 100,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return Image.memory(
              base64Decode(snapshot.data!['base64_data'] as String),
              fit: BoxFit.contain,
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  String status(dynamic value) =>
      widget.task ? taskLabel(value) : visitLabel(value);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.task ? 'Historial del seguimiento' : 'Historial de visita',
      ),
    ),
    body: AsyncPanel(
      future: data,
      retry: refresh,
      builder: (events) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (events.isEmpty)
            const EmptyBox('No hay eventos registrados en esta página.'),
          for (final e in events)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    actionLabel(e['kind']),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    '${e['actor']} · ${roleLabel('${e['role']}')} · ${e['occurred_at_local']}',
                  ),
                  if (e['before']?['status'] != null &&
                      e['after']?['status'] != null)
                    Text(
                      '${status(e['before']['status'])} → ${status(e['after']['status'])}',
                    ),
                  if ('${e['note'] ?? ''}'.isNotEmpty) Text('${e['note']}'),
                  if (e['has_photo'] == true)
                    TextButton.icon(
                      onPressed: () => openPhoto(e),
                      icon: const Icon(Icons.image_outlined),
                      label: const Text('Ver evidencia'),
                    ),
                ],
              ),
            ),
          Pagination(
            offset: offset,
            count: events.length,
            change: (v) {
              offset = v;
              refresh();
            },
          ),
        ],
      ),
    ),
  );
}
