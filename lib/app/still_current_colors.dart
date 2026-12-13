import 'package:flutter/material.dart';

ColorScheme stillCurrentColors(
  Brightness brightness, {
  required bool highContrast,
}) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xff20564f),
    brightness: brightness,
    contrastLevel: highContrast ? 1 : 0,
  );
  if (highContrast) return scheme;
  return scheme.copyWith(
    primary: Color(dark ? 0xffa4d5c6 : 0xff20564f),
    onPrimary: Color(dark ? 0xff102f28 : 0xfff6fff8),
    primaryContainer: Color(dark ? 0xff244e45 : 0xffc7e4d7),
    onPrimaryContainer: Color(dark ? 0xffdbf8ed : 0xff142f2d),
    secondary: Color(dark ? 0xffadcdbd : 0xff46615d),
    onSecondary: Color(dark ? 0xff152e28 : 0xfff3fff8),
    secondaryContainer: Color(dark ? 0xff294c43 : 0xffd0e3d8),
    onSecondaryContainer: Color(dark ? 0xffe2f5eb : 0xff142f2d),
    tertiary: Color(dark ? 0xffffc2ab : 0xff873f29),
    onTertiary: Color(dark ? 0xff452419 : 0xffffffff),
    tertiaryContainer: Color(dark ? 0xff693925 : 0xffffc2ab),
    onTertiaryContainer: Color(dark ? 0xffffe8df : 0xff452419),
    surface: Color(dark ? 0xff142b29 : 0xffdde5de),
    surfaceContainerLowest: Color(dark ? 0xff0f2321 : 0xfffbfff8),
    surfaceContainerLow: Color(dark ? 0xff1a3430 : 0xfff4f7f1),
    surfaceContainer: Color(dark ? 0xff203d37 : 0xffe7eee5),
    surfaceContainerHigh: Color(dark ? 0xff29463e : 0xffd8e6dc),
    surfaceContainerHighest: Color(dark ? 0xff34534a : 0xffccddd3),
    onSurface: Color(dark ? 0xffe8f4ed : 0xff142f2d),
    onSurfaceVariant: Color(dark ? 0xffbbd3c8 : 0xff46615d),
    outline: Color(dark ? 0xff91b1a3 : 0xff637c70),
    outlineVariant: Color(dark ? 0xff48695e : 0xffadbfb5),
    error: Color(dark ? 0xffffb9a8 : 0xff8c3428),
    onError: Color(dark ? 0xff4c2119 : 0xffffffff),
    errorContainer: Color(dark ? 0xff62372a : 0xfff8e3d8),
    onErrorContainer: Color(dark ? 0xffffdfd5 : 0xff6c2a22),
  );
}
