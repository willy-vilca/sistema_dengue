import 'dart:convert';

import 'package:dengue360/core/api.dart';
import 'package:dengue360/core/session.dart';
import 'package:dengue360/core/theme.dart';
import 'package:dengue360/features/access.dart';
import 'package:dengue360/features/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

SessionController testSession(String role) {
  final client = MockClient((request) async {
    if (request.url.path.endsWith('/inspections/panel')) {
      return http.Response(
        jsonEncode({
          'visits': {
            'scheduled': 1,
            'in_progress': 0,
            'completed': 2,
            'partial': 0,
            'closed': 0,
            'uninhabited': 0,
            'denied': 0,
            'rescheduled': 0,
          },
          'tasks': {'pending': 1, 'done': 0, 'verified': 0, 'reopened': 0},
          'sectors': 2,
          'expired_reviews': 0,
          'pending_homes': 1,
        }),
        200,
      );
    }
    if (request.url.path.endsWith('/report-options')) {
      return http.Response('{"sectors":[],"workers":[],"campaigns":[]}', 200);
    }
    if (request.url.path.endsWith('/dashboard')) {
      return http.Response(
        jsonEncode({
          'snapshot': {
            'registered': 2,
            'evaluated': 1,
            'active': 3,
            'protected': 1,
            'risk': 1,
            'pending': 1,
            'review_expired': 1,
            'coverage_percent': 50,
            'protection_percent': 50,
            'risk_percent': 50,
          },
          'registered_total': 2,
          'sectors_active': 2,
          'workers_active': 1,
          'campaigns': 1,
          'visits': {'completed': 2},
          'tasks': {'performed': 1, 'pending': 2},
          'sectors': [],
          'trend': [],
          'expiry': [],
          'cases': null,
          'filters': {
            'sector': 'Todos',
            'worker': 'Todos',
            'date_from': 'Sin límite',
            'date_to': 'Sin límite',
          },
          'snapshot_basis': 'Estado actual',
          'period_basis': 'Período operativo',
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    if (request.url.path.endsWith('/reports/homes') ||
        request.url.path.endsWith('/reports/workers')) {
      return http.Response(
        jsonEncode({
          'title': 'Reporte QA',
          'basis': 'Fecha efectiva',
          'columns': ['Código'],
          'rows': [],
          'total': 0,
          'totals': {'Registros': 0},
          'filters': {
            'sector': 'Todos',
            'worker': 'Todos',
            'date_from': 'Sin límite',
            'date_to': 'Sin límite',
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    if (request.url.path.endsWith('/summary')) {
      return http.Response(
        jsonEncode({
          'citizens': 2,
          'workers': 1,
          'admins': 1,
          'sectors': 2,
          'audit_events': 4,
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    if (request.url.path.endsWith('/sectors')) {
      return http.Response(
        jsonEncode([
          {
            'id': 'sector-test',
            'name': 'Sector de demostración con nombre largo',
            'kind': 'Sector',
            'code': 'DEMO-01',
            'active': true,
            'parent_id': null,
          },
        ]),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    if (request.url.path.endsWith('/users')) return http.Response('[]', 200);
    if (request.url.path.endsWith('/prevention/tutorial')) {
      return http.Response('{"completed":false,"items":[]}', 200);
    }
    if (request.url.path.endsWith('/catalogs')) {
      return http.Response(
        jsonEncode([
          {
            'id': 'catalog-test',
            'category': 'property_type',
            'code': 'DEMO',
            'label': 'Inmueble de demostración',
            'description': 'Descripción de prueba para pantallas estrechas.',
            'active': true,
            'sort_order': 1,
          },
        ]),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    if (request.url.path.endsWith('/audit')) {
      return http.Response(
        jsonEncode([
          {
            'id': 'event-test',
            'action': 'sector.created',
            'actor_role': 'admin',
            'occurred_at': '2026-12-25T15:00:00Z',
            'occurred_at_local': '25/12/2026 10:00',
            'timezone': 'America/Lima',
          },
        ]),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    return http.Response(
      jsonEncode({
        'name': 'Dengue360',
        'locality': 'Ica, Perú',
        'contact': '',
        'has_logo': false,
        'timezone': 'America/Lima',
        'territory_labels': ['Distrito', 'Sector'],
        'map_lat': -14.0,
        'map_lng': -75.0,
        'map_zoom': 13,
        'review_days': 7,
        'case_threshold': 5,
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  });
  return SessionController(
      ApiClient(client: client, baseUrl: 'http://example.invalid/api/v1'),
    )
    ..loading = false
    ..user = {
      'id': 'test',
      'name': 'Usuario ficticio',
      'email': 'user@example.com',
      'role': role,
      'active': true,
      'must_change_password': false,
    };
}

void main() {
  testWidgets('Formulario de acceso valida campos vacíos', (tester) async {
    final session = testSession('citizen')..user = null;
    await tester.pumpWidget(
      MaterialApp(
        theme: dengueTheme(),
        home: AccessPage(session: session),
      ),
    );
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();
    expect(find.text('Ingresa un correo válido.'), findsOneWidget);
    expect(find.text('Ingresa tu contraseña.'), findsOneWidget);
    expect(find.text('Crear cuenta de ciudadano'), findsOneWidget);
  });
  testWidgets('Admin desktop muestra indicadores y gestión de usuarios', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: dengueTheme(),
        home: Workspace(session: testSession('admin')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Panel de control'), findsOneWidget);
    expect(find.text('Usuarios'), findsOneWidget);
    await tester.tap(find.text('Usuarios'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo usuario'), findsOneWidget);
    await tester.tap(find.text('Nuevo usuario'));
    await tester.pumpAndSettle();
    expect(find.text('Contraseña temporal'), findsOneWidget);
  });
  testWidgets('Menú y páginas administrativas se adaptan a teléfono estrecho', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: dengueTheme(),
        home: Workspace(session: testSession('admin')),
      ),
    );
    await tester.pumpAndSettle();
    for (final entry in [
      ('Usuarios', 'Nuevo usuario'),
      ('Sectores', 'Nuevo territorio'),
      ('Catálogos', 'Nuevo elemento'),
      ('Configuración', 'Editar configuración'),
      ('Auditoría', 'Código de acción (opcional)'),
      ('Supervisión', 'Supervisión de personal'),
      ('Reportes', 'Reportes operativos'),
      ('Mi perfil', 'Editar perfil'),
    ]) {
      tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
      await tester.pumpAndSettle();
      final destination = find.descendant(
        of: find.byType(Drawer),
        matching: find.text(entry.$1),
      );
      await tester.scrollUntilVisible(
        destination,
        100,
        scrollable: find
            .descendant(
              of: find.byType(Drawer),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await Scrollable.ensureVisible(
        tester.element(destination),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      expect(destination.hitTestable(), findsOneWidget);
      await tester.tap(destination.hitTestable());
      await tester.pumpAndSettle();
      expect(
        find.text(entry.$2),
        findsWidgets,
        reason:
            'Pantalla ${entry.$1}: ${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).join(' | ')}',
      );
      expect(tester.takeException(), isNull, reason: entry.$1);
    }
  });
  testWidgets('Ciudadano y trabajador no reciben menú administrativo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: dengueTheme(),
        home: Workspace(
          key: const ValueKey('citizen'),
          session: testSession('citizen'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aprender y prevenir'), findsWidgets);
    expect(find.text('1. Identifica acumulaciones'), findsOneWidget);
    expect(find.text('Usuarios'), findsNothing);
    await tester.pumpWidget(
      MaterialApp(
        theme: dengueTheme(),
        home: Workspace(
          key: const ValueKey('worker'),
          session: testSession('worker'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mis sectores'), findsOneWidget);
    expect(find.text('Visitas programadas'), findsOneWidget);
    expect(find.text('Usuarios'), findsNothing);
  });
  test('API usa bearer en móvil y maneja errores estructurados', () async {
    final api = ApiClient(
      baseUrl: 'http://example.invalid/api/v1',
      client: MockClient((r) async {
        expect(r.headers['authorization'], 'Bearer test-token');
        return http.Response(
          '{"error":{"code":"forbidden","message":"Sin permiso"}}',
          403,
        );
      }),
    )..token = 'test-token';
    await expectLater(
      api.get('/admin/users'),
      throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 403)),
    );
  });
}
