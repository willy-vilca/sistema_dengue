import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

const _channel = MethodChannel('pe.dengue360/location');
const _maxTiles = 1000;
final _pending = <String, Future<Uint8List>>{};

Future<Uint8List> loadTile(String url) {
  return _pending.putIfAbsent(url, () async {
    try {
      return await _fetch(url);
    } finally {
      _pending.remove(url);
    }
  });
}

Future<Uint8List> _fetch(String url) async {
  final root = await _channel.invokeMethod<String>('tileCacheDirectory');
  if (root == null) throw StateError('Caché no disponible');
  final directory = Directory(root);
  await directory.create(recursive: true);
  // URL contains only the provider and public tile grid; base64url is reversible and collision-free.
  final key = base64Url.encode(utf8.encode(url));
  final image = File('$root/$key.png');
  final metadata = File('$root/$key.json');
  Map<String, dynamic> cached = {};
  try {
    cached = jsonDecode(await metadata.readAsString()) as Map<String, dynamic>;
    if (await image.exists() &&
        DateTime.parse(cached['expires'] as String).isAfter(DateTime.now())) {
      return await image.readAsBytes();
    }
  } catch (_) {
    cached = {};
  }
  try {
    final response = await http
        .get(
          Uri.parse(url),
          headers: {
            'User-Agent': 'Dengue360/0.2 (pe.dengue360.dengue360)',
            if (cached['etag'] != null)
              'If-None-Match': cached['etag'] as String,
            if (cached['modified'] != null)
              'If-Modified-Since': cached['modified'] as String,
          },
        )
        .timeout(const Duration(seconds: 9));
    final control = response.headers['cache-control'] ?? '';
    final maxAge = RegExp(r'max-age=(\d+)').firstMatch(control);
    final expires = response.headers['expires'];
    var expiry = DateTime.now().add(const Duration(days: 7));
    if (maxAge != null) {
      expiry = DateTime.now().add(
        Duration(seconds: int.parse(maxAge.group(1)!)),
      );
    } else if (expires != null) {
      try {
        expiry = HttpDate.parse(expires);
      } catch (_) {}
    }
    final noStore = control.contains('no-store');
    if (control.contains('no-cache')) expiry = DateTime.now();
    if (response.statusCode == 304 && await image.exists()) {
      await metadata.writeAsString(
        jsonEncode({...cached, 'expires': expiry.toIso8601String()}),
      );
      return await image.readAsBytes();
    }
    if (response.statusCode != 200 ||
        response.bodyBytes.length > 1500000 ||
        response.headers['content-type']?.startsWith('image/') != true) {
      throw StateError('Tesela no disponible');
    }
    if (!noStore) {
      await image.writeAsBytes(response.bodyBytes);
      await metadata.writeAsString(
        jsonEncode({
          'expires': expiry.toIso8601String(),
          'etag': response.headers['etag'],
          'modified': response.headers['last-modified'],
        }),
      );
      // Bound the cache; prune only after it exceeds the configured budget.
      final tiles = await directory
          .list()
          .where((f) => f.path.endsWith('.png'))
          .toList();
      if (tiles.length > _maxTiles) {
        final ages = await Future.wait(
          tiles.map((f) async => (f, (await f.stat()).modified)),
        );
        ages.sort((a, b) => a.$2.compareTo(b.$2));
        for (final entry in ages.take(tiles.length - _maxTiles)) {
          try {
            await entry.$1.delete();
            await File(entry.$1.path.replaceFirst(RegExp(r'\.png$'), '.json'))
                .delete();
          } catch (_) {}
        }
      }
    }
    return response.bodyBytes;
  } catch (_) {
    // A previously requested tile can still be displayed during provider interruption.
    if (await image.exists()) return await image.readAsBytes();
    rethrow;
  }
}
