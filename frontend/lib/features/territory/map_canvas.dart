import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/pagination.dart';
import '../prevention/prevention_status.dart';
import '../inspections/inspection_status.dart';
import '../campaigns/campaign_status.dart';
import 'tile_native.dart' if (dart.library.js_interop) 'tile_web.dart' as tiles;

class GeoPoint {
  const GeoPoint(this.lat, this.lng);
  final double lat, lng;
  factory GeoPoint.fromJson(Json json) => GeoPoint(
    (json['latitude'] as num).toDouble(),
    (json['longitude'] as num).toDouble(),
  );
  List<double> get geoJson => [lng, lat];
  @override
  bool operator ==(Object other) =>
      other is GeoPoint && lat == other.lat && lng == other.lng;
  @override
  int get hashCode => Object.hash(lat, lng);
}

List<GeoPoint> polygonPoints(dynamic boundary) {
  if (boundary is! Map || boundary['coordinates'] is! List) return [];
  final ring = (boundary['coordinates'] as List).first as List;
  return ring
      .take(ring.length - 1)
      .map((p) => GeoPoint((p[1] as num).toDouble(), (p[0] as num).toDouble()))
      .toList();
}

GeoPoint centerOf(List<GeoPoint> points, GeoPoint fallback) {
  if (points.isEmpty) return fallback;
  return GeoPoint(
    (points.map((p) => p.lat).reduce(math.min) +
            points.map((p) => p.lat).reduce(math.max)) /
        2,
    (points.map((p) => p.lng).reduce(math.min) +
            points.map((p) => p.lng).reduce(math.max)) /
        2,
  );
}

class MapSettings {
  const MapSettings(this.center, this.zoom, this.tileUrl);
  final GeoPoint center;
  final int zoom;
  final String? tileUrl;
  factory MapSettings.fromJson(Json json) => MapSettings(
    GeoPoint.fromJson(json),
    json['zoom'] as int,
    json['tile_url'] as String?,
  );
}

Offset project(GeoPoint p, int zoom) {
  final size = 256.0 * (1 << zoom);
  final s = math.sin(p.lat.clamp(-85.0, 85.0) * math.pi / 180);
  return Offset(
    (p.lng + 180) / 360 * size,
    (.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi)) * size,
  );
}

GeoPoint unproject(Offset point, int zoom) {
  final size = 256.0 * (1 << zoom);
  final lng = ((point.dx / size * 360) % 360) - 180;
  final n = math.pi - 2 * math.pi * point.dy.clamp(0.0, size) / size;
  final lat = (2 * math.atan(math.exp(n)) - math.pi / 2) * 180 / math.pi;
  return GeoPoint(lat.clamp(-85.0, 85.0), lng);
}

/// Lightweight slippy map: only visible 256px tiles, zoom/pan, GeoJSON overlay,
/// tap selection, clustering. Coordinates remain usable without basemap.
class TerritoryMap extends StatefulWidget {
  const TerritoryMap({
    super.key,
    required this.settings,
    this.focus,
    this.polygons = const [],
    this.vertices = const [],
    this.markers = const [],
    this.selected,
    this.onPick,
    this.onOpen,
    this.height = 360,
    this.editingPolygon = false,
  });
  final MapSettings settings;
  final GeoPoint? focus, selected;
  final List<List<GeoPoint>> polygons;
  final List<GeoPoint> vertices;
  final List<Json> markers;
  final ValueChanged<GeoPoint>? onPick;
  final ValueChanged<String>? onOpen;
  final double height;
  final bool editingPolygon;
  @override
  State<TerritoryMap> createState() => _TerritoryMapState();
}

class _TerritoryMapState extends State<TerritoryMap> {
  late GeoPoint center = widget.focus ?? widget.settings.center;
  late int zoom = widget.settings.zoom.clamp(2, 19);
  late int gestureZoom;
  late GeoPoint gestureCenter;
  late Offset gestureStart;
  bool showTiles = true;
  bool tileFailed = false;

  @override
  void didUpdateWidget(covariant TerritoryMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focus != oldWidget.focus && widget.focus != null) {
      center = widget.focus!;
      zoom = math.max(widget.settings.zoom, 15).clamp(2, 19);
      tileFailed = false;
    }
  }

  void changeZoom(int next) => setState(() {
    zoom = next.clamp(2, 19);
    tileFailed = false;
  });

  void chooseCluster(List<Json> group) {
    if (zoom < 19) {
      setState(() {
        center = centerOf(group.map(GeoPoint.fromJson).toList(), center);
        zoom = math.min(zoom + 2, 19);
      });
    } else {
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('${group.length} inmuebles cercanos'),
          content: SizedBox(
            width: 320,
            child: ListView(
              shrinkWrap: true,
              children: [
                RecordPages<Json>(
                  items: group,
                  builder: (context, page, start) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final item in page)
                        ListTile(
                          leading: const Icon(Icons.home_outlined),
                          title: Text(
                            item['code']?.toString() ?? 'Ubicación compartida',
                          ),
                          onTap: item['id'] == null
                              ? null
                              : () {
                                  Navigator.pop(context);
                                  widget.onOpen?.call(item['id'] as String);
                                },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: widget.height,
        child: LayoutBuilder(
          builder: (context, box) {
            final size = Size(box.maxWidth, box.maxHeight);
            final origin =
                project(center, zoom) - Offset(size.width / 2, size.height / 2);
            Offset position(GeoPoint p) => project(p, zoom) - origin;
            final tileSize = 1 << zoom;
            final left = (origin.dx / 256).floor(),
                top = (origin.dy / 256).floor();
            final right = ((origin.dx + size.width) / 256).floor(),
                bottom = ((origin.dy + size.height) / 256).floor();
            final groups = <String, List<Json>>{};
            for (final item in widget.markers) {
              final pos = position(GeoPoint.fromJson(item));
              if (pos.dx < -25 ||
                  pos.dy < -25 ||
                  pos.dx > size.width + 25 ||
                  pos.dy > size.height + 25) {
                continue;
              }
              final key = '${(pos.dx / 42).floor()}:${(pos.dy / 42).floor()}';
              groups.putIfAbsent(key, () => []).add(item);
            }
            return Listener(
              onPointerSignal: (event) {
                if (event is PointerScrollEvent &&
                    event.kind == PointerDeviceKind.mouse) {
                  changeZoom(zoom + (event.scrollDelta.dy < 0 ? 1 : -1));
                }
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: widget.onPick == null
                    ? null
                    : (event) => widget.onPick!(
                        unproject(origin + event.localPosition, zoom),
                      ),
                onScaleStart: (event) {
                  gestureZoom = zoom;
                  gestureCenter = center;
                  gestureStart = event.localFocalPoint;
                },
                onScaleUpdate: (event) {
                  final next = (gestureZoom + math.log(event.scale) / math.ln2)
                      .round()
                      .clamp(2, 19);
                  final delta = event.localFocalPoint - gestureStart;
                  setState(() {
                    zoom = next;
                    center = unproject(
                      project(gestureCenter, zoom) - delta,
                      zoom,
                    );
                  });
                },
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    const Positioned.fill(
                      child: ColoredBox(color: Color(0xffe8eee8)),
                    ),
                    Positioned.fill(
                      child: CustomPaint(painter: _GridPainter(origin)),
                    ),
                    if (widget.settings.tileUrl != null && showTiles)
                      for (var y = top; y <= bottom; y++)
                        if (y >= 0 && y < tileSize)
                          for (var x = left; x <= right; x++)
                            Positioned(
                              left: x * 256 - origin.dx,
                              top: y * 256 - origin.dy,
                              width: 256,
                              height: 256,
                              child: _MapTile(
                                key: ValueKey('$zoom/$x/$y'),
                                url: widget.settings.tileUrl!
                                    .replaceAll('{z}', '$zoom')
                                    .replaceAll('{x}', '${x % tileSize}')
                                    .replaceAll('{y}', '$y'),
                                onError: () {
                                  if (mounted && !tileFailed) {
                                    setState(() => tileFailed = true);
                                  }
                                },
                              ),
                            ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _PolygonPainter(
                            widget.polygons
                                .map((ring) => ring.map(position).toList())
                                .toList(),
                            widget.vertices.map(position).toList(),
                          ),
                        ),
                      ),
                    ),
                    for (final group in groups.values)
                      Positioned(
                        left: position(GeoPoint.fromJson(group.first)).dx - 19,
                        top: position(GeoPoint.fromJson(group.first)).dy - 19,
                        child: Material(
                          color: group.length > 1
                              ? const Color(0xff136b5c)
                              : Colors.white,
                          elevation: 2,
                          shape: const CircleBorder(),
                          child: SizedBox(
                            width: 38,
                            height: 38,
                            child: IconButton(
                              tooltip: group.length > 1
                                  ? '${group.length} inmuebles. Ampliar'
                                  : group.first['code']?.toString() ??
                                        'Ubicación compartida',
                              padding: EdgeInsets.zero,
                              onPressed: () {
                                if (group.length > 1) {
                                  chooseCluster(group);
                                  return;
                                }
                                if (group.first['id'] != null) {
                                  widget.onOpen?.call(
                                    group.first['id'] as String,
                                  );
                                }
                              },
                              icon: group.length > 1
                                  ? Text(
                                      '${group.length}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    )
                                  : Icon(
                                      group.first['campaign_status'] != null
                                          ? interventionIcon(
                                              group.first['campaign_status'],
                                            )
                                          : group.first['inspection_status'] !=
                                                null
                                          ? visitIcon(
                                              group.first['inspection_status'],
                                            )
                                          : group.first['prevention_status'] !=
                                                null
                                          ? preventionIcon(
                                              group.first['prevention_status'],
                                            )
                                          : group.first['kind'] == 'shared'
                                          ? Icons.location_on_outlined
                                          : Icons.home,
                                      color:
                                          group.first['campaign_status'] != null
                                          ? interventionColor(
                                              group.first['campaign_status'],
                                            )
                                          : group.first['inspection_status'] !=
                                                null
                                          ? visitColor(
                                              group.first['inspection_status'],
                                            )
                                          : group.first['prevention_status'] !=
                                                null
                                          ? preventionColor(
                                              group.first['prevention_status'],
                                            )
                                          : const Color(0xff14685b),
                                      semanticLabel:
                                          group.first['campaign_status'] != null
                                          ? interventionLabel(
                                              group.first['campaign_status'],
                                            )
                                          : group.first['inspection_status'] !=
                                                null
                                          ? visitLabel(
                                              group.first['inspection_status'],
                                            )
                                          : group.first['prevention_status'] ==
                                                null
                                          ? null
                                          : preventionLabel(
                                              group.first['prevention_status'],
                                            ),
                                      size: 23,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    if (widget.selected != null)
                      Positioned(
                        left: position(widget.selected!).dx - 15,
                        top: position(widget.selected!).dy - 32,
                        child: const IgnorePointer(
                          child: Icon(
                            Icons.location_on,
                            color: Color(0xffbc4b26),
                            size: 34,
                          ),
                        ),
                      ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Column(
                        children: [
                          _mapButton(
                            'Acercar',
                            Icons.add,
                            () => changeZoom(zoom + 1),
                          ),
                          const SizedBox(height: 4),
                          _mapButton(
                            'Alejar',
                            Icons.remove,
                            () => changeZoom(zoom - 1),
                          ),
                          const SizedBox(height: 4),
                          _mapButton(
                            'Centrar mapa',
                            Icons.center_focus_strong,
                            () => setState(() {
                              center = widget.focus ?? widget.settings.center;
                              zoom = widget.settings.zoom;
                            }),
                          ),
                          const SizedBox(height: 4),
                          if (widget.settings.tileUrl != null)
                            _mapButton(
                              showTiles
                                  ? 'Ocultar cartografía'
                                  : 'Mostrar cartografía',
                              Icons.layers_outlined,
                              () => setState(() {
                                showTiles = !showTiles;
                                tileFailed = false;
                              }),
                            ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 8,
                      top: 8,
                      child: IgnorePointer(
                        child: Material(
                          color: Colors.white.withValues(alpha: .95),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.all(7),
                            child: Text(
                              widget.editingPolygon
                                  ? 'Toca para añadir vértices'
                                  : widget.onPick != null
                                  ? 'Toca para elegir punto'
                                  : 'Mapa territorial',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 6,
                      bottom: 29,
                      right: 6,
                      child: IgnorePointer(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Material(
                            color: Colors.white.withValues(alpha: .93),
                            borderRadius: BorderRadius.circular(5),
                            child: Padding(
                              padding: const EdgeInsets.all(5),
                              child: Text(
                                tileFailed ||
                                        widget.settings.tileUrl == null ||
                                        !showTiles
                                    ? 'Mapa base no disponible u oculto · datos locales visibles'
                                    : 'Zoom $zoom · ${center.lat.toStringAsFixed(4)}, ${center.lng.toStringAsFixed(4)}',
                                style: const TextStyle(fontSize: 10),
                                maxLines: 2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Positioned(
                      right: 4,
                      bottom: 4,
                      child: Material(
                        color: Colors.white,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 3,
                          ),
                          child: Tooltip(
                            message: 'OpenStreetMap — https://www.openstreetmap.org/copyright',
                            child: Text(
                              '© OpenStreetMap contributors',
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _mapButton(String label, IconData icon, VoidCallback callback) =>
      Material(
        elevation: 2,
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        child: IconButton(
          tooltip: label,
          onPressed: callback,
          icon: Icon(icon),
          constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        ),
      );
}

class _GridPainter extends CustomPainter {
  const _GridPainter(this.origin);
  final Offset origin;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xffcbd9ce)
      ..strokeWidth = 1;
    for (var x = -origin.dx % 64; x < size.width; x += 64) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = -origin.dy % 64; y < size.height; y += 64) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) =>
      origin != oldDelegate.origin;
}

class _PolygonPainter extends CustomPainter {
  const _PolygonPainter(this.polygons, this.vertices);
  final List<List<Offset>> polygons;
  final List<Offset> vertices;
  @override
  void paint(Canvas canvas, Size size) {
    for (final ring in [...polygons, if (vertices.isNotEmpty) vertices]) {
      if (ring.isEmpty) continue;
      final path = Path()..moveTo(ring.first.dx, ring.first.dy);
      for (final point in ring.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      if (ring.length >= 3) {
        path.close();
        canvas.drawPath(path, Paint()..color = const Color(0x33228b78));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xff16796b)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
    for (final p in vertices) {
      canvas.drawCircle(p, 5, Paint()..color = const Color(0xffbf6129));
    }
  }

  @override
  bool shouldRepaint(covariant _PolygonPainter oldDelegate) => true;
}

class _MapTile extends StatefulWidget {
  const _MapTile({super.key, required this.url, required this.onError});
  final String url;
  final VoidCallback onError;
  @override
  State<_MapTile> createState() => _MapTileState();
}

class _MapTileState extends State<_MapTile> {
  late Future<Uint8List> future;
  @override
  void initState() {
    super.initState();
    if (!kIsWeb) future = tiles.loadTile(widget.url);
  }

  @override
  void didUpdateWidget(covariant _MapTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!kIsWeb && widget.url != oldWidget.url) {
      future = tiles.loadTile(widget.url);
    }
  }

  Widget failed() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onError();
    });
    return const SizedBox.expand();
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return Image.network(
        widget.url,
        fit: BoxFit.fill,
        webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
        errorBuilder: (_, _, _) => failed(),
      );
    }
    return FutureBuilder(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasError) return failed();
        if (!snapshot.hasData) return const SizedBox.expand();
        return Image.memory(
          snapshot.data!,
          fit: BoxFit.fill,
          errorBuilder: (_, _, _) => failed(),
        );
      },
    );
  }
}
