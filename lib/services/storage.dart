import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/place.dart';

class Storage {
  static const _recentKey = 'recent_places';
  static const _radiusKey = 'radius';

  static Future<List<Place>> recents() async {
    final p = await SharedPreferences.getInstance();
    final all = <Place>[];
    for (final s in p.getStringList(_recentKey) ?? const <String>[]) {
      try {
        final place = Place.fromJson(jsonDecode(s) as Map<String, dynamic>);
        if (!all.any((e) => e.sameSpot(place))) all.add(place); // drop duplicates
      } catch (_) {
        // skip a corrupt entry instead of losing the whole list
      }
    }
    return all;
  }

  static Future<void> addRecent(Place place) async {
    final p = await SharedPreferences.getInstance();
    final list = (await recents()).where((e) => !e.sameSpot(place)).toList()..insert(0, place);
    await p.setStringList(_recentKey, list.take(6).map((e) => jsonEncode(e.toJson())).toList());
  }

  static Future<void> removeRecent(Place place) async {
    final p = await SharedPreferences.getInstance();
    final list = (await recents()).where((e) => !e.sameSpot(place)).toList();
    await p.setStringList(_recentKey, list.map((e) => jsonEncode(e.toJson())).toList());
  }

  /// Put a place back at [index] (used by Undo after a swipe-delete).
  static Future<void> restoreRecent(Place place, int index) async {
    final p = await SharedPreferences.getInstance();
    final list = (await recents()).where((e) => !e.sameSpot(place)).toList();
    list.insert(index.clamp(0, list.length), place);
    await p.setStringList(_recentKey, list.take(6).map((e) => jsonEncode(e.toJson())).toList());
  }

  static Future<double> radius() async => (await SharedPreferences.getInstance()).getDouble(_radiusKey) ?? 1000;
  static Future<void> setRadius(double r) async => (await SharedPreferences.getInstance()).setDouble(_radiusKey, r);

  static Future<bool> flag(String k) async => (await SharedPreferences.getInstance()).getBool(k) ?? false;
  static Future<void> setFlag(String k) async => (await SharedPreferences.getInstance()).setBool(k, true);
}
