import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<Map<String, double>> locateDevice() {
  final result = Completer<Map<String, double>>();
  web.window.navigator.geolocation.getCurrentPosition(
    ((web.GeolocationPosition value) {
      if (!result.isCompleted) {
        result.complete({
          'latitude': value.coords.latitude,
          'longitude': value.coords.longitude,
          'accuracy': value.coords.accuracy,
        });
      }
    }).toJS,
    ((web.GeolocationPositionError error) {
      if (!result.isCompleted) {
        result.completeError(
          StateError(
            'Ubicación no disponible. Selecciona un punto manualmente.',
          ),
        );
      }
    }).toJS,
    web.PositionOptions(
      enableHighAccuracy: true,
      timeout: 15000,
      maximumAge: 0,
    ),
  );
  return result.future.timeout(const Duration(seconds: 17));
}
