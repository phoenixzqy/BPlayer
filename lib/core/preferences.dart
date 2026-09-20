abstract interface class PreferencesStore {
  Future<String?> readLanguage();
  Future<void> writeLanguage(String languageCode);
}
