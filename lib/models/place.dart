import 'package:latlong2/latlong.dart';

import 'zone.dart';

class Place {
  final String name;
  final String address;
  final double lat;
  final double lng;

  /// Null means a plain pin at [lat], [lng].
  final Zone? zone;

  const Place({required this.name, required this.address, required this.lat, required this.lng, this.zone});

  Zone get effectiveZone => zone ?? Zone.pin(LatLng(lat, lng));
  bool get isArea => zone?.isArea ?? false;

  Map<String, dynamic> toJson() => {
        'name': name,
        'address': address,
        'lat': lat,
        'lng': lng,
        if (zone != null) 'zone': zone!.toJson(),
      };

  factory Place.fromJson(Map<String, dynamic> j) => Place(
        name: j['name'] as String,
        address: (j['address'] ?? '') as String,
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        zone: Zone.fromJson(j['zone']),
      );

  bool sameSpot(Place o) {
    if (effectiveZone.sameAs(o.effectiveZone)) return true;
    // Same-named pins on the same street (e.g. re-picked a few metres apart) are one stop.
    return !isArea && !o.isArea && name == o.name && const Distance()(LatLng(lat, lng), LatLng(o.lat, o.lng)) < 150;
  }
}

/// Live state pushed from the Kotlin TrackingService.
class TripState {
  final bool tracking;
  final bool alarming;
  final String destName;
  final double? destLat, destLng;
  final double radius;

  /// Metres from the phone to the zone (0 when inside an area).
  final double? distance;
  final double? startDistance;
  final double? lat, lng;
  final double? speed;
  final Zone? zone;

  const TripState({
    this.tracking = false,
    this.alarming = false,
    this.destName = '',
    this.destLat,
    this.destLng,
    this.radius = 1000,
    this.distance,
    this.startDistance,
    this.lat,
    this.lng,
    this.speed,
    this.zone,
  });

  static const idle = TripState();

  factory TripState.fromMap(Map<dynamic, dynamic>? m) {
    if (m == null) return idle;
    double? d(String k) => (m[k] as num?)?.toDouble();
    return TripState(
      tracking: m['tracking'] == true,
      alarming: m['alarming'] == true,
      destName: (m['destName'] ?? '') as String,
      destLat: d('destLat'),
      destLng: d('destLng'),
      radius: d('radius') ?? 1000,
      distance: d('distance'),
      startDistance: d('startDistance'),
      lat: d('lat'),
      lng: d('lng'),
      speed: d('speed'),
      zone: Zone.fromJson({'type': m['zoneType'], 'points': m['zonePoints'], 'r': m['zoneRadius']}),
    );
  }

  /// 0..1 how far along the trip we are.
  double get progress {
    final s = startDistance, c = distance;
    if (s == null || c == null) return 0;
    final span = (s - radius).clamp(1, double.infinity);
    return ((s - c) / span).clamp(0, 1).toDouble();
  }
}
