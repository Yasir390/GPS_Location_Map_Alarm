import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/place.dart';
import '../services/trip_service.dart';
import '../settings.dart';
import '../theme.dart';
import '../models/zone.dart';
import '../widgets/common.dart';
import '../widgets/zone_layers.dart';

/// Night-mode live view while the bus is moving.
class ActiveTripScreen extends StatefulWidget {
  final TripState state;
  const ActiveTripScreen({super.key, required this.state});
  @override
  State<ActiveTripScreen> createState() => _ActiveTripScreenState();
}

class _ActiveTripScreenState extends State<ActiveTripScreen> {
  final _map = MapController();
  bool _mapReady = false;
  bool _userMovedMap = false;
  bool _stopping = false;

  TripState get s => widget.state;

  @override
  void didUpdateWidget(covariant ActiveTripScreen old) {
    super.didUpdateWidget(old);
    if (old.state.lat != s.lat || old.state.lng != s.lng) _fit();
  }

  void _fit() {
    if (!_mapReady || _userMovedMap || s.destLat == null) return;
    final pts = <LatLng>[...?s.zone?.boundsPoints(), LatLng(s.destLat!, s.destLng!)];
    if (s.lat != null) pts.add(LatLng(s.lat!, s.lng!));
    if (pts.length == 1) {
      _map.move(pts.first, 13);
    } else {
      _map.fitCamera(CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.all(48), maxZoom: 16));
    }
  }

  Future<void> _stop() async {
    if (s.alarming) {
      await TripService.stop();
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: AppColors.nightCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(context.tr('যাত্রা বাতিল করবেন?', 'Cancel this trip?'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
        content: Text(
            context.tr('বাতিল করলে গন্তব্যে পৌঁছালে অ্যালার্ম বাজবে না।',
                'If you cancel, no alarm will ring at your stop.'),
            style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('না', 'No'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.pink),
            onPressed: () => Navigator.pop(c, true),
            child: Text(context.tr('হ্যাঁ, বাতিল', 'Yes, cancel')),
          ),
        ],
      ),
    );
    if (ok == true) {
      setState(() => _stopping = true);
      await TripService.stop();
    }
  }

  String _eta() {
    final d = s.distance, v = s.speed;
    if (d == null || v == null || v < 1.5) return '—';
    final mins = ((d - s.radius).clamp(0, double.infinity) / v / 60).round();
    if (mins < 1) return context.tr('১ মিনিটের কম', '< 1 min');
    if (mins < 60) return context.tr('$mins মিনিট', '$mins min');
    return context.tr('${mins ~/ 60} ঘ ${mins % 60} মি', '${mins ~/ 60} h ${mins % 60} m');
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final dist = s.distance;
    final remaining = dist == null ? null : (dist - s.radius).clamp(0, double.infinity).toDouble();

    return Scaffold(
      backgroundColor: AppColors.night,
      body: Container(
        color: AppColors.night,
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, pad.top + 16, 20, pad.bottom + 24),
          children: [
            Row(
              children: [
                _LivePill(alarming: s.alarming),
                const Spacer(),
                Text('Pouchai', style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontWeight: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: 20),
            Text(context.tr('গন্তব্য', 'Destination'), style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 13)),
            const SizedBox(height: 4),
            Text(s.destName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800, height: 1.2)),
            const SizedBox(height: 26),

            // progress ring
            Center(
              child: SizedBox(
                width: 250,
                height: 250,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: s.alarming ? 1 : s.progress),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (_, p, _) => CustomPaint(
                    painter: _RingPainter(p),
                    child: Center(
                      child: s.alarming
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text('🚏', style: TextStyle(fontSize: 54)),
                                const SizedBox(height: 6),
                                Text(context.tr('পৌঁছে গেছেন!', 'You\'re here!'),
                                    style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                              ],
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  remaining == null ? '…' : context.dist(remaining).split(' ').first,
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 56, fontWeight: FontWeight.w900, height: 1),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  remaining == null
                                      ? context.tr('জিপিএস সিগন্যাল খুঁজছি', 'Looking for GPS signal')
                                      : context.tr('${context.dist(remaining).split(' ').last} পর অ্যালার্ম',
                                          '${context.dist(remaining).split(' ').last} to alarm'),
                                  style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 14),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 26),

            Row(
              children: [
                _Stat(icon: Icons.straighten_rounded, label: context.tr('মোট দূরত্ব', 'Distance'), value: dist == null ? '—' : context.dist(dist)),
                const SizedBox(width: 10),
                _Stat(icon: Icons.notifications_active_rounded, label: context.tr('আগে বাজবে', 'Rings before'), value: context.dist(s.radius)),
                const SizedBox(width: 10),
                _Stat(icon: Icons.schedule_rounded, label: context.tr('আনুমানিক', 'ETA'), value: _eta()),
              ],
            ),
            const SizedBox(height: 16),

            // live map
            ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: SizedBox(
                height: 220,
                child: s.destLat == null
                    ? const ColoredBox(color: AppColors.nightCard)
                    : Stack(
                        children: [
                          FlutterMap(
                            mapController: _map,
                            options: MapOptions(
                              initialCenter: LatLng(s.destLat!, s.destLng!),
                              initialZoom: 12,
                              onMapReady: () {
                                _mapReady = true;
                                _fit();
                              },
                              onMapEvent: (e) {
                                if (e.source != MapEventSource.mapController &&
                                    e.source != MapEventSource.fitCamera &&
                                    e is MapEventMoveStart) {
                                  setState(() => _userMovedMap = true);
                                }
                              },
                              // pinch only, so a vertical swipe still scrolls the page
                              interactionOptions: const InteractionOptions(
                                  flags: InteractiveFlag.pinchZoom | InteractiveFlag.doubleTapZoom),
                            ),
                            children: [
                              mapTiles(context, dark: true),
                              if (s.lat != null)
                                PolylineLayer(polylines: [
                                  Polyline(
                                    points: [LatLng(s.lat!, s.lng!), LatLng(s.destLat!, s.destLng!)],
                                    color: Colors.white.withValues(alpha: 0.5),
                                    strokeWidth: 2,
                                    pattern: StrokePattern.dashed(segments: const [8, 6]),
                                  ),
                                ]),
                              ...zoneLayers(
                                s.zone ?? Zone.pin(LatLng(s.destLat!, s.destLng!)),
                                wakeRadius: s.radius,
                                color: AppColors.pink,
                              ),
                              MarkerLayer(markers: [
                                if (s.lat != null)
                                  Marker(point: LatLng(s.lat!, s.lng!), width: 50, height: 50, child: const MeDot()),
                              ]),
                              const MapAttribution(dark: true),
                            ],
                          ),
                          if (_userMovedMap)
                            Positioned(
                              top: 10,
                              right: 10,
                              child: Material(
                                color: AppColors.nightCard,
                                shape: const CircleBorder(),
                                child: IconButton(
                                  icon: const Icon(Icons.center_focus_strong_rounded, color: Colors.white),
                                  onPressed: () {
                                    setState(() => _userMovedMap = false);
                                    _fit();
                                  },
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 16),

            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  const Text('😴', style: TextStyle(fontSize: 22)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      context.tr('অ্যাপ বন্ধ করে ফোন লক করে দিন — ব্যাকগ্রাউন্ডে আমরা নজর রাখছি।',
                          'Close the app and lock your phone — we keep watching in the background.'),
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 13, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            s.alarming
                ? PrimaryButton(label: context.tr('অ্যালার্ম বন্ধ করুন', 'Stop alarm'), icon: Icons.alarm_off_rounded, onTap: _stop)
                : SizedBox(
                    height: 58,
                    child: OutlinedButton.icon(
                      onPressed: _stopping ? null : _stop,
                      icon: const Icon(Icons.close_rounded),
                      label: Text(context.tr('যাত্রা বাতিল', 'Cancel trip'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      ),
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}

class _LivePill extends StatefulWidget {
  final bool alarming;
  const _LivePill({required this.alarming});
  @override
  State<_LivePill> createState() => _LivePillState();
}

class _LivePillState extends State<_LivePill> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.alarming ? AppColors.pink : const Color(0xFF3DDC97);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FadeTransition(
            opacity: Tween(begin: 0.3, end: 1.0).animate(_c),
            child: Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          ),
          const SizedBox(width: 8),
          Text(widget.alarming ? context.tr('অ্যালার্ম বাজছে', 'Alarm ringing') : context.tr('যাত্রা চলছে', 'Trip in progress'),
              style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13)),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final IconData icon;
  final String label, value;
  const _Stat({required this.icon, required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.nightCard, borderRadius: BorderRadius.circular(18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: const Color(0xFFB9A8FF), size: 20),
              const SizedBox(height: 8),
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: 2),
              Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 11.5)),
            ],
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  final double p;
  _RingPainter(this.p);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 14;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 16
        ..color = Colors.white.withValues(alpha: 0.07),
    );
    if (p <= 0) return;
    final rect = Rect.fromCircle(center: c, radius: r);
    final sweep = 2 * math.pi * p;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 16
        ..strokeCap = StrokeCap.round
        ..color = AppColors.violet,
    );
    // head dot
    final a = -math.pi / 2 + sweep;
    canvas.drawCircle(Offset(c.dx + r * math.cos(a), c.dy + r * math.sin(a)), 7, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.p != p;
}
