import 'dart:io';
import '../../core/preferences.dart';

/// One bounded preference, separate from library data and credentials.
class FilePreferences implements PreferencesStore {
  FilePreferences(this.file);
  final File file;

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
