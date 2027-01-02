import 'package:flutter/material.dart';

/// Page colors used behind the Flutter view on web.
const planItVibeLightPageBackground = '#F6FAF9';
const planItVibeDarkPageBackground = '#101414';

/// Light, dark, or the platform preference. A missing browser preference
/// falls back to [platformBrightness]. System is never forced to dark.
Brightness resolveThemeBrightness({
  required ThemeMode mode,
  required Brightness platformBrightness,
  Brightness? browserBrightness,
}) {
  switch (mode) {
    case ThemeMode.light:
      return Brightness.light;
    case ThemeMode.dark:
      return Brightness.dark;
    case ThemeMode.system:
      return browserBrightness ?? platformBrightness;
  }
}

/// Web resolves System from the browser preference so a light browser stays
/// light. Android and iOS keep ThemeMode.system and follow the device.
ThemeMode themeModeForMaterial({
  required ThemeMode mode,
  required bool web,
  required Brightness resolved,
}) {
  if (!web || mode != ThemeMode.system) return mode;
  return resolved == Brightness.dark ? ThemeMode.dark : ThemeMode.light;
}

String pageBackgroundFor(Brightness brightness) {
  return brightness == Brightness.dark
      ? planItVibeDarkPageBackground
      : planItVibeLightPageBackground;
}

/// System leaves the document able to follow the browser. Light and Dark
/// lock the document to that scheme.
String pageColorSchemeFor(ThemeMode mode) {
  switch (mode) {
    case ThemeMode.light:
      return 'light';
    case ThemeMode.dark:
      return 'dark';
    case ThemeMode.system:
      return 'light dark';
  }
}
