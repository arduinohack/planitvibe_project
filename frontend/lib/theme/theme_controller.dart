import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'browser_theme.dart';
import 'theme_brightness.dart';

const themeModePreferenceKey = 'theme_mode';

/// Stored names are system, light, and dark. Anything else is system.
ThemeMode themeModeFromStored(String? stored) {
  switch ((stored ?? '').trim().toLowerCase()) {
    case 'light':
      return ThemeMode.light;
    case 'dark':
      return ThemeMode.dark;
    default:
      return ThemeMode.system;
  }
}

String themeModeToStored(ThemeMode mode) {
  switch (mode) {
    case ThemeMode.light:
      return 'light';
    case ThemeMode.dark:
      return 'dark';
    case ThemeMode.system:
      return 'system';
  }
}

/// Device theme choice. Default is system. The choice is remembered locally.
class ThemeController extends ChangeNotifier with WidgetsBindingObserver {
  ThemeMode _mode = ThemeMode.system;
  var _attached = false;

  ThemeMode get mode => _mode;

  Brightness get resolvedBrightness => resolveThemeBrightness(
    mode: _mode,
    platformBrightness:
        WidgetsBinding.instance.platformDispatcher.platformBrightness,
    browserBrightness: browserPreferredBrightness(),
  );

  /// Web System becomes light or dark from prefers-color-scheme. Mobile
  /// System stays ThemeMode.system so the device setting still applies.
  ThemeMode get materialThemeMode => themeModeForMaterial(
    mode: _mode,
    web: kIsWeb,
    resolved: resolvedBrightness,
  );

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _mode = themeModeFromStored(prefs.getString(themeModePreferenceKey));
    _attach();
    _syncPage();
    notifyListeners();
  }

  Future<void> setMode(ThemeMode mode) async {
    if (_mode == mode) return;
    _mode = mode;
    _attach();
    _syncPage();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(themeModePreferenceKey, themeModeToStored(mode));
  }

  void _attach() {
    if (_attached) return;
    _attached = true;
    WidgetsBinding.instance.addObserver(this);
    listenToBrowserTheme(_onBrowserTheme);
  }

  void _onBrowserTheme() {
    _syncPage();
    notifyListeners();
  }

  void _syncPage() {
    applyPageTheme(mode: _mode, brightness: resolvedBrightness);
  }

  @override
  void didChangePlatformBrightness() {
    _syncPage();
    notifyListeners();
  }
}
