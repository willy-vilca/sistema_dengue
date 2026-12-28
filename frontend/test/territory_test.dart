import 'dart:convert';

import 'package:dengue360/core/api.dart';
import 'package:dengue360/core/theme.dart';
import 'package:dengue360/features/territory/map_canvas.dart';
import 'package:dengue360/features/territory/map_page.dart';
import 'package:dengue360/features/territory/property_editor.dart';
import 'package:dengue360/features/territory/territory_api.dart';
import 'package:dengue360/features/territory/links_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const center = GeoPoint(-14.046, -75.686);
const config = MapSettings(center, 16, null);
final boundary = {
  'type': 'Polygon',
  'coordinates': [
    [
      [-75.69, -14.05],
      [-75.68, -14.05],
      [-75.68, -14.04],
      [-75.69, -14.04],
      [-75.69, -14.05],
    ],
  ],
};

ApiClient testApi({void Function(Map)? onSave, GeoPoint mapCenter = center}) =>
    ApiClient(
      baseUrl: 'http://example.invalid/api/v1',
      client: MockClient((r) async {
        final path = r.url.path;
        final Object result;
        if (path.endsWith('/map-config')) {
          result = {
            'latitude': mapCenter.lat,
            'longitude': mapCenter.lng,
            'zoom': 16,
            'tile_url': null,
          };
        } else if (path.endsWith('/territory/map')) {
          result = {
            'sectors': [
              {
                'id': 'sector1',
                'name': 'Sector QA',
                'boundary': boundary,
                'registered': 1,
                'evaluated': 0,
              },
            ],
            'markers': [
              if (r.url.queryParameters['layer'] != 'sectors')
                {
                  'id': 'p1',
                  'code': 'INM-QA',
                  'latitude': -14.045,
                  'longitude': -75.685,
                  'kind': 'authorized',
                },
            ],
          };
        } else if (path.endsWith('/sectors')) {
          result = [
            {
              'id': 'sector1',
              'name': 'Sector QA',
              'boundary': boundary,
              'active': true,
            },
          ];
        } else if (path.endsWith('/catalogs')) {
          final cat = r.url.queryParameters['category'];
          result = [
            {
              'id': cat == 'space_type' ? 'space1' : 'type1',
              'label': cat == 'space_type' ? 'Patio' : 'Vivienda',
            },
          ];
        } else if (path.endsWith('/check-location')) {
          result = {'possible_duplicate': false, 'overlapping_sectors': []};
        } else if (path.endsWith('/properties') && r.method == 'POST') {
          onSave?.call(jsonDecode(r.body) as Map);
          result = {'id': 'new'};
        } else if (path.endsWith('/household-links')) {
          result = [
            {
              'id': 'link',
              'status': 'pending',
              'sector_name': 'Sector QA',
              'updated_at': '2026-12-25T19:00:00Z',
            },
          ];
        } else {
          result = [];
        }
        return http.Response(
          jsonEncode(result),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

void main() {
  test('Mercator conserva coordenadas y GeoJSON mantiene orden lon/lat', () {
    final p = unproject(project(center, 16), 16);
    expect(p.lat, closeTo(center.lat, 1e-8));
    expect(p.lng, closeTo(center.lng, 1e-8));
    expect(polygonPoints(boundary).length, 4);
    expect(polygonPoints(boundary).first.lng, -75.69);
    final generated = newRequestId();
    expect(
      generated,
      matches(
        RegExp(
          r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
        ),
      ),
    );
    expect(generated, isNot(newRequestId()));
  });
  testWidgets('Mapa sin proveedor mantiene selección, atribución y ficha', (
    tester,
  ) async {
    String? opened;
    GeoPoint? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerritoryMap(
            settings: config,
            markers: [
              {
                'id': 'p1',
                'code': 'INM-QA',
                'latitude': center.lat,
                'longitude': center.lng,
                'kind': 'authorized',
              },
            ],
            polygons: [polygonPoints(boundary)],
            onOpen: (id) => opened = id,
            onPick: (p) => picked = p,
          ),
        ),
      ),
    );
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    expect(find.textContaining('Mapa base no disponible'), findsOneWidget);
    await tester.tap(find.byTooltip('INM-QA'));
    expect(opened, 'p1');
    await tester.tapAt(
      tester.getTopLeft(find.byType(TerritoryMap)) + const Offset(80, 150),
    );
    expect(picked, isNotNull);
    await tester.tap(find.byTooltip('Acercar'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Formulario estrecho conserva registro manual cuando GPS es denegado',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const channel = MethodChannel('pe.dengue360/location');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            throw PlatformException(code: 'denied');
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      Map? saved;
      await tester.pumpWidget(
        MaterialApp(
          theme: dengueTheme(),
          home: Builder(
            builder: (c) => Scaffold(
              body: TextButton(
                onPressed: () => openPropertyEditor(
                  c,
                  TerritoryApi(testApi(onSave: (v) => saved = v)),
                  'citizen',
                ),
                child: const Text('Abrir registro'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir registro'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sector'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sector QA').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(
          TextFormField,
          'Dirección o referencia de ubicación',
        ),
        'Dirección sintética QA',
      );
      await tester.tap(find.text('Tipo de inmueble'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vivienda').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Usar mi ubicación GPS'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Usar mi ubicación GPS'));
      await tester.pumpAndSettle();
      expect(find.textContaining('GPS no disponible'), findsOneWidget);
      final lat = find.widgetWithText(TextFormField, 'Latitud'),
          lng = find.widgetWithText(TextFormField, 'Longitud');
      await tester.scrollUntilVisible(
        lat,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(lat, '-14.046');
      await tester.enterText(lng, '-75.686');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Guardar inmueble'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Guardar inmueble'));
      await tester.pumpAndSettle();
      expect(saved?['location_source'], 'manual');
      expect(saved?['latitude'], -14.046);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'El filtro de sector centra su inmueble aunque el centro institucional sea distante',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MapPage(
                api: testApi(mapCenter: const GeoPoint(-14.045, -75.67)),
                role: 'citizen',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('INM-QA'), findsNothing);
      await tester.tap(find.text('Todos mis sectores'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sector QA').last);
      await tester.pumpAndSettle();
      expect(find.byTooltip('INM-QA'), findsOneWidget);
      final map = tester.getCenter(find.byType(TerritoryMap));
      final pin = tester.getCenter(find.byTooltip('INM-QA'));
      expect((map - pin).distance, lessThan(5));
      // Select the layer control independently of its visible wording.
      await tester.tap(find.byKey(const ValueKey('territory-map-layer')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resumen de sectores').last);
      await tester.pumpAndSettle();
      expect(find.byTooltip('INM-QA'), findsNothing);
      await tester.tap(find.byTooltip('Actualizar mapa'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('INM-QA'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Solicitudes ciudadanas no muestran botones de decisión', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LinksPage(api: testApi(), admin: false)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.text('Aprobar'), findsNothing);
    expect(
      find.text('Solicitud privada'),
      findsNothing,
    ); // substring is rendered with timestamp
    expect(find.textContaining('Solicitud privada'), findsOneWidget);
  });
}
