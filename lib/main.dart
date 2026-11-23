import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models/place.dart';
import 'screens/active_trip_screen.dart';
import 'screens/setup_screen.dart';
import 'services/trip_service.dart';
import 'settings.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final settings = AppSettings();
  await settings.load();
  runApp(SettingsScope(settings: settings, child: const PouchaiApp()));
}

class PouchaiApp extends StatelessWidget {
  const PouchaiApp({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.settings;
    return MaterialApp(
      title: 'Pouchai',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: s.themeMode,
      themeAnimationDuration: const Duration(milliseconds: 350),
      locale: Locale(s.lang),
      home: const RootScreen(),
    );
  }
}

/// Shows the setup screen, or the live trip screen while the service runs.
class RootScreen extends StatefulWidget {
  const RootScreen({super.key});
  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> with WidgetsBindingObserver {
  TripState _state = TripState.idle;
  StreamSubscription<TripState>? _sub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sub = TripService.updates.listen((s) => setState(() => _state = s));
    _refresh();
  }

  Future<void> _refresh() async {
    final s = await TripService.state();
    if (mounted) setState(() => _state = s);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _state.tracking;
    final lightBar = active || context.isDark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: lightBar ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        switchInCurve: Curves.easeOutCubic,
        transitionBuilder: (child, a) => FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(a),
            child: child,
          ),
        ),
        child: active
            ? ActiveTripScreen(key: const ValueKey('active'), state: _state)
            : const SetupScreen(key: ValueKey('setup')),
      ),
    );
  }
}
