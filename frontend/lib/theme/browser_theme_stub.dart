import 'package:flutter/material.dart';

/// Android, iOS, and tests use the platform brightness. There is no browser
/// preference to read.
Brightness? browserPreferredBrightness() => null;

void listenToBrowserTheme(void Function() onChange) {}

void applyPageTheme({
  required ThemeMode mode,
  required Brightness brightness,
}) {}
