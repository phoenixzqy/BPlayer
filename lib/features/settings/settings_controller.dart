import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/preferences.dart';

class SettingsController extends ChangeNotifier {
  SettingsController({this.store});
  final PreferencesStore? store;
  Locale _locale = const Locale('en');
  Locale get locale => _locale;
  bool _saving = false;
  bool _closed = false;
  Completer<void>? _saveDone;
  bool get saving => _saving;
  AppearancePreferences _appearance = const AppearancePreferences();
  AppPalette get palette => _appearance.palette;
  AppBrightness get brightness => _appearance.brightness;
  ThemeMode get themeMode => switch (brightness) {
    AppBrightness.system => ThemeMode.system,
    AppBrightness.light => ThemeMode.light,
    AppBrightness.dark => ThemeMode.dark,
  };

  Future<void> load() async {
    final code = await store?.readLanguage();
    _locale = Locale(code == 'zh' ? 'zh' : 'en');
    final preferences = store;
    if (preferences is AppearancePreferencesStore) {
      _appearance = await (preferences as AppearancePreferencesStore)
          .readAppearance();
    }
    notifyListeners();
  }

  Future<void> setAppearance({
    AppPalette? palette,
    AppBrightness? brightness,
  }) async {
    if (_closed) {
      throw const AppFailure.localized(MessageKey.settingsSaveFailed);
    }
    if (_saving) return;
    final next = AppearancePreferences(
      palette: palette ?? _appearance.palette,
      brightness: brightness ?? _appearance.brightness,
    );
    if (next.palette == _appearance.palette &&
        next.brightness == _appearance.brightness) {
      return;
    }
    _saving = true;
    _saveDone = Completer<void>();
    notifyListeners();
    try {
      final preferences = store;
      if (preferences is AppearancePreferencesStore) {
        await (preferences as AppearancePreferencesStore).writeAppearance(next);
      } else if (preferences != null) {
        throw const AppFailure.localized(MessageKey.settingsSaveFailed);
      }
      _appearance = next;
    } catch (_) {
      throw const AppFailure.localized(MessageKey.settingsSaveFailed);
    } finally {
      _saving = false;
      _saveDone!.complete();
      if (!_closed) notifyListeners();
    }
  }

  Future<void> setLanguage(String code) async {
    if (_closed) {
      throw const AppFailure.localized(MessageKey.settingsSaveFailed);
    }
    if (_saving || code == _locale.languageCode) return;
    if (code != 'en' && code != 'zh') throw ArgumentError.value(code);
    _saving = true;
    _saveDone = Completer<void>();
    notifyListeners();
    try {
      await store?.writeLanguage(code);
      _locale = Locale(code);
    } catch (_) {
      throw const AppFailure.localized(MessageKey.settingsSaveFailed);
    } finally {
      _saving = false;
      _saveDone!.complete();
      if (!_closed) notifyListeners();
    }
  }

  Future<void> finishSaving() async {
    _closed = true;
    if (_saving) await _saveDone!.future;
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
