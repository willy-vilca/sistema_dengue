import 'package:flutter/services.dart';

const locationChannel = MethodChannel('pe.dengue360/location');

Future<Map<String, double>> locateDevice() async {
  final result = await locationChannel.invokeMapMethod<String, double>(
    'locate',
  );
  if (result == null) throw StateError('Ubicación no disponible.');
  return result;
}
