abstract interface class PreferencesStore {
  Future<String?> readLanguage();
  Future<void> writeLanguage(String languageCode);
}

enum AppBrightness { system, light, dark, sunsetTide }

enum MediaLayout { wideList, gallery }

class AppearancePreferences {
  const AppearancePreferences({
    this.brightness = AppBrightness.system,
    this.mediaLayout = MediaLayout.gallery,
  });
  final AppBrightness brightness;
  final MediaLayout mediaLayout;
}

/// Optional capability so language-only stores remain compatible.
abstract interface class AppearancePreferencesStore {
  Future<AppearancePreferences> readAppearance();
  Future<void> writeAppearance(AppearancePreferences appearance);
}
