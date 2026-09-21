import 'package:flutter/material.dart';
import '../core/preferences.dart';

/// Independently styled, color-inspired themes; no provider logos or affiliation.
ThemeData playerTheme(
  AppPalette palette,
  Brightness brightness, {
  bool highContrast = false,
}) {
  final bilibili = palette == AppPalette.bilibili;
  final blue = ColorScheme.fromSeed(
    seedColor: const Color(0xff00a1d6),
    brightness: brightness,
    contrastLevel: highContrast ? 1 : 0,
  );
  final scheme = ColorScheme.fromSeed(
    seedColor: Color(bilibili ? 0xfffb7299 : 0xff1ed760),
    secondary: bilibili ? blue.primary : null,
    onSecondary: bilibili ? blue.onPrimary : null,
    secondaryContainer: bilibili ? blue.primaryContainer : null,
    onSecondaryContainer: bilibili ? blue.onPrimaryContainer : null,
    brightness: brightness,
    contrastLevel: highContrast ? 1 : 0,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    visualDensity: VisualDensity.standard,
    iconButtonTheme: const IconButtonThemeData(
      style: ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(48, 48))),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
    ),
  );
}
