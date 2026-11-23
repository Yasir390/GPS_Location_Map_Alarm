import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/place.dart';
import '../models/zone.dart';
import '../services/geo_service.dart';
import '../services/trip_service.dart';
import '../settings.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/zone_layers.dart';

enum PickMode { pin, area, rect, circle }

/// Full-screen map. Pick a single stop (drag the map under the pin), or draw a wake-up
/// zone: a free shape of 3–6 corners, a rectangle, or a circle.
class PickPlaceScreen extends StatefulWidget {
  final Place? initial;
  const PickPlaceScreen({super.key, this.initial});
  @override
  State<PickPlaceScreen> createState() => _PickPlaceScreenState();
}

class _PickPlaceScreenState extends State<PickPlaceScreen> with SingleTickerProviderStateMixin {
  static const _dhaka = LatLng(23.8103, 90.4125);
  static const _circleSizes = [100.0, 200.0, 300.0, 500.0, 1000.0, 2000.0, 3000.0, 5000.0];

  final _map = MapController();
  final _search = TextEditingController();
  final _focus = FocusNode();
  late final _lift = AnimationController(vsync: this, duration: const Duration(milliseconds: 180));

  Timer? _debounce;
  Timer? _reverseDebounce;
  List<Place> _results = [];
  bool _searching = false;
  bool _mapReady = false;

  PickMode _mode = PickMode.pin;
  final List<LatLng> _pts = []; // area corners / rectangle corners / circle centre
  double _circleR = 500;

  Place? _selected; // name + address for the current pick
  bool _resolving = false;
  int _reverseSeq = 0;

  LatLng? _me;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    _selected = init;
    final z = init?.zone;
    if (z != null && z.isArea) {
      if (z.isCircle) {
        _mode = PickMode.circle;
        _pts.add(z.center);
        _circleR = z.circleRadius;
      } else if (zoneIcon(z) == Icons.crop_square_rounded) {
        _mode = PickMode.rect;
        _pts.addAll([z.points[0], z.points[2]]);
      } else {
        _mode = PickMode.area;
        _pts.addAll(z.points);
      }
    }
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _reverseDebounce?.cancel();
    _search.dispose();
    _focus.dispose();
    _lift.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ zone state

  /// The zone currently drawn, or null if it isn't complete yet.
  Zone? get _zone => switch (_mode) {
        PickMode.pin => null,
        PickMode.area => _pts.length >= 3 ? Zone.shape(untangle(_pts)) : null,
        PickMode.rect => _pts.length == 2 ? Zone.shape(rectangleFrom(_pts[0], _pts[1])) : null,
        PickMode.circle => _pts.isNotEmpty ? Zone.round(_pts.first, _circleR) : null,
      };

  bool get _ready => _mode == PickMode.pin ? (_selected != null && !_resolving) : (_zone != null && !_resolving && _selected != null);

  void _setMode(PickMode m) {
    if (m == _mode) return;
    setState(() {
      _mode = m;
      _pts.clear();
      _selected = null;
    });
    if (m == PickMode.pin && _mapReady) _resolveCenter(_map.camera.center);
  }

  void _onMapTap(TapPosition _, LatLng p) {
    _focus.unfocus();
    if (_mode == PickMode.pin) return;
    if (_mode == PickMode.area && _pts.length >= Zone.maxCorners) {
      _toast(context.tr('সর্বোচ্চ ৬টি কোণ দেওয়া যায়', 'You can add up to 6 corners'));
      return;
    }
    setState(() {
      switch (_mode) {
        case PickMode.area:
          _pts.add(p);
          final fixed = List<LatLng>.of(untangle(_pts)); // copy: untangle may return _pts itself
          _pts
            ..clear()
            ..addAll(fixed);
        case PickMode.rect:
          if (_pts.length >= 2) _pts.clear(); // start a new rectangle
          _pts.add(p);
        case PickMode.circle:
          _pts
            ..clear()
            ..add(p);
        case PickMode.pin:
          break;
      }
    });
    _afterShapeChange();
  }

  void _removeCorner(int i) {
    setState(() => _pts.removeAt(i));
    _afterShapeChange();
  }

  void _undo() {
    if (_pts.isEmpty) return;
    setState(() => _pts.removeLast());
    _afterShapeChange();
  }

  void _clear() {
    setState(() {
      _pts.clear();
      _selected = null;
    });
  }

  void _afterShapeChange() {
    final z = _zone;
    if (z == null) {
      setState(() => _selected = null);
      return;
    }
    _resolveCenter(z.center);
  }

  // ------------------------------------------------------------- my location

  Future<void> _locateMe({required bool userTap}) async {
    if (_locating) return;
    final perm = await Permission.locationWhenInUse.request();
    if (!mounted) return;
    if (!perm.isGranted) {
      if (userTap) {
        _toast(context.tr('লোকেশন পারমিশন দিন', 'Allow location access'),
            actionLabel: context.tr('সেটিংস', 'Settings'), onAction: openAppSettings);
      }
      return;
    }
    if (!await TripService.locationEnabled()) {
      if (mounted && userTap) {
        _toast(context.tr('ফোনের লোকেশন (GPS) বন্ধ আছে', 'Your phone\'s location (GPS) is off'),
            actionLabel: context.tr('চালু করুন', 'Turn on'), onAction: TripService.openLocationSettings);
      }
      return;
    }

    setState(() => _locating = true);
    // 1) cached fix → instant jump
    final last = await TripService.lastLocation();
    if (!mounted) return;
    if (last != null) {
      setState(() => _me = last);
      if (userTap || widget.initial == null) _goTo(last);
    }
    // 2) fresh GPS fix → correct the position
    final fresh = await TripService.currentLocation();
    if (!mounted) return;
    setState(() => _locating = false);
    if (fresh != null) {
      final moved = last == null || const Distance()(last, fresh) > 25;
      setState(() => _me = fresh);
      if (moved && (userTap || widget.initial == null)) _goTo(fresh);
    } else if (last == null && userTap) {
      _toast(context.tr('লোকেশন পাওয়া যায়নি। খোলা জায়গায় গিয়ে আবার চেষ্টা করুন।',
          'Couldn\'t get your location. Move near a window or outdoors and try again.'));
    }
  }

  void _goTo(LatLng p) {
    if (!_mapReady) return;
    _map.move(p, math.max(_map.camera.zoom, 15));
    if (_mode == PickMode.pin) _resolveCenter(p);
  }

  // ------------------------------------------------------------------ search

  void _onQuery(String q) {
    _debounce?.cancel();
    if (q.trim().length < 2) {
      setState(() {
        _results = [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    final lang = context.settings.lang;
    _debounce = Timer(const Duration(milliseconds: 650), () async {
      final c = _mapReady ? _map.camera.center : _dhaka;
      final r = await GeoService.search(q,
          nearLat: _me?.latitude ?? c.latitude, nearLng: _me?.longitude ?? c.longitude, lang: lang);
      if (!mounted || _search.text != q) return;
      setState(() {
        _results = r;
        _searching = false;
      });
    });
  }

  void _choose(Place p) {
    _focus.unfocus();
    setState(() {
      _results = [];
      _search.clear();
      if (_mode == PickMode.pin) _selected = p;
      if (_mode == PickMode.circle) {
        _pts
          ..clear()
          ..add(LatLng(p.lat, p.lng));
      }
    });
    if (_mapReady) _map.move(LatLng(p.lat, p.lng), 15);
    if (_mode == PickMode.circle) _afterShapeChange();
  }

  void _resolveCenter(LatLng c) {
    _reverseDebounce?.cancel();
    setState(() => _resolving = true);
    final seq = ++_reverseSeq;
    final lang = context.settings.lang;
    final fallbackName = _mode == PickMode.pin
        ? context.tr('ম্যাপে বেছে নেওয়া স্থান', 'Pinned location')
        : context.tr('আমার এলাকা', 'My area');
    _reverseDebounce = Timer(const Duration(milliseconds: 500), () async {
      final p = await GeoService.reverse(c.latitude, c.longitude, lang: lang);
      if (!mounted || seq != _reverseSeq) return;
      setState(() {
        _resolving = false;
        _selected = p ??
            Place(
              name: fallbackName,
              address: '${c.latitude.toStringAsFixed(5)}, ${c.longitude.toStringAsFixed(5)}',
              lat: c.latitude,
              lng: c.longitude,
            );
      });
    });
  }

  void _onMapEvent(MapEvent e) {
    if (_mode != PickMode.pin) return;
    if (e is MapEventMoveStart && e.source != MapEventSource.mapController) {
      _lift.forward();
      _focus.unfocus();
    }
    if (e is MapEventMoveEnd || e is MapEventFlingAnimationEnd || e is MapEventDoubleTapZoomEnd ||
        e is MapEventFlingAnimationNotStarted) {
      _lift.reverse();
      if (e.source != MapEventSource.mapController) _resolveCenter(e.camera.center);
    }
  }

  void _confirm() {
    final s = _selected;
    if (!_ready || s == null) return;
    if (_mode == PickMode.pin) {
      Navigator.pop(context, Place(name: s.name, address: s.address, lat: s.lat, lng: s.lng));
      return;
    }
    final z = _zone!;
    final c = z.center;
    Navigator.pop(context, Place(name: s.name, address: s.address, lat: c.latitude, lng: c.longitude, zone: z));
  }

  void _toast(String msg, {String? actionLabel, Future<dynamic> Function()? onAction}) {
    final m = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: Text(msg),
      margin: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.paddingOf(context).bottom + 300),
      action: actionLabel == null ? null : SnackBarAction(label: actionLabel, textColor: AppColors.pink, onPressed: () => onAction?.call()),
    ));
  }

  // ------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final pal = context.pal;
    final init = widget.initial;
    final showResults = _focus.hasFocus && (_results.isNotEmpty || _searching);
    final zone = _zone;
    final initZone = init?.zone;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: init != null ? LatLng(init.lat, init.lng) : _dhaka,
              initialZoom: init != null ? 15 : 12,
              initialCameraFit: initZone != null && initZone.isArea
                  ? CameraFit.coordinates(coordinates: initZone.boundsPoints(), padding: const EdgeInsets.fromLTRB(40, 140, 40, 340))
                  : null,
              onMapReady: () {
                _mapReady = true;
                _locateMe(userTap: false);
              },
              onMapEvent: _onMapEvent,
              onTap: _onMapTap,
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            ),
            children: [
              mapTiles(context, dark: context.isDark),
              if (zone != null) ...zoneLayers(zone, showPin: false),
              // first two corners of an unfinished area: show the line so far
              if (_mode == PickMode.area && _pts.length == 2)
                PolylineLayer(polylines: [Polyline(points: _pts, color: AppColors.violet, strokeWidth: 3)]),
              if (_me != null) MarkerLayer(markers: [Marker(point: _me!, width: 50, height: 50, child: const MeDot())]),
              if (_mode != PickMode.pin) MarkerLayer(markers: _cornerMarkers()),
              MapAttribution(dark: context.isDark),
            ],
          ),

          if (_mode == PickMode.pin) ...[
            // centre pin — lifts while dragging
            IgnorePointer(
              child: Center(
                child: AnimatedBuilder(
                  animation: _lift,
                  builder: (_, child) => Transform.translate(offset: Offset(0, -28 - 14 * _lift.value), child: child),
                  child: const DestPin(size: 56),
                ),
              ),
            ),
            IgnorePointer(
              child: Center(
                child: Container(
                  width: 8,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.25),
                    borderRadius: const BorderRadius.all(Radius.elliptical(8, 4)),
                  ),
                ),
              ),
            ),
          ],

          // top: back + search
          Positioned(
            top: pad.top + 12,
            left: 16,
            right: 16,
            child: Column(
              children: [
                Row(
                  children: [
                    _roundBtn(Icons.arrow_back_rounded, () => Navigator.pop(context)),
                    const SizedBox(width: 10),
                    Expanded(child: _searchField(pal)),
                  ],
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  child: showResults ? _resultsList(pal) : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),

          // bottom: my-location button sits on top of the sheet, so they can never overlap
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 16, bottom: 12),
                  child: _roundBtn(
                    Icons.my_location_rounded,
                    () => _locateMe(userTap: true),
                    busy: _locating,
                    tooltip: context.tr('আমার লোকেশন', 'My location'),
                  ),
                ),
                _sheet(pal, pad),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Marker> _cornerMarkers() {
    if (_mode == PickMode.circle) {
      return [
        if (_pts.isNotEmpty)
          Marker(point: _pts.first, width: 22, height: 22, child: _dot(null)),
      ];
    }
    return [
      for (var i = 0; i < _pts.length; i++)
        Marker(
          point: _pts[i],
          width: 34,
          height: 34,
          child: GestureDetector(onTap: () => _removeCorner(i), child: _dot(i + 1)),
        ),
    ];
  }

  Widget _dot(int? n) => Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.violet, width: 3),
        ),
        child: n == null
            ? null
            : Text('$n', style: const TextStyle(color: AppColors.violet, fontWeight: FontWeight.w800, fontSize: 13)),
      );

  Widget _searchField(Pal pal) => Container(
        height: 52,
        decoration: _cardDeco(),
        child: TextField(
          controller: _search,
          focusNode: _focus,
          onChanged: _onQuery,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: context.tr('স্টপ/এলাকা খুঁজুন…', 'Search a stop or area…'),
            hintStyle: TextStyle(color: pal.muted),
            prefixIcon: const Icon(Icons.search_rounded, color: AppColors.violet),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      _search.clear();
                      _onQuery('');
                    }),
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 15),
          ),
        ),
      );

  Widget _resultsList(Pal pal) => Container(
        margin: const EdgeInsets.only(top: 8),
        constraints: const BoxConstraints(maxHeight: 360),
        decoration: _cardDeco(),
        child: _searching && _results.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
              )
            : ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 6),
                shrinkWrap: true,
                itemCount: _results.length,
                separatorBuilder: (_, _) => Divider(height: 1, indent: 56, color: pal.line),
                itemBuilder: (_, i) {
                  final p = _results[i];
                  return ListTile(
                    onTap: () => _choose(p),
                    leading: const CircleAvatar(
                      radius: 18,
                      backgroundColor: Color(0x146C4DFF),
                      child: Icon(Icons.place_rounded, color: AppColors.violet, size: 20),
                    ),
                    title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(p.address,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.muted)),
                  );
                },
              ),
      );

  Widget _sheet(Pal pal, EdgeInsets pad) {
    final hint = switch (_mode) {
      PickMode.pin => context.tr('ম্যাপ সরিয়ে পিন ঠিক করুন', 'Drag the map to place the pin'),
      PickMode.area => context.tr('ম্যাপে ট্যাপ করে ৩–৬টি কোণ দিন (${_pts.length}/৬)',
          'Tap the map to add 3–6 corners (${_pts.length}/6)'),
      PickMode.rect => context.tr('দুই বিপরীত কোণে ট্যাপ করুন (${_pts.length}/২)', 'Tap two opposite corners (${_pts.length}/2)'),
      PickMode.circle => _pts.isEmpty
          ? context.tr('বৃত্তের কেন্দ্রে ট্যাপ করুন', 'Tap the centre of the circle')
          : context.tr('বৃত্তের আকার বেছে নিন', 'Choose the circle size'),
    };

    return Container(
      padding: EdgeInsets.fromLTRB(20, 16, 20, pad.bottom + 16),
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: pal.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _modeSelector(pal),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(hint, style: TextStyle(color: pal.muted, fontSize: 12.5, fontWeight: FontWeight.w600)),
              ),
              if (_mode != PickMode.pin && _pts.isNotEmpty) ...[
                _smallAction(Icons.undo_rounded, context.tr('আগেরটা', 'Undo'), _undo),
                const SizedBox(width: 6),
                _smallAction(Icons.delete_sweep_outlined, context.tr('মুছুন', 'Clear'), _clear),
              ],
            ],
          ),
          if (_mode == PickMode.circle && _pts.isNotEmpty) ...[
            const SizedBox(height: 10),
            _circleSizePicker(pal),
          ],
          const SizedBox(height: 12),
          _addressRow(pal),
          const SizedBox(height: 14),
          Opacity(
            opacity: _ready ? 1 : 0.5,
            child: PrimaryButton(
              label: _mode == PickMode.pin
                  ? context.tr('এখানে নামবো', 'Get off here')
                  : context.tr('এই এলাকা ব্যবহার করুন', 'Use this area'),
              icon: Icons.check_rounded,
              onTap: _ready ? _confirm : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeSelector(Pal pal) {
    Widget chip(PickMode m, IconData icon, String label) {
      final sel = _mode == m;
      return Expanded(
        child: GestureDetector(
          onTap: () => _setMode(m),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              color: sel ? AppColors.violet : pal.bg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: sel ? AppColors.violet : pal.line),
            ),
            child: Column(
              children: [
                Icon(icon, size: 20, color: sel ? Colors.white : AppColors.violet),
                const SizedBox(height: 3),
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: sel ? Colors.white : pal.ink)),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        chip(PickMode.pin, Icons.place_rounded, context.tr('পিন', 'Pin')),
        chip(PickMode.area, Icons.pentagon_outlined, context.tr('এলাকা', 'Area')),
        chip(PickMode.rect, Icons.crop_square_rounded, context.tr('চারকোনা', 'Rectangle')),
        chip(PickMode.circle, Icons.radio_button_unchecked_rounded, context.tr('বৃত্ত', 'Circle')),
      ],
    );
  }

  Widget _circleSizePicker(Pal pal) => SizedBox(
        height: 36,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: _circleSizes.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) {
            final r = _circleSizes[i];
            final sel = r == _circleR;
            return GestureDetector(
              onTap: () {
                setState(() => _circleR = r);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: sel ? AppColors.violet : pal.bg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: sel ? AppColors.violet : pal.line),
                ),
                child: Text(context.dist(r),
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: sel ? Colors.white : pal.ink)),
              ),
            );
          },
        ),
      );

  Widget _addressRow(Pal pal) {
    final icon = _mode == PickMode.pin ? Icons.flag_rounded : zoneIcon(_zone);
    final empty = _mode == PickMode.pin
        ? context.tr('একটি স্থান বেছে নিন', 'Choose a place')
        : context.tr('এলাকা আঁকা শেষ হয়নি', 'Area not finished yet');
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.violet.withValues(alpha: context.isDark ? 0.22 : 0.1),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: AppColors.violet),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            layoutBuilder: (current, previous) =>
                Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
            child: _resolving
                ? Align(
                    key: const ValueKey('l'),
                    alignment: Alignment.centerLeft,
                    child: Text(context.tr('ঠিকানা খোঁজা হচ্ছে…', 'Finding address…'), style: TextStyle(color: pal.muted)),
                  )
                : Column(
                    key: ValueKey('${_selected?.address}$_mode'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_selected?.name ?? empty,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      if (_selected != null)
                        Text(_selected!.address,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.muted, fontSize: 12.5)),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _smallAction(IconData icon, String label, VoidCallback onTap) => Material(
        color: context.pal.bg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: AppColors.violet),
                const SizedBox(width: 4),
                Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.pal.ink)),
              ],
            ),
          ),
        ),
      );

  BoxDecoration _cardDeco() => BoxDecoration(
        color: context.pal.card,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [BoxShadow(color: context.pal.shadow, blurRadius: 20, offset: const Offset(0, 6))],
      );

  Widget _roundBtn(IconData icon, VoidCallback onTap, {bool busy = false, String? tooltip}) => Container(
        width: 52,
        height: 52,
        decoration: _cardDeco(),
        child: busy
            ? const Padding(
                padding: EdgeInsets.all(15),
                child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.violet),
              )
            : IconButton(tooltip: tooltip, icon: Icon(icon, color: context.pal.ink), onPressed: onTap),
      );
}
