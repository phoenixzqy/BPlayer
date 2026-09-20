import 'package:flutter/material.dart';
import '../../core/models.dart';
import '../../core/preferences.dart';

class SettingsController extends ChangeNotifier {
  SettingsController({this.store});
  final PreferencesStore? store;
  Locale _locale = const Locale('en');
  Locale get locale => _locale;
  bool _saving = false;
  bool get saving => _saving;

  Future<void> load() async {
    final code = await store?.readLanguage();
    _locale = Locale(code == 'zh' ? 'zh' : 'en');
    notifyListeners();
  }

  Future<void> setLanguage(String code) async {
    if (_saving || code == _locale.languageCode) return;
    if (code != 'en' && code != 'zh') throw ArgumentError.value(code);
    _saving = true;
    notifyListeners();
    try {
      await store?.writeLanguage(code);
      _locale = Locale(code);
    } catch (_) {
      throw const AppFailure.localized(MessageKey.settingsSaveFailed);
    } finally {
      _saving = false;
      notifyListeners();
    }
  }
}
