import 'package:flutter/services.dart';

Future<bool> saveReport(String filename, String mime, Uint8List bytes) async =>
    await const MethodChannel('pe.dengue360/reports').invokeMethod<bool>(
      'save',
      {'filename': filename, 'mime': mime, 'bytes': bytes},
    ) ??
    false;
