import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../models/place.dart';

/// Bridge to the native Kotlin foreground service.
class TripService {
  static const _ch = MethodChannel('pouchai/trip');
  static const _events = EventChannel('pouchai/updates');

  static Stream<TripState>? _stream;
  static Stream<TripState> get updates =>
      _stream ??= _events.receiveBroadcastStream().map((e) => TripState.fromMap(e as Map?)).asBroadcastStream();

  static Future<void> start(Place p, double radius, {String lang = 'bn'}) {
    final z = p.effectiveZone;
    return _ch.invokeMethod('start', {
      'lat': p.lat,
      'lng': p.lng,
      'name': p.name,
      'radius': radius,
      'lang': lang,
      'zoneType': z.type,
      'zonePoints': z.flat,
      'zoneRadius': z.circleRadius,
    });
  }

  static Future<void> stop() => _ch.invokeMethod('stop');

  static Future<TripState> state() async => TripState.fromMap(await _ch.invokeMethod<Map>('state'));

  static LatLng? _toLatLng(Object? m) {
    if (m is! Map) return null;
    final lat = (m['lat'] as num?)?.toDouble(), lng = (m['lng'] as num?)?.toDouble();
    return lat == null || lng == null ? null : LatLng(lat, lng);
  }

  /// Instant cached fix (may be old). Null if none.
  static Future<LatLng?> lastLocation() async {
    try {
      return _toLatLng(await _ch.invokeMethod('lastLocation'));
    } catch (_) {
      return null;
    }
  }

  /// Fresh GPS fix; can take up to ~20 s indoors, then falls back to the cached fix.
  static Future<LatLng?> currentLocation() async {
    try {
      return _toLatLng(await _ch.invokeMethod('currentLocation'));
    } catch (_) {
      return null;
    }
  }

  static Future<bool> locationEnabled() async => await _ch.invokeMethod<bool>('locationEnabled') ?? true;
  static Future<void> openLocationSettings() => _ch.invokeMethod('openLocationSettings');
  static Future<bool> isIgnoringBattery() async => await _ch.invokeMethod<bool>('isIgnoringBattery') ?? true;
  static Future<void> requestIgnoreBattery() => _ch.invokeMethod('requestIgnoreBattery');
  static Future<bool> canFullScreen() async => await _ch.invokeMethod<bool>('canFullScreen') ?? true;
  static Future<void> openFullScreenSettings() => _ch.invokeMethod('openFullScreenSettings');
  static Future<bool> isXiaomi() async => await _ch.invokeMethod<bool>('isXiaomi') ?? false;
  static Future<void> openAutostart() => _ch.invokeMethod('openAutostart');
}
