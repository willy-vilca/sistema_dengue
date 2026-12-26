import 'dart:convert';

import 'package:dengue360/core/api.dart';
import 'package:dengue360/core/theme.dart';
import 'package:dengue360/features/inspections/inspection_forms.dart';
import 'package:dengue360/features/inspections/inspection_api.dart';
import 'package:dengue360/features/inspections/visit_detail.dart';
import 'package:http/http.dart' as http;
import 'package:dengue360/features/inspections/inspection_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'prevention_test.dart' show tapVisible, mockApi;

void main() {
  testWidgets('Visita actualiza ficha inmediatamente al iniciar y refrescar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var started = false;
    var reads = 0;
    final api = mockApi((request) async {
      final path = request.url.path;
      if (path.endsWith('/inspections/visit/start')) {
        expect(jsonDecode(request.body)['version'], 1);
        started = true;
        return http.Response('{}', 200);
      }
      if (path.endsWith('/inspections/visit')) {
        reads++;
        return http.Response(
          jsonEncode({
            'id': 'visit',
            'code': 'INM-QA',
            'address': 'QA',
            'sector': 'QA',
            'property_id': 'home',
            'worker': 'Trabajador',
            'created_by': 'Admin',
            'created_at_local': '26/12/2026',
            'schedule_date': '2026-12-26',
            'status': started ? 'in_progress' : 'scheduled',
            'version': started ? 2 : 1,
            'can_work': true,
            'property_active': true,
            'spaces': [],
            'results': [],
            'tasks': [],
            'note': '',
            'started_at_local': started ? '26/12/2026 10:00' : null,
            'started_by': started ? 'Trabajador' : null,
          }),
          200,
        );
      }
      if (path.endsWith('/properties/home')) {
        return http.Response('{"spaces":[]}', 200);
      }
      if (path.endsWith('/points') || path.endsWith('/catalogs')) {
        return http.Response('[]', 200);
      }
      throw StateError('Ruta de prueba inesperada: $path');
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: dengueTheme(),
        home: VisitDetailPage(
          service: InspectionApi(api),
          role: 'worker',
          id: 'visit',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Programada'), findsOneWidget);
    await tapVisible(tester, find.text('Iniciar visita'));
    await tapVisible(tester, find.text('Iniciar visita'));
    expect(tester.takeException(), isNull);
    expect(find.text('En curso'), findsOneWidget);
    expect(find.text('Programada'), findsNothing);
    expect(reads, greaterThanOrEqualTo(2));
    final before = reads;
    await tester.tap(find.byTooltip('Actualizar visita'));
    await tester.pumpAndSettle();
    expect(reads, before + 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Inspección: reintento conserva datos e identificador', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <Json>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: dengueTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => commandForm(
                context,
                title: 'Registrar resultado',
                submitLabel: 'Finalizar visita',
                fields: const [
                  CommandField(
                    'status',
                    'Resultado',
                    initial: 'partial',
                    options: {'partial': 'Parcial', 'completed': 'Realizada'},
                  ),
                  CommandField('note', 'Motivo', lines: 3),
                  CommandField(
                    'next_date',
                    'Nueva fecha',
                    date: true,
                    initial: '2027-01-03',
                  ),
                ],
                spaces: const [
                  {'id': 'space1', 'name': 'Patio', 'floor': 1},
                  {'id': 'space2', 'name': 'Azotea', 'floor': 2},
                ],
                onSubmit: (body) async {
                  requests.add(Map.of(body));
                  if (requests.length == 1) {
                    throw StateError('Conexión simulada');
                  }
                },
              ),
              child: const Text('Abrir visita'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir visita'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Motivo'),
      'Falta revisar azotea',
    );
    await tapVisible(tester, find.text('Patio · Piso 1'));
    await tapVisible(tester, find.text('Finalizar visita'));
    expect(requests.length, 1);
    expect(requests.first['space_ids'], ['space1']);
    expect(requests.first['next_date'], '2027-01-03');
    expect(find.text('Falta revisar azotea'), findsOneWidget);
    await tapVisible(tester, find.text('Finalizar visita'));
    expect(requests.length, 2);
    expect(requests[1], requests[0]);
    expect(find.text('Abrir visita'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test('Estados de campo distinguen acceso, verificación y declaración', () {
    expect(visitStates.length, 8);
    expect(visitLabel('closed'), 'Vivienda cerrada');
    expect(visitLabel('completed'), 'Realizada');
    expect(
      verificationLabel('pending_reverification'),
      'Actualización pendiente de verificar',
    );
    expect(
      taskStates.keys,
      containsAll(['pending', 'done', 'verified', 'reopened']),
    );
  });
}
