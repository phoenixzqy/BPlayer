abstract interface class PreferencesStore {
  Future<String?> readLanguage();
  Future<void> writeLanguage(String languageCode);
}

enum AppPalette { spotify, bilibili }

enum AppBrightness { system, light, dark }

class AppearancePreferences {
  const AppearancePreferences({
    this.palette = AppPalette.spotify,
    this.brightness = AppBrightness.system,
  });
  final AppPalette palette;
  final AppBrightness brightness;
}

/// Optional capability so language-only stores remain compatible.
abstract interface class AppearancePreferencesStore {
  Future<AppearancePreferences> readAppearance();
  Future<void> writeAppearance(AppearancePreferences appearance);
}
