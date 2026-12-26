import 'package:dengue360/core/api.dart';
import 'package:dengue360/core/theme.dart';
import 'package:dengue360/features/inspections/inspection_forms.dart';
import 'package:dengue360/features/inspections/inspection_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'prevention_test.dart' show tapVisible;

void main() {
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
