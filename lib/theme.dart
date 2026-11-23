import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import 'settings.dart';

class AppColors {
  static const violet = Color(0xFF6C4DFF);
  static const pink = Color(0xFFFF5C8A);
  static const ink = Color(0xFF1A1036);
  static const night = Color(0xFF0E0A24);
  static const nightCard = Color(0xFF1C1640);
  static const bg = Color(0xFFF6F4FF);
  static const muted = Color(0xFF7D7899);
  static const line = Color(0xFFE7E3FA);
}

/// Surface colours that change with light/dark mode.
class Pal {
  final bool dark;
  const Pal(this.dark);
  Color get bg => dark ? AppColors.night : AppColors.bg;
  Color get card => dark ? AppColors.nightCard : Colors.white;
  Color get ink => dark ? Colors.white : AppColors.ink;
  Color get muted => dark ? const Color(0xFF9C93C9) : AppColors.muted;
  Color get line => dark ? const Color(0xFF2E2660) : AppColors.line;
  Color get shadow => dark ? Colors.black.withValues(alpha: 0.4) : AppColors.ink.withValues(alpha: 0.08);
}

extension PalX on BuildContext {
  Pal get pal => Pal(Theme.of(this).brightness == Brightness.dark);
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final pal = Pal(dark);
  final base = ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: ColorScheme.fromSeed(seedColor: AppColors.violet, brightness: b, surface: pal.bg),
    scaffoldBackgroundColor: pal.bg,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: pal.ink, displayColor: pal.ink),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

String fmtDistance(double m, {bool en = false}) {
  final km = en ? 'km' : 'কিমি';
  if (m >= 10000) return '${(m / 1000).toStringAsFixed(0)} $km';
  if (m >= 1000) {
    final v = m / 1000;
    return '${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1)} $km';
  }
  return '${m.round()} ${en ? 'm' : 'মিটার'}';
}

extension DistX on BuildContext {
  String dist(double m) => fmtDistance(m, en: isEn);
}

/// Shared OpenStreetMap tile layer (free, no key). Dark variant uses a colour filter.
TileLayer mapTiles(BuildContext context, {bool dark = false}) => TileLayer(
      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      userAgentPackageName: 'com.pouchai.pouchai',
      maxNativeZoom: 19,
      tileBuilder: dark ? darkModeTileBuilder : null,
    );

class MapAttribution extends StatelessWidget {
  final bool dark;
  const MapAttribution({super.key, this.dark = false});
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.bottomRight,
        child: Container(
          margin: const EdgeInsets.all(4),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: (dark ? Colors.black : Colors.white).withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text('© OpenStreetMap contributors',
              style: TextStyle(fontSize: 9, color: dark ? Colors.white70 : Colors.black54)),
        ),
      );
}
