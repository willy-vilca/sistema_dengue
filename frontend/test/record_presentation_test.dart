import 'dart:convert';

import 'package:dengue360/core/api.dart';
import 'package:dengue360/core/pagination.dart';
import 'package:dengue360/core/record_labels.dart';
import 'package:dengue360/features/audit.dart';
import 'package:dengue360/features/reporting/report_filters.dart';
import 'package:dengue360/features/territory/territory_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// Flutter may resolve find.byTooltip to a descendant RawTooltip rather than
// the IconButton. Find the actual button when asserting its enabled state.
Finder iconButtonWithTooltip(String tooltip) => find.byWidgetPredicate(
  (widget) => widget is IconButton && widget.tooltip == tooltip,
  description: 'IconButton with tooltip "$tooltip"',
);

void main() {
  test(
    'Historiales y filtros conservan los códigos internos y muestran español',
    () {
      expect(
        auditActionLabel('prevention.reviewed'),
        'Revisión preventiva realizada',
      );
      expect(auditActionLabel('inspection.finished'), 'Inspección finalizada');
      expect(
        auditActionLabel('inspection.point_observed'),
        'Punto de agua revisado en campo',
      );
      expect(auditActionLabel('point.updated'), 'Punto de agua actualizado');
      expect(auditActionLabel('unknown.event'), 'Operación registrada');
      expect(inspectionActionLabel('task_verified'), 'Seguimiento verificado');
      expect(
        campaignActionLabel('result'),
        'Resultado de intervención registrado',
      );
      expect(caseEventLabel('correct'), 'Cantidad corregida');
      expect(reportStateLabel('cases', 'partial'), 'Verificado parcialmente');
      expect(reportStateLabel('campaigns', 'partial'), 'Visita sin completar');
      final text = auditSnapshotText({
        'status': 'completed',
        'active': true,
        'name': 'Patio norte',
        'version': 9,
        'worker_ids': ['QA-123'],
      }, 'inspection.finished');
      expect(text, contains('Estado: Realizada'));
      expect(text, contains('Activo: Sí'));
      expect(text, contains('Nombre: Patio norte'));
      expect(text, contains('Versión: 9'));
      expect(text, contains('QA-123'));
      expect(text, isNot(contains('completed')));
    },
  );

  test(
    'Consulta de historial solicita la página y un registro de anticipación',
    () async {
      final api = ApiClient(
        baseUrl: 'http://example.invalid/api/v1',
        client: MockClient((r) async {
          expect(r.url.path, '/api/v1/properties/qa/history');
          expect(r.url.queryParameters, {'offset': '10', 'limit': '11'});
          return http.Response('[]', 200);
        }),
      );
      expect(await TerritoryApi(api).history('qa', 10), isEmpty);
    },
  );

  test(
    'Selectores recorren las páginas sin ocultar las opciones posteriores',
    () async {
      final offsets = <int>[];
      final api = ApiClient(
        baseUrl: 'http://example.invalid/api/v1',
        client: MockClient((r) async {
          final offset = int.parse(r.url.queryParameters['offset']!);
          expect(r.url.queryParameters['limit'], '100');
          offsets.add(offset);
          final rows = List.generate(
            102,
            (i) => {'id': '$i'},
          ).skip(offset).take(100).toList();
          return http.Response(jsonEncode(rows), 200);
        }),
      );
      final result = await api.lookup(
        '/catalogs',
        query: {'category': 'space_type'},
      );
      expect(result.length, 102);
      expect(result.last['id'], '101');
      expect(offsets, [0, 100]);
    },
  );

  testWidgets(
    'Colección de 23 registros: navegar y elegir cinco sin perder datos',
    (tester) async {
      final items = List.generate(23, (i) => 'Registro ${i + 1}');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RecordPages<String>(
              items: items,
              builder: (_, page, start) =>
                  Column(children: [for (final e in page) Text(e)]),
            ),
          ),
        ),
      );
      expect(find.text('Registro 1'), findsOneWidget);
      expect(find.text('Registro 10'), findsOneWidget);
      expect(find.text('Registro 11'), findsNothing);
      final next = iconButtonWithTooltip('Página siguiente');
      expect(tester.widget<IconButton>(next).onPressed, isNotNull);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('Registro 11'), findsOneWidget);
      expect(find.text('Registro 20'), findsOneWidget);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('Registro 23'), findsOneWidget);
      expect(tester.widget<IconButton>(next).onPressed, isNull);
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5 por página').last);
      await tester.pumpAndSettle();
      expect(find.text('Registro 1'), findsOneWidget);
      expect(find.text('Registro 5'), findsOneWidget);
      expect(find.text('Registro 6'), findsNothing);
    },
  );

  testWidgets(
    'Auditoría muestra diez registros, traduce cada evento y consulta la página siguiente',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final offsets = <int>[];
      final api = ApiClient(
        baseUrl: 'http://example.invalid/api/v1',
        client: MockClient((r) async {
          final offset = int.parse(r.url.queryParameters['offset']!);
          expect(r.url.queryParameters['limit'], '11');
          offsets.add(offset);
          final rows = List.generate(
            12,
            (i) => {
              'action': 'inspection.finished',
              'entity': 'property',
              'entity_id': 'QA-$i',
              'actor_name': 'Persona QA ${i + 1}',
              'actor_role': 'worker',
              'occurred_at': '2026-12-28T15:00:00Z',
            },
          ).skip(offset).take(11).toList();
          return http.Response(
            jsonEncode(rows),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: AuditPage(api: api)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Persona QA 10'), findsOneWidget);
      expect(find.textContaining('Persona QA 11'), findsNothing);
      expect(find.text('inspection.finished'), findsNothing);
      expect(find.text('Inspección finalizada'), findsWidgets);
      final next = iconButtonWithTooltip('Siguiente');
      expect(tester.widget<IconButton>(next).onPressed, isNotNull);
      await tester.ensureVisible(next);
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.textContaining('Persona QA 11'), findsOneWidget);
      expect(find.textContaining('Persona QA 12'), findsOneWidget);
      expect(tester.widget<IconButton>(next).onPressed, isNull);
      expect(offsets, [0, 10]);
    },
  );
}
