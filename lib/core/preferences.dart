abstract interface class PreferencesStore {
  Future<String?> readLanguage();
  Future<void> writeLanguage(String languageCode);
}

enum AppBrightness { system, light, dark }

class AppearancePreferences {
  const AppearancePreferences({this.brightness = AppBrightness.system});
  final AppBrightness brightness;
}

/// Optional capability so language-only stores remain compatible.
abstract interface class AppearancePreferencesStore {
  Future<AppearancePreferences> readAppearance();
  Future<void> writeAppearance(AppearancePreferences appearance);
}
