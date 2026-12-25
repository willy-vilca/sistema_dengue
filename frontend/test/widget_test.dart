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
      );
    }
    if (request.url.path.endsWith('/sectors')) return http.Response('[]', 200);
    if (request.url.path.endsWith('/users')) return http.Response('[]', 200);
    return http.Response(
      jsonEncode({
        'name': 'Dengue360',
        'locality': 'Ica, Perú',
        'contact': '',
        'has_logo': false,
      }),
      200,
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
    expect(find.text('Resumen operativo'), findsOneWidget);
    expect(find.text('Usuarios'), findsOneWidget);
    await tester.tap(find.text('Usuarios'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo usuario'), findsOneWidget);
    await tester.tap(find.text('Nuevo usuario'));
    await tester.pumpAndSettle();
    expect(find.text('Contraseña temporal'), findsOneWidget);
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
    expect(find.text('Tu cuenta está activa'), findsOneWidget);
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
