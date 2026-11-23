import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/zone.dart';
import '../theme.dart';
import 'common.dart';

/// Map layers that draw a wake-up zone, plus (optionally) the wake-up distance around it.
List<Widget> zoneLayers(Zone zone, {double wakeRadius = 0, Color color = AppColors.violet, bool showPin = true}) {
  final layers = <Widget>[];

  // Outer ring: "alarm starts here". Shown for pins and circles, where it is a simple circle.
  if (wakeRadius > 0 && !zone.isPolygon) {
    layers.add(CircleLayer(circles: [
      CircleMarker(
        point: zone.center,
        radius: wakeRadius + zone.circleRadius,
        useRadiusInMeter: true,
        color: color.withValues(alpha: zone.isCircle ? 0.08 : 0.15),
        borderColor: color.withValues(alpha: zone.isCircle ? 0.6 : 1),
        borderStrokeWidth: zone.isCircle ? 1.5 : 2,
      ),
    ]));
  }

  if (zone.isCircle) {
    layers.add(CircleLayer(circles: [
      CircleMarker(
        point: zone.center,
        radius: zone.circleRadius,
        useRadiusInMeter: true,
        color: color.withValues(alpha: 0.22),
        borderColor: color,
        borderStrokeWidth: 2.5,
      ),
    ]));
  } else if (zone.isPolygon) {
    layers.add(PolygonLayer(polygons: [
      Polygon(
        points: zone.points,
        color: color.withValues(alpha: 0.22),
        borderColor: color,
        borderStrokeWidth: 2.5,
      ),
    ]));
  }

  if (showPin) {
    layers.add(MarkerLayer(markers: [
      zone.isArea
          ? Marker(
              point: zone.center,
              width: 30,
              height: 30,
              child: Container(
                decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
                child: const Icon(Icons.flag_rounded, color: Colors.white, size: 14),
              ),
            )
          : Marker(point: zone.center, width: 40, height: 40, alignment: Alignment.topCenter, child: const DestPin(size: 40)),
    ]));
  }
  return layers;
}

/// Icon that matches a zone's shape.
IconData zoneIcon(Zone? z) {
  if (z == null || !z.isArea) return Icons.place_rounded;
  if (z.isCircle) return Icons.radio_button_unchecked_rounded;
  if (z.points.length == 4 && _isAxisRect(z.points)) return Icons.crop_square_rounded;
  return Icons.pentagon_outlined;
}

bool _isAxisRect(List<LatLng> p) =>
    (p[0].latitude - p[1].latitude).abs() < 1e-9 &&
    (p[1].longitude - p[2].longitude).abs() < 1e-9 &&
    (p[2].latitude - p[3].latitude).abs() < 1e-9 &&
    (p[3].longitude - p[0].longitude).abs() < 1e-9;
