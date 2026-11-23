import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/place.dart';

/// Free place search via OpenStreetMap Nominatim (no API key).
class GeoService {
  static const _headers = {'User-Agent': 'Pouchai/1.0 (destination alarm app)'};

  static Future<List<Place>> search(String q, {double? nearLat, double? nearLng, String lang = 'bn'}) async {
    if (q.trim().length < 2) return [];
    final params = {
      'q': q,
      'format': 'jsonv2',
      'limit': '20',
      'addressdetails': '0',
      'accept-language': lang == 'en' ? 'en,bn' : 'bn,en',
    };
    if (nearLat != null && nearLng != null) {
      // Prefer (but don't restrict to) results near the user.
      params['viewbox'] = '${nearLng - 3},${nearLat + 3},${nearLng + 3},${nearLat - 3}';
    }
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', params);
    try {
      final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return [];
      final list = jsonDecode(res.body) as List;
      final places = list.map((e) {
        final display = e['display_name'] as String;
        final name = (e['name'] as String?)?.trim();
        return Place(
          name: (name == null || name.isEmpty) ? display.split(',').first : name,
          address: display,
          lat: double.parse(e['lat']),
          lng: double.parse(e['lon']),
        );
      }).toList();
      // Closest first, so local places beat same-named ones abroad.
      if (nearLat != null && nearLng != null) {
        const d = Distance();
        final me = LatLng(nearLat, nearLng);
        places.sort((a, b) => d(me, LatLng(a.lat, a.lng)).compareTo(d(me, LatLng(b.lat, b.lng))));
      }
      return places.take(8).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<Place?> reverse(double lat, double lng, {String lang = 'bn'}) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'lat': '$lat',
      'lon': '$lng',
      'format': 'jsonv2',
      'zoom': '17',
      'accept-language': lang == 'en' ? 'en,bn' : 'bn,en',
    });
    try {
      final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final e = jsonDecode(res.body);
      final display = (e['display_name'] ?? '') as String;
      if (display.isEmpty) return null;
      final name = (e['name'] as String?)?.trim();
      return Place(
        name: (name == null || name.isEmpty) ? display.split(',').first : name,
        address: display,
        lat: lat,
        lng: lng,
      );
    } catch (_) {
      return null;
    }
  }
}
