import 'dart:convert';

import 'package:dengue360/core/api.dart';
import 'package:dengue360/core/theme.dart';
import 'package:dengue360/features/campaigns/campaign_api.dart';
import 'package:dengue360/features/campaigns/community_campaign.dart';
import 'package:dengue360/features/territory/map_page.dart';
import 'package:dengue360/features/territory/property_pages.dart';
import 'package:dengue360/features/territory/shared_prevention_page.dart';
import 'package:dengue360/features/territory/territory_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'campaigns_test.dart' show campaign, response;
import 'prevention_test.dart' show mockApi, tapVisible;

const mapConfig = {
  'latitude': -14.045,
  'longitude': -75.685,
  'zoom': 16,
  'tile_url': null,
};

Json progress(int performed, int total) => {
  'performed': performed,
  'total': total,
  'pending': total - performed,
  'percent': 100 * performed / total,
};

Json sharedResult(int offset, {bool verification = true}) => {
  'prevention_status': 'protected',
  'counts': {'active': 12, 'protected': 12, 'risk': 0, 'pending': 0},
  'review_current': true,
  'review_date': '28/12/2026',
  'review_due': '04/01/2027',
  'share_verification': verification,
  'points': [
    for (var i = offset; i < 12 && i < offset + 11; i++)
      {
        'type': 'Tipo $i',
        'space_type': 'Patio',
        'status': 'protected',
        if (verification) 'verification': 'verified',
        if (verification) 'observed_status': 'protected',
        if (verification) 'observed_date': '28/12/2026',
      },
  ],
};

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets(
    'Mapa comunitario consulta la ronda elegida y muestra sus resultados sin tareas privadas',
    (tester) async {
      phone(tester);
      final rounds = <String?>[];
      var unavailable = false;
      final api = mockApi((request) async {
        if (request.url.path.endsWith('/map-config')) {
          return response(mapConfig);
        }
        expect(request.url.path, '/api/v1/campaigns/c1/community-map');
        final selected = request.url.queryParameters['round_id'];
        rounds.add(selected);
        if (unavailable) {
          return response({
            'error': {'message': 'La campaña ya no está disponible.'},
          }, 404);
        }
        final done = selected == 'r1';
        return response({
          'progress': progress(1, 4),
          'coverage': {'complete': 0, 'total': 2, 'percent': 0},
          'rounds': [
            {...jsonList(campaign['rounds'])[0], 'progress': progress(1, 2)},
            {...jsonList(campaign['rounds'])[1], 'progress': progress(0, 2)},
          ],
          'sectors': [
            {
              'id': 's1',
              'name': 'Sector QA',
              'boundary': null,
              'progress': progress(1, 2),
              'without_marker': progress(0, 1),
            },
          ],
          'markers': [
            {
              'latitude': -14.045,
              'longitude': -75.685,
              'code': 'Vivienda compartida',
              'campaign_status': done ? 'performed' : 'pending',
            },
          ],
          'has_more': false,
        });
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: dengueTheme(),
          home: CommunityCampaignPage(
            service: CampaignApi(api),
            campaign: campaign,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(rounds, [null]);
      expect(find.text('Avance de la campaña'), findsOneWidget);
      expect(find.text('1 de 4 · 25.0 %'), findsOneWidget);
      await tapVisible(tester, find.text('Todas las rondas'));
      await tester.tap(find.text('Primera').last);
      await tester.pumpAndSettle();
      expect(rounds.last, 'r1');
      expect(
        find.text(
          'Los marcadores representan solamente la ronda seleccionada.',
        ),
        findsOneWidget,
      );
      await tapVisible(tester, find.byTooltip('Vivienda compartida'));
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Realizada'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('Ver intervención'), findsNothing);
      unavailable = true;
      await tester.tap(find.byTooltip('Actualizar avance'));
      await tester.pumpAndSettle();
      expect(find.text('La campaña ya no está disponible.'), findsOneWidget);
      expect(find.text('Avance de la campaña'), findsNothing);
      expect(find.byTooltip('Vivienda compartida'), findsNothing);
      unavailable = false;
      await tapVisible(tester, find.text('Reintentar'));
      expect(find.text('Avance de la campaña'), findsOneWidget);
      expect(rounds.last, 'r1');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Ficha compartida pagina puntos y retira el detalle si revocan el consentimiento',
    (tester) async {
      phone(tester);
      final offsets = <int>[];
      var revoked = false;
      final api = mockApi((request) async {
        expect(request.url.path, '/api/v1/territory/shared-properties/home');
        final offset = int.parse(request.url.queryParameters['offset']!);
        offsets.add(offset);
        expect(request.url.queryParameters['limit'], '11');
        if (revoked) {
          return response({
            'error': {
              'message': 'La información compartida ya no está disponible.',
            },
          }, 404);
        }
        return response(sharedResult(offset));
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: dengueTheme(),
          home: SharedPreventionPage(service: TerritoryApi(api), id: 'home'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tipo 0 · Patio'), findsOneWidget);
      expect(find.text('Tipo 9 · Patio'), findsOneWidget);
      expect(find.text('Tipo 10 · Patio'), findsNothing);
      expect(find.text('Verificación de campo vigente'), findsNWidgets(10));
      await tapVisible(tester, find.byTooltip('Página siguiente'));
      expect(offsets, [0, 10]);
      expect(find.text('Tipo 0 · Patio'), findsNothing);
      expect(find.text('Tipo 11 · Patio'), findsOneWidget);
      revoked = true;
      await tester.tap(find.byTooltip('Actualizar ficha compartida'));
      await tester.pumpAndSettle();
      expect(
        find.text('La información compartida ya no está disponible.'),
        findsOneWidget,
      );
      expect(find.text('Tipo 11 · Patio'), findsNothing);
      expect(find.text('Tipo 0 · Patio'), findsNothing);
      expect(find.text('Verificación de campo vigente'), findsNothing);
      // Retrying while revoked must still display no private details.
      await tapVisible(tester, find.text('Reintentar'));
      expect(
        find.text('La información compartida ya no está disponible.'),
        findsOneWidget,
      );
      expect(find.text('Puntos de agua'), findsNothing);
      // Only a successful, newly authorized response may restore the view.
      revoked = false;
      await tapVisible(tester, find.text('Reintentar'));
      expect(find.text('Tipo 0 · Patio'), findsOneWidget);
      expect(offsets, [0, 10, 0, 0, 0]);
      // The periodic refresh must enforce revocation as well.
      revoked = true;
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(
        find.text('La información compartida ya no está disponible.'),
        findsOneWidget,
      );
      expect(find.text('Puntos de agua'), findsNothing);
      expect(find.text('Verificación de campo vigente'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Marcador de vecino abre exclusivamente la proyección compartida',
    (tester) async {
      final requested = <String>[];
      final api = mockApi((request) async {
        final path = request.url.path;
        requested.add(path);
        if (path.endsWith('/map-config')) {
          return response(mapConfig);
        }
        if (path.endsWith('/territory/map')) {
          return response({
            'sectors': [
              {
                'id': 's1',
                'name': 'Sector QA',
                'registered': 2,
                'evaluated': 1,
                'boundary': null,
              },
            ],
            'markers': [
              {
                'id': 'shared:home',
                'kind': 'shared',
                'code': 'Vivienda con prevención compartida',
                'latitude': -14.045,
                'longitude': -75.685,
                'prevention_status': 'protected',
              },
            ],
          });
        }
        if (path.endsWith('/territory/shared-properties/home')) {
          return response(sharedResult(0, verification: false));
        }
        return http.Response('[]', 500);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: dengueTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: MapPage(api: api, role: 'citizen'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tapVisible(
        tester,
        find.byTooltip('Vivienda con prevención compartida'),
      );
      expect(find.text('Prevención compartida'), findsOneWidget);
      expect(find.text('Verificación de campo vigente'), findsNothing);
      expect(requested, contains('/api/v1/territory/shared-properties/home'));
      expect(requested, isNot(contains('/api/v1/properties/home')));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Consentimientos independientes y revocación de ubicación desactiva todos',
    (tester) async {
      phone(tester);
      final home = <String, dynamic>{
        'id': 'home',
        'code': 'INM-QA',
        'sector_name': 'Sector QA',
        'type_label': 'Vivienda',
        'address': 'Dirección propia',
        'reference': '',
        'floors': 1,
        'status': 'active',
        'location_source': 'manual',
        'created_at_local': '28/12/2026',
        'updated_at_local': '28/12/2026',
        'created_by': 'Vecino',
        'updated_by': 'Vecino',
        'version': 1,
        'latitude': -14.045,
        'longitude': -75.685,
        'spaces': [],
        'can_share': true,
        'share_location': true,
        'share_prevention': true,
        'share_prevention_details': true,
        'share_verification': true,
        'share_campaign': true,
      };
      final changes = <Json>[];
      final api = mockApi((request) async {
        if (request.url.path.endsWith('/map-config')) {
          return response(mapConfig);
        }
        if (request.url.path.endsWith('/history')) {
          return response([]);
        }
        if (request.url.path.endsWith('/share')) {
          final change = jsonDecode(request.body) as Json;
          changes.add(change);
          home.addAll(change);
          home['version'] = (home['version'] as int) + 1;
        }
        return response(home);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: dengueTheme(),
          home: PropertyDetailPage(
            service: TerritoryApi(api),
            role: 'citizen',
            id: 'home',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Compartir verificaciones de campo'));
      expect(changes.single['share_verification'], false);
      expect(changes.single['share_prevention_details'], true);
      expect(changes.single['share_campaign'], true);
      await tapVisible(tester, find.text('Compartir ubicación con mi sector'));
      expect(changes.length, 2);
      expect(changes.last.values.whereType<bool>().every((v) => !v), isTrue);
      expect(find.text('Compartir avance de fumigación'), findsNothing);
      await tapVisible(tester, find.text('Compartir ubicación con mi sector'));
      expect(find.text('Autorizar información compartida'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(changes.length, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
