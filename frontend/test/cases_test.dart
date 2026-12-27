import 'dart:convert';

import 'package:dengue360/core/api.dart';
import 'package:dengue360/core/theme.dart';
import 'package:dengue360/features/cases/case_api.dart';
import 'package:dengue360/features/cases/case_create.dart';
import 'package:dengue360/features/cases/case_detail.dart';
import 'package:dengue360/features/cases/cases_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'prevention_test.dart' show tapVisible, mockApi;

const home = <String, dynamic>{
  'id': 'home-qa',
  'code': 'QA-1',
  'address': 'Dirección ficticia',
};

http.Response response(dynamic body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void narrow(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets(
    'Autorreporte requiere declaraciones; reintento conserva cantidad y request_id',
    (tester) async {
      narrow(tester);
      final requests = <Json>[];
      final api = mockApi((request) async {
        requests.add(jsonDecode(request.body) as Json);
        if (requests.length == 1) {
          throw http.ClientException('simulated failure');
        }
        if (requests.length == 2) {
          return response({
            'error': {
              'code': 'possible_case_duplicate',
              'message': 'Posible duplicado',
            },
          }, 409);
        }
        return response({}, 201);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: dengueTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CaseCreatePage(
                      service: CaseApi(api),
                      home: home,
                      citizen: true,
                    ),
                  ),
                ),
                child: const Text('Abrir reporte'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir reporte'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(
          TextFormField,
          'Cantidad de personas diagnosticadas',
        ),
        '3',
      );
      await tapVisible(tester, find.text('Guardar reporte'));
      expect(requests, isEmpty);
      await tapVisible(
        tester,
        find.textContaining('Declaro que el diagnóstico'),
      );
      await tapVisible(tester, find.textContaining('He leído el aviso'));
      await tapVisible(tester, find.text('Guardar reporte'));
      expect(requests.length, 1);
      expect(find.textContaining('No se pudo conectar'), findsOneWidget);
      await tapVisible(tester, find.text('Guardar reporte'));
      expect(requests.length, 2);
      expect(requests[0], requests[1]);
      expect(requests[0]['quantity'], 3);
      await tapVisible(
        tester,
        find.textContaining('Confirmo que se trata de personas distintas'),
      );
      await tapVisible(tester, find.text('Guardar reporte'));
      expect(requests.length, 3);
      expect(requests[2]['request_id'], requests[0]['request_id']);
      expect(requests[2]['duplicate_ack'], true);
      expect(find.text('Abrir reporte'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Vista sin permiso de casos solo consulta agregados y no exporta',
    (tester) async {
      narrow(tester);
      final paths = <String>[];
      final api = mockApi((r) async {
        paths.add(r.url.path);
        return response({
          'sectors': [
            {'id': 's1', 'name': 'Sector QA', 'suppressed': true},
          ],
          'period_from': '2026-10-01',
          'period_to': '2026-12-27',
          'threshold': 5,
          'exact': false,
        });
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: dengueTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: CasesPage(
                api: api,
                role: 'admin',
                staff: false,
                verify: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(paths, ['/api/v1/cases/summary']);
      expect(find.textContaining('Información insuficiente'), findsOneWidget);
      expect(find.text('Registrar reporte'), findsNothing);
      expect(find.text('Copiar CSV agregado'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Permiso específico de verificación controla acciones visibles', (
    tester,
  ) async {
    narrow(tester);
    final api = mockApi((r) async {
      if (r.url.path.endsWith('/history')) return response([]);
      return response({
        'id': 'r1',
        'property_code': 'QA-1',
        'property_id': 'home-qa',
        'status': 'reported',
        'quantity': 3,
        'verified': 0,
        'diagnosis_date': '2026-12-27',
        'created_at': '27/12/2026 10:00',
        'created_by': 'QA',
        'source': 'household',
        'version': 1,
        'closed': false,
        'note': '',
      });
    });
    for (final verify in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(verify),
          theme: dengueTheme(),
          home: CaseDetailPage(
            service: CaseApi(api),
            id: 'r1',
            staff: true,
            verify: verify,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Validar cantidad'),
        verify ? findsOneWidget : findsNothing,
      );
      expect(find.text('Iniciar revisión'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
