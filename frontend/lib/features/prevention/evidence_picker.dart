import 'dart:convert';

import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';

Future<Json?> chooseEvidence() async {
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 1024,
    maxHeight: 1024,
    imageQuality: 75,
  );
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  final png =
      bytes.length >= 8 &&
      bytes[0] == 137 &&
      bytes[1] == 80 &&
      bytes[2] == 78 &&
      bytes[3] == 71;
  final jpeg =
      bytes.length >= 3 &&
      bytes[0] == 255 &&
      bytes[1] == 216 &&
      bytes[2] == 255;
  if (bytes.length > 500000 || (!png && !jpeg)) {
    throw const ApiFailure('Selecciona una imagen PNG o JPG de hasta 500 KB.');
  }
  return {
    'content_type': png ? 'image/png' : 'image/jpeg',
    'base64_data': base64Encode(bytes),
  };
}
