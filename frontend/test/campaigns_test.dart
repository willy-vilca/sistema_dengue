import 'dart:convert';

import 'package:dengue360/core/api.dart';
import 'package:dengue360/core/theme.dart';
import 'package:dengue360/features/campaigns/campaign_api.dart';
import 'package:dengue360/features/campaigns/campaign_pages.dart';
import 'package:dengue360/features/campaigns/campaign_plan.dart';
import 'package:dengue360/features/campaigns/campaign_task.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'prevention_test.dart' show mockApi, tapVisible;

http.Response response(dynamic body, [int code = 200]) => http.Response(
  jsonEncode(body),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

const campaign = <String, dynamic>{
  'id': 'c1',
  'name': 'Campaña QA',
  'status': 'scheduled',
  'start_date': '2026-12-27',
  'end_date': '2026-12-29',
  'announcement': 'Jornada comunitaria',
  'sectors': [
    {'id': 's1', 'name': 'Sector QA'},
  ],
  'rounds': [
    {'id': 'r1', 'name': 'Primera', 'schedule_date': '2026-12-27'},
    {'id': 'r2', 'name': 'Segunda', 'schedule_date': '2026-12-28'},
  ],
};
const task = <String, dynamic>{
  'id': 't1',
  'code': 'INM-QA',
  'address': 'Local ficticio',
  'sector': 'Sector QA',
  'round': 'Primera',
  'schedule_date': '2026-12-27',
  'status': 'pending',
  'active': true,
  'version': 1,
  'assignees': [
    {'id': 'w1', 'name': 'Trabajador QA'},
  ],
  'can_record': true,
  'can_correct': false,
};

void main() {
  testWidgets('Ciudadano ve agenda propia y no recibe controles operativos', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = mockApi((request) async {
      if (request.url.path.endsWith('/tasks')) {
        return response([
          {
            'id': 't1',
            'code': 'INM-QA',
            'round_id': 'r1',
            'schedule_date': '2026-12-27',
            'status': 'pending',
            'next_date': null,
          },
        ]);
      }
      return response(campaign);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: dengueTheme(),
        home: CampaignDetailPage(
          service: CampaignApi(api),
          id: 'c1',
          role: 'citizen',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Jornada comunitaria', findRichText: true), findsNothing);
    expect(find.textContaining('Jornada comunitaria'), findsOneWidget);
    expect(find.text('Agenda de mi vivienda'), findsOneWidget);
    expect(find.text('INM-QA'), findsOneWidget);
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.text('Mapa por ronda'), findsNothing);
    expect(find.text('Asignar responsables'), findsNothing);
    expect(find.text('Cerrar campaña'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Resultado: reintento conserva request_id y versión', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <Json>[];
    var performed = false;
    final api = mockApi((request) async {
      if (request.method == 'POST') {
        requests.add(jsonDecode(request.body) as Json);
        if (requests.length == 1) {
          throw http.ClientException('simulated offline');
        }
        performed = true;
        return response({});
      }
      return response({
        ...task,
        if (performed) ...{
          'status': 'performed',
          'can_record': false,
          'executor': 'Trabajador QA',
        },
      });
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: dengueTheme(),
        home: CampaignTaskPage(service: CampaignApi(api), id: 't1'),
      ),
    );
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Registrar resultado'));
    await tapVisible(tester, find.text('Guardar resultado'));
    expect(requests.length, 1);
    expect(find.textContaining('No se pudo conectar'), findsOneWidget);
    await tapVisible(tester, find.text('Guardar resultado'));
    expect(requests.length, 2);
    expect(requests[0], requests[1]);
    expect(requests[1]['status'], 'performed');
    expect(requests[1]['version'], 1);
    expect(find.text('Realizada'), findsOneWidget);
    expect(find.text('Registrar resultado'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Planificación permite añadir segunda ronda y elegir sector', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final sent = <Json>[];
    final api = mockApi((request) async {
      if (request.method == 'POST') {
        sent.add(jsonDecode(request.body) as Json);
        return response({}, 201);
      }
      return response([
        {'id': 's1', 'name': 'Sector QA', 'active': true},
      ]);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: dengueTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CampaignPlanPage(service: CampaignApi(api)),
                ),
              ),
              child: const Text('Abrir plan'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir plan'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(
        TextFormField,
        'Nombre de la campaña (visible al ciudadano)',
      ),
      'Campaña QA',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Motivo interno'),
      'Plan de prueba',
    );
    await tapVisible(tester, find.text('Sector QA'));
    await tapVisible(tester, find.text('Añadir ronda'));
    await tapVisible(tester, find.text('Guardar borrador'));
    expect(sent.length, 1);
    expect(sent.first['sector_ids'], ['s1']);
    expect((sent.first['rounds'] as List).length, 2);
    expect(tester.takeException(), isNull);
  });
}
