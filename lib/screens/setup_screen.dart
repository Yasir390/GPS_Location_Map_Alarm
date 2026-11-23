import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/place.dart';
import '../services/storage.dart';
import '../services/trip_service.dart';
import '../settings.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/zone_layers.dart';
import 'pick_place_screen.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  static const _radii = [300.0, 500.0, 1000.0, 2000.0, 5000.0];

  Place? _dest;
  double _radius = 1000;
  List<Place> _recents = [];
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await Storage.recents();
    final rad = await Storage.radius();
    if (!mounted) return;
    setState(() {
      _recents = r;
      _radius = rad;
    });
  }

  Future<void> _pick() async {
    final p = await Navigator.of(context).push<Place>(
      MaterialPageRoute(builder: (_) => PickPlaceScreen(initial: _dest)),
    );
    if (p != null) setState(() => _dest = p);
  }

  Future<bool> _ensurePermissions() async {
    final loc = await Permission.locationWhenInUse.request();
    if (!loc.isGranted) {
      if (!mounted) return false;
      await showInfoSheet(
        context,
        icon: Icons.location_off_rounded,
        title: context.tr('লোকেশন পারমিশন লাগবে', 'Location permission needed'),
        body: context.tr(
          'আপনি গন্তব্যের কাছে এসেছেন কিনা বুঝতে অ্যাপটির লোকেশন জানা দরকার। সেটিংস থেকে "Allow" দিন।',
          'The app needs your location to know when you are near your stop. Please tap "Allow" in Settings.',
        ),
        action: context.tr('সেটিংস খুলুন', 'Open settings'),
        onAction: openAppSettings,
      );
      return false;
    }
    await Permission.notification.request();

    if (!await Storage.flag('asked_battery') && !await TripService.isIgnoringBattery()) {
      await Storage.setFlag('asked_battery');
      if (!mounted) return false;
      await showInfoSheet(
        context,
        icon: Icons.battery_saver_rounded,
        title: context.tr('ব্যাটারি সেভার থেকে বাদ দিন', 'Turn off battery saver for Pouchai'),
        body: context.tr(
          'অনেক ফোন ব্যাকগ্রাউন্ডে অ্যাপ বন্ধ করে দেয়। লম্বা যাত্রায় অ্যালার্ম যেন মিস না হয়, পরের স্ক্রিনে "Allow" চাপুন।',
          'Many phones stop apps in the background. So the alarm never misses on long trips, tap "Allow" on the next screen.',
        ),
        action: context.tr('ঠিক আছে', 'OK'),
        onAction: TripService.requestIgnoreBattery,
      );
    }
    if (!await Storage.flag('asked_fullscreen') && !await TripService.canFullScreen()) {
      await Storage.setFlag('asked_fullscreen');
      if (!mounted) return false;
      await showInfoSheet(
        context,
        icon: Icons.fullscreen_rounded,
        title: context.tr('লক স্ক্রিনে অ্যালার্ম দেখান', 'Show alarm on lock screen'),
        body: context.tr(
          'ফোন লক থাকলেও যেন পুরো স্ক্রিনে অ্যালার্ম আসে, পরের স্ক্রিনে পারমিশনটি চালু করুন।',
          'To show the alarm full-screen even when the phone is locked, turn on this permission on the next screen.',
        ),
        action: context.tr('চালু করুন', 'Turn on'),
        onAction: TripService.openFullScreenSettings,
      );
    }
    // "Allow all the time" lets tracking recover if the system restarts it while the
    // phone is locked. Optional: the trip still works with "While using the app".
    if (!await Storage.flag('asked_bg_location') && !await Permission.locationAlways.isGranted) {
      await Storage.setFlag('asked_bg_location');
      if (!mounted) return false;
      await showInfoSheet(
        context,
        icon: Icons.lock_clock_rounded,
        title: context.tr('ফোন লক থাকলেও কাজ করুক', 'Keep working while locked'),
        body: context.tr(
          'অ্যাপ বন্ধ বা ফোন লক থাকলেও যেন লোকেশন দেখা যায়, পরের স্ক্রিনে "সবসময় অনুমতি দিন" (Allow all the time) বেছে নিন।',
          'So your location is still checked when the app is closed or the phone is locked, choose "Allow all the time" on the next screen.',
        ),
        action: context.tr('ঠিক আছে', 'OK'),
        onAction: () => Permission.locationAlways.request(),
      );
    }

    // Xiaomi / Redmi / POCO stop background apps unless Autostart is on.
    if (!await Storage.flag('asked_autostart') && await TripService.isXiaomi()) {
      await Storage.setFlag('asked_autostart');
      if (!mounted) return false;
      await showInfoSheet(
        context,
        icon: Icons.rocket_launch_rounded,
        title: context.tr('Autostart চালু করুন', 'Turn on Autostart'),
        body: context.tr(
          'আপনার Xiaomi/Redmi ফোন ব্যাকগ্রাউন্ডে অ্যাপ বন্ধ করে দিতে পারে। পরের স্ক্রিনে Pouchai-এর Autostart চালু করুন।',
          'Your Xiaomi/Redmi phone may stop apps in the background. Turn on Autostart for Pouchai on the next screen.',
        ),
        action: context.tr('চালু করুন', 'Turn on'),
        onAction: TripService.openAutostart,
      );
    }
    return true;
  }

  Future<void> _start() async {
    final d = _dest;
    if (d == null || _starting) return;
    final lang = context.settings.lang;
    setState(() => _starting = true);
    try {
      if (!await _ensurePermissions()) return;
      await Storage.setRadius(_radius);
      await Storage.addRecent(d);
      await TripService.start(d, _radius, lang: lang);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final pal = context.pal;
    return Scaffold(
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.fromLTRB(20, pad.top + 20, 20, 130),
            children: [
              _header(),
              const SizedBox(height: 22),
              _heroCard(),
              const SizedBox(height: 26),
              SectionTitle(context.tr('কোথায় নামবেন?', 'Where are you getting off?')),
              const SizedBox(height: 10),
              _destinationCard(),
              const SizedBox(height: 26),
              SectionTitle(context.tr('কত আগে জাগাবো?', 'How early should we wake you?')),
              const SizedBox(height: 4),
              Text(
                  _dest?.isArea == true
                      ? context.tr('এলাকার ভেতরে ঢুকলে বা এই দূরত্বে এলেই অ্যালার্ম বাজবে',
                          'The alarm rings when you enter the area or get this close to it')
                      : context.tr('গন্তব্যের এই দূরত্বে পৌঁছালেই অ্যালার্ম বাজবে',
                          'The alarm rings when you are this close to your stop'),
                  style: TextStyle(color: pal.muted, fontSize: 13)),
              const SizedBox(height: 12),
              _radiusPicker(),
              if (_recents.isNotEmpty) ...[
                const SizedBox(height: 26),
                SectionTitle(context.tr('সাম্প্রতিক গন্তব্য', 'Recent destinations')),
                const SizedBox(height: 10),
                ..._recents.map(_recentTile),
              ],
              const SizedBox(height: 26),
              _howItWorks(),
            ],
          ),
          // keep scrolled content from showing under the status bar
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: IgnorePointer(
              child: Container(height: pad.top + 8, color: pal.bg),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Container(height: pad.bottom + 96, color: pal.bg),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: pad.bottom + 18,
            child: PrimaryButton(
              label: _dest == null
                  ? context.tr('আগে গন্তব্য বেছে নিন', 'Choose a destination')
                  : context.tr('যাত্রা শুরু করুন', 'Start trip'),
              icon: Icons.directions_bus_rounded,
              loading: _starting,
              onTap: _dest == null ? _pick : _start,
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    final s = context.settings;
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.asset('assets/icon/icon.png', width: 44, height: 44),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Pouchai', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
              Text(context.tr('পৌঁছাই — গন্তব্য অ্যালার্ম', 'Destination alarm'),
                  style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
            ],
          ),
        ),
        ToggleChip(
          icon: Icons.translate_rounded,
          label: s.isEn ? 'EN' : 'বাং',
          tooltip: context.tr('ভাষা বদলান', 'Change language'),
          onTap: s.toggleLang,
        ),
        const SizedBox(width: 8),
        ToggleChip(
          icon: context.isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
          tooltip: context.tr('থিম বদলান', 'Change theme'),
          onTap: () => s.toggleTheme(Theme.of(context).brightness),
        ),
      ],
    );
  }

  Widget _heroCard() => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: AppColors.violet,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(context.tr('😴  নিশ্চিন্ত যাত্রা', '😴  Worry-free ride'),
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(height: 12),
                  Text(context.tr('ঘুমিয়ে পড়ুন,\nআমরা জাগিয়ে দেব', 'Fall asleep,\nwe\'ll wake you up'),
                      style: const TextStyle(color: Colors.white, fontSize: 22, height: 1.3, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(context.tr('স্টপ মিস করার দিন শেষ', 'Never miss your stop again'),
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 13)),
                ],
              ),
            ),
            const Text('🚌', style: TextStyle(fontSize: 64)),
          ],
        ),
      );

  Widget _destinationCard() {
    final d = _dest;
    final pal = context.pal;
    return GestureDetector(
      onTap: _pick,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        decoration: BoxDecoration(
          color: pal.card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: d == null ? pal.line : AppColors.violet.withValues(alpha: 0.5), width: 1.4),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            if (d != null)
              SizedBox(
                height: 140,
                child: IgnorePointer(
                  child: FlutterMap(
                    key: ValueKey('${identityHashCode(d)},$_radius,${context.isDark}'),
                    options: MapOptions(
                      initialCenter: LatLng(d.lat, d.lng),
                      initialZoom: 13.2 - math.log(_radius / 1000) / math.ln2,
                      initialCameraFit: CameraFit.coordinates(
                        coordinates: d.effectiveZone.boundsPoints(extra: d.isArea ? 0 : _radius),
                        padding: const EdgeInsets.all(18),
                      ),
                      interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
                    ),
                    children: [
                      mapTiles(context, dark: context.isDark),
                      ...zoneLayers(d.effectiveZone, wakeRadius: _radius),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: AppColors.violet.withValues(alpha: context.isDark ? 0.22 : 0.1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(d == null ? Icons.search_rounded : zoneIcon(d.zone), color: AppColors.violet),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d?.name ?? context.tr('গন্তব্য খুঁজুন বা ম্যাপে বেছে নিন', 'Search or pick on the map'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                        const SizedBox(height: 3),
                        Text(d?.address ?? context.tr('যেমন: কুমিল্লা, ফেনী, চট্টগ্রাম…', 'e.g. Cumilla, Feni, Chattogram…'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: pal.muted, fontSize: 13)),
                      ],
                    ),
                  ),
                  Icon(d == null ? Icons.chevron_right_rounded : Icons.edit_rounded, color: pal.muted),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _radiusPicker() {
    final pal = context.pal;
    final en = context.isEn;
    return Row(
      children: _radii.map((r) {
        final sel = r == _radius;
        final label = r >= 1000 ? '${(r / 1000).round()}' : '${r.round()}';
        final unit = r >= 1000 ? (en ? 'km' : 'কিমি') : (en ? 'm' : 'মিটার');
        return Expanded(
          child: GestureDetector(
            onTap: () => setState(() => _radius = r),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: sel ? AppColors.violet : pal.card,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: sel ? Colors.transparent : pal.line),
              ),
              child: Column(
                children: [
                  Text(label,
                      style: TextStyle(color: sel ? Colors.white : pal.ink, fontWeight: FontWeight.w800, fontSize: 18)),
                  Text(unit,
                      style: TextStyle(color: sel ? Colors.white.withValues(alpha: 0.85) : pal.muted, fontSize: 11.5)),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  void _removeRecent(Place p) {
    final index = _recents.indexOf(p);
    Storage.removeRecent(p);
    setState(() => _recents.remove(p));
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(context.tr('"${p.name}" মুছে ফেলা হয়েছে', '"${p.name}" removed')),
      duration: const Duration(seconds: 4),
      // float above the "Start trip" button
      margin: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.paddingOf(context).bottom + 92),
      action: SnackBarAction(
        label: context.tr('ফিরিয়ে আনুন', 'Undo'),
        textColor: AppColors.pink,
        onPressed: () {
          Storage.restoreRecent(p, index);
          if (mounted) setState(() => _recents.insert(index.clamp(0, _recents.length), p));
        },
      ),
    ));
  }

  Widget _recentTile(Place p) {
    final pal = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Dismissible(
        key: ValueKey('${p.lat},${p.lng}'),
        direction: DismissDirection.endToStart,
        onDismissed: (_) => _removeRecent(p),
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: context.isDark ? 0.2 : 0.08),
              borderRadius: BorderRadius.circular(18)),
          child: Icon(Icons.delete_outline_rounded, color: Colors.red.shade400),
        ),
        child: Material(
          color: pal.card,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() => _dest = p),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(p.isArea ? zoneIcon(p.zone) : Icons.history_rounded, color: pal.muted, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(p.address,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: pal.muted, fontSize: 12)),
                      ],
                    ),
                  ),
                  if (_dest != null && _dest!.sameSpot(p)) const Icon(Icons.check_circle_rounded, color: AppColors.violet),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _howItWorks() {
    final pal = context.pal;
    Widget step(String emoji, String t, String s) => Expanded(
          child: Column(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: pal.card, borderRadius: BorderRadius.circular(18)),
                child: Text(emoji, style: const TextStyle(fontSize: 24)),
              ),
              const SizedBox(height: 8),
              Text(t, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 2),
              Text(s, textAlign: TextAlign.center, style: TextStyle(color: pal.muted, fontSize: 11.5)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.violet.withValues(alpha: context.isDark ? 0.12 : 0.06),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          step('📍', context.tr('গন্তব্য দিন', 'Set your stop'), context.tr('ম্যাপে বা সার্চে', 'Map or search')),
          step('😴', context.tr('ঘুমিয়ে পড়ুন', 'Fall asleep'),
              context.tr('অ্যাপ বন্ধ থাকলেও চলবে', 'Works even if the app is closed')),
          step('⏰', context.tr('জেগে উঠুন', 'Wake up'), context.tr('কাছে এলেই ভাইব্রেট', 'Vibrates when you\'re close')),
        ],
      ),
    );
  }
}
