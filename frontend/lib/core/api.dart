import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'record_labels.dart';
import 'http_client.dart'
    if (dart.library.js_interop) 'http_client_web.dart'
    as platform;

export 'page_size.dart';

typedef Json = Map<String, dynamic>;
String roleLabel(String role) => roleLabels[role] ?? 'Rol no reconocido';
List<Json> jsonList(dynamic value) =>
    (value as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

class ApiFailure implements Exception {
  const ApiFailure(this.message, [this.status = 0, this.code = 'network']);
  final String message;
  final int status;
  final String code;
  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({http.Client? client, String? baseUrl})
    : _client = client ?? platform.createClient(),
      baseUrl = baseUrl ?? _defaultUrl();
  final http.Client _client;
  final String baseUrl;
  String? token;
  VoidCallback? onUnauthorized;
  static String _defaultUrl() {
    const configured = String.fromEnvironment('API_BASE_URL');
    if (configured.isNotEmpty) return configured;
    if (kIsWeb) {
      if (['localhost', '127.0.0.1'].contains(Uri.base.host)) {
        return '${Uri.base.scheme}://${Uri.base.host}:8000/api/v1';
      }
      return '${Uri.base.origin}/api/v1';
    }
    if (kReleaseMode) {
      throw StateError('Configura API_BASE_URL HTTPS para la versión release.');
    }
    return 'http://10.0.2.2:8000/api/v1';
  }

  String get logoUrl => '$baseUrl/institution/logo';
  Future<dynamic> request(
    String method,
    String path, {
    Json? body,
    Map<String, String>? query,
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final request = http.Request(method, uri)
      ..headers.addAll({
        'Accept': 'application/json',
        'X-Dengue360-Client': kIsWeb ? 'web' : 'mobile',
        if (body != null) 'Content-Type': 'application/json',
        if (!kIsWeb && token != null) 'Authorization': 'Bearer $token',
      });
    if (body != null) request.body = jsonEncode(body);
    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _client.send(request).timeout(const Duration(seconds: 15)),
      ).timeout(const Duration(seconds: 15));
    } on Exception {
      throw const ApiFailure(
        'No se pudo conectar con el servidor. Comprueba tu conexión e inténtalo nuevamente.',
      );
    }
    dynamic decoded;
    if (response.bodyBytes.isNotEmpty) {
      try {
        decoded = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        decoded = null;
      }
    }
    if (response.statusCode >= 400) {
      if (response.statusCode == 401 &&
          path != '/auth/login' &&
          path != '/auth/me') {
        onUnauthorized?.call();
      }
      final problem = decoded is Map ? decoded['error'] : null;
      final fields = problem is Map ? problem['fields'] as List? : null;
      final extra = fields == null || fields.isEmpty
          ? ''
          : ' (${fields.map((e) => fieldLabel((e as Map)['field'].toString().split('.').last)).toSet().join(', ')})';
      throw ApiFailure(
        problem is Map
            ? '${problem['message'] ?? 'No se pudo completar la acción.'}$extra'
            : 'No se pudo completar la acción.',
        response.statusCode,
        problem is Map ? '${problem['code']}' : 'http_error',
      );
    }
    return decoded;
  }

  Future<Json> get(String path, {Map<String, String>? query}) async =>
      Map<String, dynamic>.from(
        await request('GET', path, query: query) as Map,
      );
  Future<List<Json>> list(String path, {Map<String, String>? query}) async =>
      jsonList(await request('GET', path, query: query));

  /// Complete authorized choices for selectors, not the paginated display.
  Future<List<Json>> lookup(
    String path, {
    Map<String, String> query = const {},
  }) async {
    const batchSize = 100;
    final result = <Json>[];
    for (int offset = 0; ; offset += batchSize) {
      final batch = await list(
        path,
        query: {...query, 'offset': '$offset', 'limit': '$batchSize'},
      );
      result.addAll(batch);
      if (batch.length < batchSize) return result;
    }
  }
}
