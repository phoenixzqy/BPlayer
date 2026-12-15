import 'dart:io';

import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/preferences.dart';
import 'package:bplayer/features/settings/settings_controller.dart';
import 'package:bplayer/infrastructure/persistence/account_directory.dart';
import 'package:bplayer/infrastructure/persistence/file_preferences.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_backup.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('account directories reject unverified/path-shaped identities', () {
    for (final id in ['', '0', '-1', '../1', '1/2', '1\\2', '01', '1.0']) {
      expect(
        () => accountDirectory(Directory('fixture'), id),
        throwsArgumentError,
      );
    }
  });

  test(
    'A -> B -> A retains private settings, library, download and restore data',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'bplayer-account-test-',
      );
      addTearDown(() => root.delete(recursive: true));
      final legacy = File(p.join(root.path, 'bplayer.sqlite'));
      await legacy.writeAsString('unowned legacy data');
      final a = accountDirectory(root, '123');
      final b = accountDirectory(root, '456');
      await a.create(recursive: true);
      var repo = await SqliteLibrary.open(
        databaseFactoryFfi,
        p.join(a.path, 'bplayer.sqlite'),
      );
      final settingsA = SettingsController(
        store: FilePreferences(File(p.join(a.path, 'language.preference'))),
      );
      await settingsA.setLanguage('zh');
      await settingsA.setBrightness(AppBrightness.dark);
      await settingsA.setMediaLayout(MediaLayout.wideList);
      await repo.saveAlbum(
        const Album(id: 'same-id', title: 'A private album'),
      );
      await repo.savePosition('same-track', const Duration(seconds: 12));
      await repo.saveLastTrack('same-track');
      await repo.addBookmark(
        const Bookmark(
          'same-track',
          Duration(seconds: 5),
          'A private bookmark',
        ),
      );
      final offline = File(p.join(a.path, 'offline', 'owned.m4a'));
      await offline.parent.create();
      await offline.writeAsBytes([1, 2, 3, 4]);
      await repo.setOfflinePath('same-track', offline.path);
      final backup = SqliteBackupStore(repo.database, a);
      await backup.stageRestore((await backup.create()).bytes);
      await repo.close();
      settingsA.dispose();

      await b.create(recursive: true);
      repo = await SqliteLibrary.open(
        databaseFactoryFfi,
        p.join(b.path, 'bplayer.sqlite'),
      );
      final settingsB = SettingsController(
        store: FilePreferences(File(p.join(b.path, 'language.preference'))),
      );
      await settingsB.load();
      expect(settingsB.locale.languageCode, 'en');
      expect(settingsB.brightness, AppBrightness.system);
      expect(settingsB.mediaLayout, MediaLayout.gallery);
      expect(await repo.loadAlbums(), isEmpty);
      expect(await repo.loadPosition('same-track'), Duration.zero);
      expect(await repo.loadLastTrack(), isNull);
      expect(await repo.bookmarks('same-track'), isEmpty);
      expect(await repo.offlinePath('same-track'), isNull);
      expect(
        await SqliteBackupStore(repo.database, b).hasPendingRestore(),
        isFalse,
      );
      expect(await Directory(p.join(b.path, 'offline')).exists(), isFalse);
      await repo.saveAlbum(
        const Album(id: 'same-id', title: 'B private album'),
      );
      await repo.close();
      settingsB.dispose();

      repo = await SqliteLibrary.open(
        databaseFactoryFfi,
        p.join(a.path, 'bplayer.sqlite'),
      );
      final returning = SettingsController(
        store: FilePreferences(File(p.join(a.path, 'language.preference'))),
      );
      await returning.load();
      expect(returning.locale.languageCode, 'zh');
      expect(returning.brightness, AppBrightness.dark);
      expect(returning.mediaLayout, MediaLayout.wideList);
      expect((await repo.loadAlbums()).single.title, 'A private album');
      expect(
        await repo.loadPosition('same-track'),
        const Duration(seconds: 12),
      );
      expect(await repo.loadLastTrack(), 'same-track');
      expect(
        (await repo.bookmarks('same-track')).single.label,
        'A private bookmark',
      );
      expect(await repo.offlinePath('same-track'), offline.path);
      expect(await offline.readAsBytes(), [1, 2, 3, 4]);
      expect(
        await SqliteBackupStore(repo.database, a).hasPendingRestore(),
        isTrue,
      );
      expect(await legacy.readAsString(), 'unowned legacy data');
      await repo.close();
      returning.dispose();
    },
  );
}
