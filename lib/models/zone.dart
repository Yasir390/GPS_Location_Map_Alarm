import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Where the user wants to be woken: a pin, a circle, or a polygon of 3–6 corners.
/// Rectangles are stored as 4-corner polygons.
class Zone {
  static const point = 'point';
  static const circle = 'circle';
  static const polygon = 'polygon';
  static const maxCorners = 6;

  final String type;
  final List<LatLng> points;

  /// Circle size in metres (circles only).
  final double circleRadius;

  const Zone._(this.type, this.points, this.circleRadius);

  factory Zone.pin(LatLng p) => Zone._(point, [p], 0);
  factory Zone.round(LatLng center, double radius) => Zone._(circle, [center], radius);
  factory Zone.shape(List<LatLng> corners) => Zone._(polygon, List.unmodifiable(corners), 0);

  bool get isArea => type != point;
  bool get isPolygon => type == polygon;
  bool get isCircle => type == circle;

  /// Centre used for naming, the home preview and the "destination" marker.
  LatLng get center {
    if (type != polygon) return points.first;
    final lat = points.map((p) => p.latitude).reduce((a, b) => a + b) / points.length;
    final lng = points.map((p) => p.longitude).reduce((a, b) => a + b) / points.length;
    return LatLng(lat, lng);
  }

  /// Flat lat,lng list for the Kotlin service.
  List<double> get flat => [for (final p in points) ...[p.latitude, p.longitude]];

  /// Points to frame on a map (circles add their N/E/S/W edges).
  List<LatLng> boundsPoints({double extra = 0}) {
    if (type == polygon) return points;
    final r = (type == circle ? circleRadius : 0) + extra;
    if (r <= 0) return points;
    const d = Distance();
    final c = points.first;
    return [for (final b in [0.0, 90.0, 180.0, 270.0]) d.offset(c, r, b)];
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        'points': flat,
        'r': circleRadius,
      };

  static Zone? fromJson(Object? j) {
    if (j is! Map) return null;
    final flat = (j['points'] as List?)?.map((e) => (e as num).toDouble()).toList() ?? const [];
    if (flat.length < 2 || flat.length.isOdd) return null;
    final pts = [for (var i = 0; i < flat.length; i += 2) LatLng(flat[i], flat[i + 1])];
    return switch (j['type']) {
      polygon when pts.length >= 3 => Zone.shape(pts),
      circle => Zone.round(pts.first, ((j['r'] as num?) ?? 300).toDouble()),
      _ => Zone.pin(pts.first),
    };
  }

  bool sameAs(Zone o) {
    if (type != o.type || points.length != o.points.length) return false;
    // Two pins a few metres apart are the same stop.
    if (type == point) return const Distance()(points.first, o.points.first) < 50;
    if ((circleRadius - o.circleRadius).abs() > 1) return false;
    for (var i = 0; i < points.length; i++) {
      if ((points[i].latitude - o.points[i].latitude).abs() > 1e-5 ||
          (points[i].longitude - o.points[i].longitude).abs() > 1e-5) {
        return false;
      }
    }
    return true;
  }
}

/// Rectangle (as 4 corners) spanning two opposite corners.
List<LatLng> rectangleFrom(LatLng a, LatLng b) => [
      LatLng(a.latitude, a.longitude),
      LatLng(a.latitude, b.longitude),
      LatLng(b.latitude, b.longitude),
      LatLng(b.latitude, a.longitude),
    ];

/// If the tapped corners make edges cross (a "bow-tie"), reorder them around their
/// centre so the shape is always a clean, non-crossing outline.
/// Always returns a new list.
List<LatLng> untangle(List<LatLng> pts) {
  if (pts.length < 4 || !_selfIntersects(pts)) return List.of(pts);
  final cLat = pts.map((p) => p.latitude).reduce((a, b) => a + b) / pts.length;
  final cLng = pts.map((p) => p.longitude).reduce((a, b) => a + b) / pts.length;
  final sorted = [...pts]
    ..sort((a, b) => math
        .atan2(a.latitude - cLat, a.longitude - cLng)
        .compareTo(math.atan2(b.latitude - cLat, b.longitude - cLng)));
  return sorted;
}

bool _selfIntersects(List<LatLng> p) {
  final n = p.length;
  for (var i = 0; i < n; i++) {
    final a1 = p[i], a2 = p[(i + 1) % n];
    for (var j = i + 1; j < n; j++) {
      // skip neighbouring edges (they share a corner)
      if (j == i || (j + 1) % n == i || (i + 1) % n == j) continue;
      if (_segmentsCross(a1, a2, p[j], p[(j + 1) % n])) return true;
    }
  }
  return false;
}

bool _segmentsCross(LatLng a, LatLng b, LatLng c, LatLng d) {
  double cross(LatLng o, LatLng x, LatLng y) =>
      (x.longitude - o.longitude) * (y.latitude - o.latitude) -
      (x.latitude - o.latitude) * (y.longitude - o.longitude);
  final d1 = cross(c, d, a), d2 = cross(c, d, b), d3 = cross(a, b, c), d4 = cross(a, b, d);
  return ((d1 > 0) != (d2 > 0)) && ((d3 > 0) != (d4 > 0));
}
