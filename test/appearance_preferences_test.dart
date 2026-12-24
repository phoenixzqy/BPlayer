import 'dart:io';
import 'dart:math' as math;
import 'package:bplayer/app/player_theme.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/preferences.dart';
import 'package:bplayer/features/settings/settings_controller.dart';
import 'package:bplayer/infrastructure/persistence/file_preferences.dart';
import 'package:bplayer/shared/widgets/player_surfaces.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FailingAppearance
    implements PreferencesStore, AppearancePreferencesStore {
  @override
  Future<String?> readLanguage() async => null;
  @override
  Future<void> writeLanguage(String languageCode) async {}
  @override
  Future<AppearancePreferences> readAppearance() async =>
      const AppearancePreferences();
  @override
  Future<void> writeAppearance(AppearancePreferences appearance) async =>
      throw const FileSystemException('fixture');
}

void main() {
  testWidgets(
    'shared surface has explicit boundaries and no high contrast shadow',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: playerTheme(Brightness.dark, highContrast: true),
          home: const MediaQuery(
            data: MediaQueryData(highContrast: true),
            child: SoftSurface(child: Text('Layer')),
          ),
        ),
      );
      final surface = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(SoftSurface),
              matching: find.byType(Container),
            )
            .first,
      );
      final decoration = surface.decoration! as BoxDecoration;
      expect(decoration.border, isNotNull);
      expect(decoration.boxShadow, isNull);
      expect(tester.takeException(), isNull);
    },
  );
  test(
    'appearance persists separately without migrating legacy language',
    () async {
      final directory = Directory(
        '.scratch/appearance-${DateTime.now().microsecondsSinceEpoch}',
      );
      await directory.create(recursive: true);
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/language.preference');
      await file.writeAsString('zh');
      final appearance = File('${file.path}.appearance');
      await appearance.writeAsString(
        '{"palette":"bilibili","brightness":"dark"}',
      );
      final settings = SettingsController(store: FilePreferences(file));
      await settings.load();
      expect(settings.locale.languageCode, 'zh');
      expect(settings.themeMode, ThemeMode.dark);
      expect(settings.mediaLayout, MediaLayout.gallery);
      await settings.setMediaLayout(MediaLayout.wideList);
      expect(settings.themeMode, ThemeMode.dark);
      await settings.setBrightness(AppBrightness.light);
      expect(
        await appearance.readAsString(),
        '{"brightness":"light","mediaLayout":"wideList"}',
      );
      expect(await file.readAsString(), 'zh');
      final restarted = SettingsController(store: FilePreferences(file));
      await restarted.load();
      expect(restarted.themeMode, ThemeMode.light);
      expect(restarted.mediaLayout, MediaLayout.wideList);
      await restarted.setLanguage('en');
      final third = SettingsController(store: FilePreferences(file));
      await third.load();
      expect(third.locale.languageCode, 'en');
      expect(third.themeMode, ThemeMode.light);
      await third.setBrightness(AppBrightness.sunsetTide);
      await restarted.load();
      expect(restarted.brightness, AppBrightness.sunsetTide);
      expect(restarted.themeMode, ThemeMode.dark);
      expect(await File('${file.path}.appearance.new').exists(), isFalse);
      await File('${file.path}.appearance').writeAsString('invalid');
      await third.load();
      expect(third.themeMode, ThemeMode.system);
      expect(third.mediaLayout, MediaLayout.gallery);
      settings.dispose();
      restarted.dispose();
      third.dispose();
    },
  );

  test('failed appearance write preserves previous state', () async {
    final settings = SettingsController(store: _FailingAppearance());
    await expectLater(
      settings.setBrightness(AppBrightness.dark),
      throwsA(isA<AppFailure>()),
    );
    expect(settings.themeMode, ThemeMode.system);
    await expectLater(
      settings.setMediaLayout(MediaLayout.wideList),
      throwsA(isA<AppFailure>()),
    );
    expect(settings.mediaLayout, MediaLayout.gallery);
    expect(settings.saving, isFalse);
    settings.dispose();
  });

  test('all theme content pairs meet WCAG normal-text contrast', () {
    for (final highContrast in [false, true]) {
      for (final theme in [
        for (final brightness in Brightness.values)
          playerTheme(brightness, highContrast: highContrast),
        if (!highContrast) sunsetTideTheme,
      ]) {
        final colors = theme.colorScheme;
        for (final pair in [
          (colors.primary, colors.onPrimary),
          (colors.primaryContainer, colors.onPrimaryContainer),
          (colors.secondary, colors.onSecondary),
          (colors.secondaryContainer, colors.onSecondaryContainer),
          (colors.surface, colors.onSurface),
          (colors.surfaceContainerHigh, colors.onSurface),
          (colors.surface, colors.onSurfaceVariant),
          (colors.error, colors.onError),
          (colors.errorContainer, colors.onErrorContainer),
          (colors.tertiaryContainer, colors.onTertiaryContainer),
          (colors.surfaceContainerLow, colors.onSurfaceVariant),
        ]) {
          final a = pair.$1.computeLuminance();
          final b = pair.$2.computeLuminance();
          expect(
            (math.max(a, b) + .05) / (math.min(a, b) + .05),
            greaterThanOrEqualTo(4.5),
            reason: '${theme.brightness} highContrast=$highContrast $pair',
          );
        }
      }
    }
  });
}
