import 'package:flutter/material.dart';

/// Teal from the PlanItVibe mark. One seed builds the light and dark schemes.
const planItVibeSeed = Color(0xFF0D7377);

ThemeData planItVibeTheme({Brightness brightness = Brightness.light}) {
  final scheme = ColorScheme.fromSeed(
    seedColor: planItVibeSeed,
    brightness: brightness,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    textTheme: const TextTheme(
      titleLarge: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      titleMedium: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(fontSize: 16),
      bodyMedium: TextStyle(fontSize: 14),
      labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.primary,
        side: BorderSide(color: scheme.outline),
      ),
    ),
    inputDecorationTheme: _inputDecoration(scheme),
  );
}

InputDecorationTheme _inputDecoration(ColorScheme scheme) {
  const radius = BorderRadius.all(Radius.circular(8));
  OutlineInputBorder outline(Color color, {double width = 1}) {
    return OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: color, width: width),
    );
  }

  final label = WidgetStateTextStyle.resolveWith((states) {
    const style = TextStyle(fontSize: 16);
    if (states.contains(WidgetState.disabled)) {
      return style.copyWith(color: scheme.onSurface.withValues(alpha: 0.38));
    }
    if (states.contains(WidgetState.focused)) {
      return style.copyWith(color: scheme.primary);
    }
    return style.copyWith(color: scheme.onSurfaceVariant);
  });

  return InputDecorationTheme(
    filled: true,
    fillColor: WidgetStateColor.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return scheme.surfaceContainerHighest;
      }
      return scheme.surface;
    }),
    labelStyle: label,
    floatingLabelStyle: label,
    hintStyle: WidgetStateTextStyle.resolveWith((states) {
      const style = TextStyle(fontSize: 14);
      if (states.contains(WidgetState.disabled)) {
        return style.copyWith(color: scheme.onSurface.withValues(alpha: 0.38));
      }
      return style.copyWith(color: scheme.onSurfaceVariant);
    }),
    border: outline(scheme.outline),
    enabledBorder: outline(scheme.outline),
    focusedBorder: outline(scheme.primary, width: 2),
    disabledBorder: outline(scheme.outlineVariant),
    errorBorder: outline(scheme.error),
    focusedErrorBorder: outline(scheme.error, width: 2),
  );
}
