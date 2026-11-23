import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App-wide theme + language, persisted.
class AppSettings extends ChangeNotifier {
  ThemeMode themeMode = ThemeMode.system;
  String lang = 'bn';

  bool get isEn => lang == 'en';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    themeMode = switch (p.getString('theme')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    lang = p.getString('lang') ?? 'bn';
  }

  /// Flip to the opposite of what is currently on screen.
  Future<void> toggleTheme(Brightness current) async {
    themeMode = current == Brightness.dark ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('theme', themeMode == ThemeMode.dark ? 'dark' : 'light');
  }

  Future<void> toggleLang() async {
    lang = isEn ? 'bn' : 'en';
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('lang', lang);
  }
}

class SettingsScope extends InheritedNotifier<AppSettings> {
  const SettingsScope({super.key, required AppSettings settings, required super.child}) : super(notifier: settings);

  static AppSettings of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsScope>()!.notifier!;
}

extension SettingsX on BuildContext {
  AppSettings get settings => SettingsScope.of(this);
  bool get isEn => SettingsScope.of(this).isEn;

  /// Pick the Bangla or English string for the current language.
  String tr(String bn, String en) => isEn ? en : bn;
}
