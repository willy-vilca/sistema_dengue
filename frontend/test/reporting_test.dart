import 'dart:convert';

import 'package:dengue360/core/theme.dart';
import 'package:dengue360/features/reporting/reports_page.dart';
import 'package:dengue360/features/reporting/report_filters.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'prevention_test.dart' show mockApi, tapVisible;

http.Response reply(dynamic data) => http.Response(
  jsonEncode(data),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
const options = <String, dynamic>{
  'sectors': [
    {'id': 's1', 'name': 'Sector QA'},
  ],
  'workers': [
    {'id': 'w1', 'name': 'Trabajador QA'},
  ],
  'campaigns': [
    {
      'id': 'c1',
      'name': 'Campaña QA',
      'rounds': [
        {'id': 'r1', 'name': 'Primera'},
        {'id': 'r2', 'name': 'Segunda'},
      ],
    },
  ],
};
const preview = <String, dynamic>{
  'title': 'Padrón de viviendas',
  'basis': 'Fecha de alta',
  'columns': ['Código', 'Sector', 'Estado'],
  'rows': [
    ['INM-QA 001', 'Sector QA', 'Activo'],
  ],
  'total': 1,
  'totals': {'Viviendas': 1},
  'filters': {
    'sector': 'Todos',
    'worker': 'Todos',
    'date_from': 'Sin límite',
    'date_to': 'Sin límite',
  },
};

Widget wrap(Widget child) => MaterialApp(
  theme: dengueTheme(),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: child,
    ),
  ),
);

void main() {
  testWidgets('Reporte móvil restringe casos y exporta los filtros aplicados', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Uri? sent;
    String? saved;
    const channel = MethodChannel('pe.dengue360/reports');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      saved = (call.arguments as Map)['filename'] as String;
      return true;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final api = mockApi((request) async {
      if (request.url.path.endsWith('report-options')) return reply(options);
      if (request.method == 'POST') {
        sent = request.url;
        return reply({
          'filename': 'qa.xlsx',
          'mime': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          'data': 'AQID',
        });
      }
      return reply(preview);
    });
    await tester.pumpWidget(wrap(ReportsPage(api: api, caseAccess: false)));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Los reportes de casos requieren autorización sanitaria específica.',
      ),
      findsOneWidget,
    );
    await tapVisible(tester, find.text('Viviendas'));
    expect(find.text('Casos de dengue'), findsNothing);
    await tester.tap(find.text('Viviendas').last);
    await tester.pumpAndSettle();
    final select = find.byWidgetPredicate(
      (w) =>
          w is DropdownButtonFormField<String> &&
          w.key == const ValueKey('Sector-'),
    );
    await tapVisible(tester, select);
    await tester.tap(find.text('Sector QA').last);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Aplicar filtros'));
    await tapVisible(tester, find.text('Exportar Excel'));
    expect(sent?.queryParameters['sector_id'], 's1');
    expect(sent?.queryParameters['format'], 'xlsx');
    expect(saved, 'qa.xlsx');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Filtros de campaña conservan ronda y estado', (tester) async {
    Map<String, String>? applied;
    await tester.pumpWidget(
      wrap(
        ReportFilters(
          options: options,
          kind: 'campaigns',
          onApply: (f) => applied = f,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byKey(const ValueKey('Campaña-')));
    await tester.tap(find.text('Campaña QA').last);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byKey(const ValueKey('Ronda-')));
    await tester.tap(find.text('Segunda').last);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byKey(const ValueKey('Estado-')));
    await tester.tap(find.text('Realizada').last);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Aplicar filtros'));
    expect(applied, {
      'campaign_id': 'c1',
      'round_id': 'r2',
      'status': 'performed',
    });
    await tapVisible(tester, find.text('Limpiar'));
    expect(applied, isEmpty);
  });

  testWidgets(
    'Caso autorizado permite reporte agregado y no exige identificadores',
    (tester) async {
      final calls = <Uri>[];
      final api = mockApi((request) async {
        calls.add(request.url);
        if (request.url.path.endsWith('report-options')) return reply(options);
        return reply(preview);
      });
      await tester.pumpWidget(wrap(ReportsPage(api: api, caseAccess: true)));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Viviendas'));
      await tester.tap(find.text('Casos de dengue').last);
      await tester.pumpAndSettle();
      expect(calls.any((uri) => uri.path.endsWith('/reports/cases')), isTrue);
      expect(find.byKey(const ValueKey('Trabajador-')), findsNothing);
    },
  );
}
