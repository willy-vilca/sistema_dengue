import 'dart:convert';

import 'package:dengue360/core/api.dart';
import 'package:dengue360/core/theme.dart';
import 'package:dengue360/features/prevention/home_prevention.dart';
import 'package:dengue360/features/prevention/learn_page.dart';
import 'package:dengue360/features/prevention/point_editor.dart';
import 'package:dengue360/features/prevention/prevention_api.dart';
import 'package:dengue360/features/prevention/review_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const spaces = <Json>[
  {'id': 's1', 'name': 'Patio', 'floor': 1, 'active': true},
  {'id': 's2', 'name': 'Azotea', 'floor': 2, 'active': true},
];
const categories = <Json>[
  {'id': 't1', 'code': 'tank', 'label': 'Tanque', 'description': ''},
];

ApiClient mockApi(Future<http.Response> Function(http.Request) handler) =>
    ApiClient(
      client: MockClient(handler),
      baseUrl: 'http://example.invalid/api/v1',
    );

Future<void> tapVisible(WidgetTester tester, Finder target) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await Scrollable.ensureVisible(tester.element(target), alignment: .5);
  await tester.pumpAndSettle();
  // Focus/layout changes (for example an error message) may move the button.
  // Scroll explicitly until its center can actually receive a tap.
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      180,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Tutorial avanza cuatro pasos y persiste solo al completar', (
    tester,
  ) async {
    bool completed = false;
    final api = mockApi((request) async {
      if (request.url.path.endsWith('/complete')) completed = true;
      return http.Response(
        jsonEncode({'completed': completed, 'items': []}),
        200,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: dengueTheme(),
        home: Scaffold(
          body: SingleChildScrollView(child: LearnPage(api: api)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1. Identifica acumulaciones'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await tapVisible(tester, find.text('Siguiente'));
    }
    expect(completed, isFalse);
    expect(find.text('4. Registra y vuelve a revisar'), findsOneWidget);
    await tapVisible(tester, find.text('Completar tutorial'));
    expect(completed, isTrue);
    expect(find.text('Tutorial completado anteriormente.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Punto: fallo de conexión conserva formulario y request_id para reintento',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <Json>[];
      final service = PreventionApi(
        mockApi((request) async {
          requests.add(jsonDecode(request.body) as Json);
          if (requests.length == 1) {
            throw http.ClientException('simulated connection loss');
          }
          return http.Response('{}', 201);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: dengueTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PointEditor(
                      service: service,
                      homeId: 'home',
                      spaces: spaces,
                      categories: categories,
                    ),
                  ),
                ),
                child: const Text('Abrir editor'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir editor'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre del punto'),
        'Tanque QA',
      );
      await tapVisible(tester, find.text('Guardar punto'));
      expect(requests.length, 1);
      expect(
        find.textContaining('No se pudo conectar con el servidor'),
        findsOneWidget,
      );
      expect(find.text('Tanque QA'), findsOneWidget);
      await tapVisible(tester, find.text('Guardar punto'));
      expect(requests.length, 2);
      expect(requests[0], requests[1]);
      expect(find.text('Abrir editor'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Revisión vacía exige confirmar todos los espacios y ausencia explícita',
    (tester) async {
      Json? body;
      final service = PreventionApi(
        mockApi((request) async {
          body = jsonDecode(request.body) as Json;
          return http.Response('{}', 201);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: dengueTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ReviewEditor(
                      service: service,
                      homeId: 'home',
                      summary: const {'active': 0, 'inventory_revision': 3},
                      spaces: spaces,
                    ),
                  ),
                ),
                child: const Text('Abrir revisión'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir revisión'));
      await tester.pumpAndSettle();
      FilledButton confirm() => tester.widget(
        find.widgetWithText(FilledButton, 'Confirmar revisión'),
      );
      expect(confirm().onPressed, isNull);
      await tapVisible(tester, find.text('Patio'));
      await tapVisible(tester, find.text('Azotea'));
      expect(confirm().onPressed, isNull);
      await tapVisible(
        tester,
        find.textContaining('Declaro que no identifiqué'),
      );
      expect(confirm().onPressed, isNotNull);
      await tapVisible(tester, find.text('Confirmar revisión'));
      expect(body?['space_ids'], ['s1', 's2']);
      expect(body?['no_points'], true);
      expect(body?['inventory_revision'], 3);
      expect(find.text('Abrir revisión'), findsOneWidget);
    },
  );

  testWidgets(
    'Resumen sin denominador no muestra protección 100% ni certificación',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: dengueTheme(),
          home: const Scaffold(
            body: PreventionSummary({
              'status': 'no_points',
              'active': 0,
              'protected': 0,
              'risk': 0,
              'pending': 0,
              'current_protected': 0,
              'evaluated_points': 0,
              'protection_percent': null,
            }),
          ),
        ),
      );
      expect(find.text('Sin puntos identificados'), findsOneWidget);
      expect(
        find.textContaining('Protección vigente: Sin datos'),
        findsOneWidget,
      );
      expect(find.textContaining('100'), findsNothing);
      expect(find.textContaining('no certifican ausencia'), findsOneWidget);
    },
  );
}
