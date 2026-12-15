import 'dart:io';
import 'dart:convert';
import '../../core/preferences.dart';
import '../../core/catalog.dart';

/// Bounded preferences, separate from library data and credentials.
class FilePreferences
    implements PreferencesStore, AppearancePreferencesStore, CategoryStore {
  FilePreferences(this.file);
  final File file;
  File get _appearanceFile => File('${file.path}.appearance');
  File get _categoryFile => File('${file.path}.category');

  @override
  Future<DiscoveryCategory> readCategory() async {
    final source = _categoryFile;
    if (await source.exists() && await source.length() <= 32) {
      final name = await source.readAsString();
      for (final category in DiscoveryCategory.values) {
        if (name == category.name) return category;
      }
    }
    return DiscoveryCategory.recommended;
  }

  @override
  Future<void> writeCategory(DiscoveryCategory category) async {
    await file.parent.create(recursive: true);
    final staging = File('${_categoryFile.path}.new');
    await staging.writeAsString(category.name, flush: true);
    await staging.rename(_categoryFile.path);
  }

  @override
  Future<AppearancePreferences> readAppearance() async {
    final source = _appearanceFile;
    if (!await source.exists() || await source.length() > 256) {
      return const AppearancePreferences();
    }
    try {
      final json = jsonDecode(await source.readAsString());
      if (json is! Map<String, dynamic>) {
        return const AppearancePreferences();
      }
      return AppearancePreferences(
        brightness: AppBrightness.values.firstWhere(
          (value) => value.name == json['brightness'],
          orElse: () => AppBrightness.system,
        ),
        mediaLayout: MediaLayout.values.firstWhere(
          (value) => value.name == json['mediaLayout'],
          orElse: () => const AppearancePreferences().mediaLayout,
        ),
      );
    } on FormatException {
      return const AppearancePreferences();
    }
  }

  @override
  Future<void> writeAppearance(AppearancePreferences appearance) async {
    await file.parent.create(recursive: true);
    final staging = File('${_appearanceFile.path}.new');
    await staging.writeAsString(
      jsonEncode({
        'brightness': appearance.brightness.name,
        'mediaLayout': appearance.mediaLayout.name,
      }),
      flush: true,
    );
    await staging.rename(_appearanceFile.path);
  }

  @override
  Future<String?> readLanguage() async {
    if (!await file.exists() || await file.length() > 16) return null;
    try {
      final language = (await file.readAsString()).trim();
      return language == 'en' || language == 'zh' ? language : null;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> writeLanguage(String languageCode) async {
    if (languageCode != 'en' && languageCode != 'zh') {
      throw ArgumentError.value(languageCode, 'languageCode');
    }
    await file.parent.create(recursive: true);
    final staging = File('${file.path}.new');
    await staging.writeAsString(languageCode, flush: true);
    await staging.rename(file.path);
  }
}
