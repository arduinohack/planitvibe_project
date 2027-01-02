import 'dart:js_interop';

import 'package:flutter/material.dart';

import 'theme_brightness.dart';

@JS('window.matchMedia')
external _MediaQueryList _matchMedia(String query);

@JS('document')
external _Document get _document;

extension type _MediaQueryList(JSObject _) implements JSObject {
  external bool get matches;
  external void addEventListener(String type, JSFunction listener);
}

extension type _Document(JSObject _) implements JSObject {
  external _Element get documentElement;
  external _Element? get body;
  external _Element? querySelector(String selectors);
}

extension type _Element(JSObject _) implements JSObject {
  external _CssStyleDeclaration get style;
  external void setAttribute(String name, String value);
}

extension type _CssStyleDeclaration(JSObject _) implements JSObject {
  external void setProperty(String property, String value);
}

final List<void Function()> _browserThemeListeners = <void Function()>[];
var _listening = false;

/// The browser preference. A missing or failed query is light, not dark.
Brightness? browserPreferredBrightness() {
  try {
    final dark = _matchMedia('(prefers-color-scheme: dark)').matches;
    return dark ? Brightness.dark : Brightness.light;
  } catch (_) {
    return Brightness.light;
  }
}

void listenToBrowserTheme(void Function() onChange) {
  _browserThemeListeners.add(onChange);
  if (_listening) return;
  _listening = true;
  try {
    final query = _matchMedia('(prefers-color-scheme: dark)');
    query.addEventListener(
      'change',
      ((JSAny? _) {
        for (final listener in List<void Function()>.of(
          _browserThemeListeners,
        )) {
          listener();
        }
      }).toJS,
    );
  } catch (_) {
    _listening = false;
  }
}

/// Keep the HTML page background and color-scheme on the resolved theme.
void applyPageTheme({
  required ThemeMode mode,
  required Brightness brightness,
}) {
  final dark = brightness == Brightness.dark;
  final background = pageBackgroundFor(brightness);
  final scheme = pageColorSchemeFor(mode);
  final resolved = dark ? 'dark' : 'light';
  try {
    final root = _document.documentElement;
    root.setAttribute('data-theme', resolved);
    root.style.setProperty('color-scheme', scheme);
    root.style.setProperty('background-color', background);
    final body = _document.body;
    body?.style.setProperty('background-color', background);
    final meta = _document.querySelector('meta[name="color-scheme"]');
    meta?.setAttribute('content', scheme);
  } catch (_) {
    // The Flutter theme still follows the resolved brightness.
  }
}
