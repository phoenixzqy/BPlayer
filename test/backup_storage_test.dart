import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bplayer/core/backup.dart';
import 'package:bplayer/core/history.dart';
import 'package:bplayer/core/following.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/persistence/backup_codec.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_backup.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory directory;
  late SqliteLibrary repository;
  late SqliteBackupStore store;
  const track = Track(
    id: 'bili:1',
    title: 'Chapter',
    kind: SourceKind.bilibili,
    source: 'BV1234567890',
    cid: 42,
  );
  const local = Track(
    id: 'local:1',
    title: 'Local',
    kind: SourceKind.local,
    source: 'C:/private/secret-folder/book.mp3',
  );
  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('bplayer-backup-test-');
    repository = await SqliteLibrary.open(
      databaseFactoryFfi,
      '${directory.path}/test.sqlite',
    );
    store = SqliteBackupStore(repository.database, directory);
    await repository.saveAlbum(
      const Album(id: 'a', title: 'First', tracks: [track, local]),
    );
    await repository.saveAlbum(
      const Album(id: 'b', title: 'Second', tracks: [track]),
    );
  });
  tearDown(() async {
    await repository.close();
    await directory.delete(recursive: true);
  });

  test(
    'backup and recovery retain source sync baselines and creator favorites',
    () async {
      final provenance = AlbumProvenance(
        source: AlbumSourceIdentity(
          kind: AlbumSourceKind.video,
          id: track.source,
        ),
        tracks: [track],
        title: 'Upstream title',
        excluded: {'bilibili:BV0987654321:99'},
      );
      await repository.saveAlbum(
        Album(
          id: 'a',
          title: 'My title',
          tracks: [track, local],
          provenance: provenance,
        ),
      );
      await repository.saveFavoriteCreator(
        const FollowedCreator(id: '7', name: 'First creator'),
      );
      await repository.saveFavoriteCreator(
        const FollowedCreator(id: '9', name: 'Second creator'),
      );
      final artifact = await store.create();
      await repository.saveAlbum(const Album(id: 'a', title: 'Replacement'));
      await repository.removeFavoriteCreator('7');
      await repository.removeFavoriteCreator('9');
      await repository.saveFavoriteCreator(
        const FollowedCreator(id: '11', name: 'Before restore'),
      );
      await store.stageRestore(artifact.bytes);
      await store.applyPendingRestore();
      final restored = (await repository.loadAlbums()).singleWhere(
        (a) => a.id == 'a',
      );
      expect(restored.title, 'My title');
      expect(restored.provenance?.toJson(), provenance.toJson());
      expect(jsonDecode(utf8.decode(artifact.bytes))['version'], 2);
      expect((await repository.loadFavoriteCreators()).map((c) => c.id), [
        '9',
        '7',
      ]);
      final recovery = (await store.rollbackBackup())!;
      await store.stageRestore(recovery.bytes);
      await store.applyPendingRestore();
      expect((await repository.loadFavoriteCreators()).single.id, '11');
      expect(
        (await repository.loadAlbums()).singleWhere((a) => a.id == 'a').title,
        'Replacement',
      );
    },
  );

  test(
    'legacy archives restore without deleting favorites they never contained',
    () async {
      final artifact = await store.create();
      final envelope =
          jsonDecode(utf8.decode(artifact.bytes)) as Map<String, dynamic>;
      final payload =
          jsonDecode(envelope['payload'] as String) as Map<String, dynamic>;
      final tables = payload['tables'] as Map<String, dynamic>;
      tables.remove('favorite_creators');
      for (final album in tables['albums'] as List) {
        (album as Map).remove('provenance');
      }
      envelope['version'] = 1;
      envelope['payload'] = jsonEncode(payload);
      envelope['sha256'] = sha256
          .convert(utf8.encode(envelope['payload'] as String))
          .toString();
      await repository.saveFavoriteCreator(
        const FollowedCreator(id: '7', name: 'Keep on this device'),
      );
      await repository.deleteAlbum('a');
      await store.stageRestore(
        Uint8List.fromList(utf8.encode(jsonEncode(envelope))),
      );
      await store.applyPendingRestore();
      expect(await repository.loadAlbums(), hasLength(2));
      expect((await repository.loadFavoriteCreators()).single.id, '7');
      expect(
        (await repository.loadAlbums()).every((a) => a.provenance == null),
        isTrue,
      );
    },
  );

  test(
    'large source baselines remain portable and discard unknown fields',
    () async {
      final provenance = AlbumProvenance(
        source: AlbumSourceIdentity(
          kind: AlbumSourceKind.video,
          id: track.source,
        ),
        tracks: [
          for (var i = 1; i <= 500; i++)
            Track(
              id: 'chapter:$i',
              title: 'Chapter $i',
              kind: SourceKind.bilibili,
              source: track.source,
              cid: i,
            ),
        ],
        excluded: {
          for (var i = 501; i <= 5500; i++) 'bilibili:${track.source}:$i',
        },
      );
      final raw = provenance.toJson()
        ..['temporary_url'] = 'https://fixture.invalid/?token=fixture-secret';
      await repository.database.update(
        'albums',
        {'provenance': jsonEncode(raw)},
        where: 'id = ?',
        whereArgs: ['a'],
      );
      final artifact = await store.create();
      expect(artifact.bytes.length, greaterThan(16384));
      expect(utf8.decode(artifact.bytes), isNot(contains('fixture-secret')));
      await store.stageRestore(artifact.bytes);
      await store.applyPendingRestore();
      final restored = (await repository.loadAlbums()).singleWhere(
        (a) => a.id == 'a',
      );
      expect(restored.provenance!.tracks, hasLength(500));
      expect(restored.provenance!.excluded, hasLength(5000));
    },
  );

  test(
    'pre-version-2 recovery records can still be exported and restored',
    () async {
      final artifact = await store.create();
      await store.stageRestore(artifact.bytes);
      await store.applyPendingRestore();
      final legacy = decodeBackup(artifact.bytes).tables;
      legacy.remove('favorite_creators');
      for (final album in legacy['albums']!) {
        album.remove('provenance');
      }
      await repository.database.update('backup_recovery', {
        'original': jsonEncode(legacy),
      }, where: 'id = 1');
      final recovery = (await store.rollbackBackup())!;
      expect(jsonDecode(utf8.decode(recovery.bytes))['version'], 1);
      await repository.saveFavoriteCreator(
        const FollowedCreator(id: '7', name: 'Keep'),
      );
      await store.stageRestore(recovery.bytes);
      await store.applyPendingRestore();
      expect((await repository.loadFavoriteCreators()).single.id, '7');
    },
  );

  test(
    'portable export restores albums, independent positions, modes and bookmarks',
    () async {
      await repository.recordPlayback(
        track: track,
        position: const Duration(seconds: 10),
        playedAt: DateTime.utc(2026),
        albumId: 'a',
        albumTitle: 'First',
      );
      await repository.recordPlayback(
        track: track,
        position: const Duration(seconds: 25),
        playedAt: DateTime.utc(2026, 2),
        albumId: 'b',
        albumTitle: 'Second',
      );
      await repository.saveAlbumMode('a', PlaybackMode.listLoop);
      await repository.addBookmark(
        const Bookmark('bili:1', Duration(seconds: 12), 'Marker'),
      );
      await repository.setOfflinePath('bili:1', '/private/download.mp3');
      await repository.database.insert('settings', {
        'key': 'private-device-setting',
        'value': 'do-not-export',
      });
      final artifact = await store.create();
      final encoded = utf8.decode(artifact.bytes);
      expect(encoded, isNot(contains('secret-folder')));
      expect(encoded, isNot(contains('private/download')));
      expect(encoded, isNot(contains('do-not-export')));
      expect(artifact.preview.albums, 2);
      expect(artifact.preview.chapters, 3);
      expect(artifact.preview.localChapters, 1);
      await repository.deleteAlbum('a');
      await store.stageRestore(artifact.bytes);
      expect(await repository.historyAlbum('a'), isNull);
      await store.applyPendingRestore();
      expect(await store.hasPendingRestore(), isFalse);
      expect((await repository.loadAlbums()).map((a) => a.id), ['b', 'a']);
      expect(
        await repository.loadAlbumPosition('a', track),
        const Duration(seconds: 10),
      );
      expect(
        await repository.loadAlbumPosition('b', track),
        const Duration(seconds: 25),
      );
      expect(await repository.loadAlbumMode('a'), PlaybackMode.listLoop);
      expect((await repository.bookmarks(track.id)).single.label, 'Marker');
      expect((await repository.historyAlbum('a'))!.tracks.last.source, '');
      expect(await repository.offlinePath(track.id), isNull);
      expect(
        await repository.database.query(
          'settings',
          where: 'key = ?',
          whereArgs: ['private-device-setting'],
        ),
        hasLength(1),
      );
      expect((await store.rollbackBackup())!.preview.albums, 1);
    },
  );

  test('invalid payload and checksum never stage or replace data', () async {
    final artifact = await store.create();
    final corrupt = Uint8List.fromList(artifact.bytes)..[0] = 0;
    await expectLater(store.stageRestore(corrupt), throwsA(isA<AppFailure>()));
    expect(await store.hasPendingRestore(), isFalse);
    expect(await repository.loadAlbums(), hasLength(2));
    await expectLater(
      store.inspect(Uint8List(maxBackupBytes + 1)),
      throwsA(isA<AppFailure>()),
    );
  });

  test(
    'rejects unsupported schema, extra tables, path injection and duplicate keys',
    () async {
      final artifact = await store.create();
      Future<void> rejects(
        void Function(Map<String, dynamic>, Map<String, dynamic>) mutate,
      ) async {
        final envelope =
            jsonDecode(utf8.decode(artifact.bytes)) as Map<String, dynamic>;
        final payload =
            jsonDecode(envelope['payload'] as String) as Map<String, dynamic>;
        mutate(envelope, payload);
        envelope['payload'] = jsonEncode(payload);
        envelope['sha256'] = sha256
            .convert(utf8.encode(envelope['payload'] as String))
            .toString();
        await expectLater(
          store.inspect(Uint8List.fromList(utf8.encode(jsonEncode(envelope)))),
          throwsA(isA<AppFailure>()),
        );
      }

      await rejects((envelope, _) => envelope['version'] = 99);
      await rejects((_, payload) => (payload['tables'] as Map)['offline'] = []);
      await rejects((_, payload) {
        final albums = (payload['tables'] as Map)['albums'] as List;
        final tracks =
            jsonDecode((albums.first as Map)['tracks'] as String) as List;
        (tracks.last as Map)['source'] = '/etc/passwd';
        (albums.first as Map)['tracks'] = jsonEncode(tracks);
      });
      await rejects((_, payload) {
        final albums = (payload['tables'] as Map)['albums'] as List;
        albums.add(albums.first);
      });
      await rejects((_, payload) {
        final albums = (payload['tables'] as Map)['albums'] as List;
        albums.first['provenance'] = jsonEncode({
          'source': {'kind': 'video', 'id': 'https://untrusted.example/video'},
          'tracks': [track.toJson()],
          'excluded': [],
        });
      });
      await rejects((_, payload) {
        final albums = (payload['tables'] as Map)['albums'] as List;
        albums.first['provenance'] = jsonEncode({
          'source': {'kind': 'video', 'id': track.source},
          'tracks': [local.toJson()],
          'excluded': [],
        });
      });
      await rejects((_, payload) {
        final albums = (payload['tables'] as Map)['albums'] as List;
        albums.first['provenance'] = jsonEncode({
          'source': {'kind': 'video', 'id': track.source},
          'tracks': [track.toJson()],
          'excluded': ['C:/private/file.mp3'],
        });
      });
      await rejects((_, payload) {
        (payload['tables'] as Map)['favorite_creators'] = [
          {'id': '-1', 'name': 'Invalid creator', 'avatar': null},
        ];
      });
    },
  );

  test(
    'pending restore is exclusive, cancellable and crash-idempotent',
    () async {
      final artifact = await store.create();
      await store.stageRestore(artifact.bytes);
      await expectLater(
        store.stageRestore(artifact.bytes),
        throwsA(isA<AppFailure>()),
      );
      await store.cancelRestore();
      expect(await store.hasPendingRestore(), isFalse);
      await repository.deleteAlbum('a');
      await store.stageRestore(artifact.bytes);
      final pendingFile = File(
        '${directory.path}/pending-restore.bplayer-backup',
      );
      final staged = await pendingFile.readAsBytes();
      await store.applyPendingRestore();
      // Simulate a process exit after commit but before pending-file removal.
      await pendingFile.writeAsBytes(staged);
      await store.applyPendingRestore();
      expect((await store.rollbackBackup())!.preview.albums, 1);
      await repository.deleteAlbum('a');
      await store.stageRestore(artifact.bytes);
      await store.applyPendingRestore();
      expect(await repository.historyAlbum('a'), isNotNull);
    },
  );

  test(
    'SQLite failure rolls back every table and preserves pending input',
    () async {
      final artifact = await store.create();
      await repository.deleteAlbum('a');
      await repository.database.execute(
        "CREATE TRIGGER fail_restore BEFORE INSERT ON albums BEGIN SELECT RAISE(ABORT, 'test'); END",
      );
      await store.stageRestore(artifact.bytes);
      await expectLater(
        store.applyPendingRestore(),
        throwsA(isA<DatabaseException>()),
      );
      expect((await repository.loadAlbums()).map((a) => a.id), ['b']);
      expect(await store.hasPendingRestore(), isTrue);
    },
  );

  test('codec bounds albums without silently truncating', () async {
    final artifact = await store.create();
    final decoded = decodeBackup(artifact.bytes);
    decoded.tables['albums'] = List.generate(
      201,
      (i) => {'id': '$i', 'title': 'Album', 'tracks': '[]', 'cover': null},
    );
    expect(
      () => encodeBackup(decoded.tables, DateTime.now()),
      throwsA(isA<AppFailure>()),
    );
  });
}
