import 'package:flutter/material.dart';
import '../core/preferences.dart';
import '../shared/widgets/player_surfaces.dart';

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
  final seeded = ColorScheme.fromSeed(
    seedColor: Color(bilibili ? 0xfffb7299 : 0xff1ed760),
    secondary: bilibili ? blue.primary : null,
    onSecondary: bilibili ? blue.onPrimary : null,
    secondaryContainer: bilibili ? blue.primaryContainer : null,
    onSecondaryContainer: bilibili ? blue.onPrimaryContainer : null,
    brightness: brightness,
    contrastLevel: highContrast ? 1 : 0,
  );
  final dark = brightness == Brightness.dark;
  final scheme = highContrast
      ? seeded
      : seeded.copyWith(
          surface: Color(dark ? 0xff151b26 : 0xfff1f4f8),
          surfaceContainerLowest: Color(dark ? 0xff10151e : 0xffffffff),
          surfaceContainerLow: Color(dark ? 0xff1c2431 : 0xfffafbfd),
          surfaceContainer: Color(dark ? 0xff232d3b : 0xffeaf0f6),
          surfaceContainerHigh: Color(dark ? 0xff2b3747 : 0xffe1e8f0),
          surfaceContainerHighest: Color(dark ? 0xff354254 : 0xffd9e2ec),
        );
  final base = ThemeData(brightness: brightness, colorScheme: scheme);
  final rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(PlayerStyle.radius),
    side: BorderSide(
      color: highContrast ? scheme.outline : scheme.outlineVariant,
    ),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    textTheme: base.textTheme.copyWith(
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -.5,
      ),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -.6,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        color: scheme.onSurface,
        fontWeight: FontWeight.w700,
      ),
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: highContrast ? 0 : 1,
      shape: rounded,
      margin: const EdgeInsets.symmetric(vertical: 6),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      indicatorColor: scheme.secondaryContainer,
      height: 76,
      labelTextStyle: WidgetStatePropertyAll(base.textTheme.labelSmall),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surface,
      indicatorColor: scheme.secondaryContainer,
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      selectedColor: scheme.onSecondaryContainer,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PlayerStyle.controlRadius),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        side: BorderSide(color: scheme.outline),
      ),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 7,
      inactiveTrackColor: scheme.surfaceContainerHighest,
    ),
    visualDensity: VisualDensity.standard,
    iconButtonTheme: const IconButtonThemeData(
      style: ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(48, 48))),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLow,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
    ),
  );
}
