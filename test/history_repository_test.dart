import 'dart:convert';
import 'dart:io';

import 'package:bplayer/core/history.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/history_fixture.dart';

void main() {
  sqfliteFfiInit();
  late SqliteLibrary repository;
  final date = DateTime.utc(2026, 9, 20);
  setUp(() async {
    repository = await SqliteLibrary.open(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    await repository.saveAlbum(albumOne);
    await repository.saveAlbum(albumTwo);
  });
  tearDown(() => repository.close());
  Future<int> record(String album, Track track, int seconds, {int day = 0}) =>
      repository.recordPlayback(
        track: track,
        position: Duration(seconds: seconds),
        playedAt: date.add(Duration(days: day)),
        albumId: album,
        albumTitle: album,
      );

  test(
    'shared tracks own separate album positions and progress never reorders recents',
    () async {
      final first = await record('one', historyA, 12);
      await record('two', historyA, 40, day: 1);
      await repository.updateHistoryPosition(
        sessionId: first,
        track: historyA,
        albumId: 'one',
        position: const Duration(seconds: 20),
      );
      expect(
        await repository.loadAlbumPosition('one', historyA),
        const Duration(seconds: 20),
      );
      expect(
        await repository.loadAlbumPosition('two', historyA),
        const Duration(seconds: 40),
      );
      expect(await repository.loadPosition('a'), Duration.zero);
      final recent = await repository.loadAlbumHistory();
      expect(recent.map((entry) => entry.albumId), ['two', 'one']);
      expect(recent.last.lastPlayedAt, date);
      expect(
        (await repository.loadTimeline()).map(
          (entry) => entry.position.inSeconds,
        ),
        [40, 20],
      );
    },
  );

  test(
    'shared tracks keep independent persisted modes and missing modes default to sequential',
    () async {
      await record('one', historyA, 12);
      await record('two', historyA, 40, day: 1);
      expect(await repository.loadAlbumMode('one'), PlaybackMode.sequential);
      await repository.saveAlbumMode('one', PlaybackMode.shuffle);
      await repository.saveAlbumMode('two', PlaybackMode.listLoop);
      expect(
        {
          for (final entry in await repository.loadAlbumHistory())
            entry.albumId: entry.mode,
        },
        {'one': PlaybackMode.shuffle, 'two': PlaybackMode.listLoop},
      );
      expect(await repository.loadAlbumMode('one'), PlaybackMode.shuffle);
      expect(await repository.loadAlbumMode('two'), PlaybackMode.listLoop);
      await repository.saveAlbumMode('one', PlaybackMode.sequential);
      expect(await repository.loadAlbumMode('two'), PlaybackMode.listLoop);
    },
  );

  test('stale session updates never overwrite newer album resume', () async {
    final old = await record('one', historyA, 4);
    final latest = await record('one', historyB, 8);
    await repository.updateHistoryPosition(
      sessionId: old,
      track: historyA,
      albumId: 'one',
      position: const Duration(seconds: 90),
    );
    expect((await repository.albumHistory('one'))!.sessionId, latest);
    expect((await repository.albumHistory('one'))!.position.inSeconds, 8);
    expect((await repository.loadTimeline()).last.position.inSeconds, 90);
  });

  test(
    'edits preserve stable identity, invalidate changed source, and deletion clears its timeline',
    () async {
      await record('one', historyA, 12);
      await repository.saveAlbumMode('one', PlaybackMode.shuffle);
      await repository.saveLastTrack(historyA.id);
      await repository.saveAlbum(
        albumOne.copyWith(title: 'Renamed', tracks: [historyB, historyA]),
      );
      expect((await repository.albumHistory('one'))!.canResume, isTrue);
      expect((await repository.albumHistory('one'))!.albumTitle, 'Renamed');
      final replaced = Track(
        id: historyA.id,
        title: 'Replacement',
        kind: SourceKind.local,
        source: 'different.wav',
      );
      await repository.saveAlbum(
        albumOne.copyWith(tracks: [replaced, historyB]),
      );
      expect((await repository.albumHistory('one'))!.canResume, isFalse);
      expect(
        await repository.loadAlbumPosition('one', replaced),
        Duration.zero,
      );
      await repository.deleteAlbum('one');
      expect(await repository.albumHistory('one'), isNull);
      expect(await repository.historyAlbum('one'), isNull);
      expect(await repository.loadAlbumMode('one'), PlaybackMode.sequential);
      expect(await repository.loadLastTrack(), isNull);
      expect(await repository.loadTimeline(), isEmpty);
      expect(await repository.historyAlbum('two'), isNotNull);
    },
  );

  test(
    'album deletion removes only its history and late writes cannot recreate it',
    () async {
      final deletedSession = await record('one', historyA, 12);
      await record('two', historyA, 40);
      await repository.recordPlayback(
        track: historyA,
        position: const Duration(seconds: 7),
        playedAt: date,
      );
      await repository.deleteAlbum('one');
      expect((await repository.loadTimeline()).map((entry) => entry.albumId), [
        null,
        'two',
      ]);
      await repository.updateHistoryPosition(
        sessionId: deletedSession,
        track: historyA,
        albumId: 'one',
        position: const Duration(seconds: 90),
      );
      await expectLater(
        record('one', historyA, 90),
        throwsA(isA<AppFailure>()),
      );
      expect((await repository.loadTimeline()).length, 2);
      expect((await repository.albumHistory('two'))!.position.inSeconds, 40);
      expect(await repository.albumHistory('one'), isNull);
    },
  );

  test(
    'v4 removes previously deleted album timeline rows but preserves standalone plays',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'bplayer-history-v4-',
      );
      try {
        final path = '${directory.path}/library.sqlite';
        var database = await SqliteLibrary.open(
          databaseFactoryFfiNoIsolate,
          path,
        );
        await database.saveAlbum(albumOne);
        await database.recordPlayback(
          track: historyA,
          position: const Duration(seconds: 5),
          playedAt: date,
          albumId: albumOne.id,
        );
        await database.recordPlayback(
          track: historyA,
          position: const Duration(seconds: 2),
          playedAt: date,
        );
        await database.database.delete(
          'albums',
          where: 'id = ?',
          whereArgs: [albumOne.id],
        );
        await database.database.execute(
          'ALTER TABLE albums DROP COLUMN provenance',
        );
        await database.database.execute('DROP TABLE favorite_creators');
        await database.database.setVersion(3);
        await database.close();
        database = await SqliteLibrary.open(databaseFactoryFfiNoIsolate, path);
        expect((await database.loadTimeline()).single.albumId, isNull);
        expect(await database.database.getVersion(), 5);
        await database.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'album and timeline removal are independent and ticks cannot resurrect cleared rows',
    () async {
      final id = await record('one', historyA, 12);
      await repository.saveAlbumMode('one', PlaybackMode.listLoop);
      await repository.removeAlbumHistory('one');
      await repository.updateHistoryPosition(
        sessionId: id,
        track: historyA,
        albumId: 'one',
        position: const Duration(seconds: 30),
      );
      expect(await repository.albumHistory('one'), isNull);
      expect(
        await repository.loadAlbumPosition('one', historyA),
        Duration.zero,
      );
      expect((await repository.loadTimeline()).single.position.inSeconds, 30);
      final fresh = await record('one', historyB, 4);
      await repository.removeTimelineEntry(fresh);
      expect((await repository.albumHistory('one'))!.track.id, 'b');
      await repository.clearTimeline();
      await repository.updateHistoryPosition(
        sessionId: fresh,
        track: historyB,
        albumId: 'one',
        position: const Duration(seconds: 9),
      );
      expect(await repository.loadTimeline(), isEmpty);
      expect((await repository.albumHistory('one'))!.position.inSeconds, 9);
      await repository.saveLastTrack('b');
      await repository.clearHistory();
      await repository.updateHistoryPosition(
        sessionId: fresh,
        track: historyB,
        albumId: 'one',
        position: const Duration(seconds: 20),
      );
      expect(await repository.loadTimeline(), isEmpty);
      expect(await repository.loadAlbumHistory(), isEmpty);
      expect(await repository.loadAlbumMode('one'), PlaybackMode.listLoop);
      expect((await repository.loadAlbums()).length, 2);
      expect(await repository.loadLastTrack(), isNull);
    },
  );

  test('timeline retention and paging are bounded', () async {
    for (var i = 0; i < maxTimelineEntries + 5; i++) {
      await repository.recordPlayback(
        track: historyA,
        position: Duration(seconds: i),
        playedAt: date.add(Duration(seconds: i)),
      );
    }
    expect((await repository.loadTimeline()).length, 100);
    expect(
      (await repository.loadTimeline(limit: 10000)).length,
      maxHistoryPageSize,
    );
    expect(await repository.loadTimeline(offset: maxTimelineEntries), isEmpty);
    expect(
      (await repository.loadTimeline(offset: 999)).single.position.inSeconds,
      5,
    );
    expect(
      (await repository.database.rawQuery(
        'SELECT COUNT(*) AS count FROM playback_history',
      )).single['count'],
      maxTimelineEntries,
    );
  });

  test('album recents and their positions are bounded', () async {
    for (var i = 0; i < maxAlbumHistoryEntries + 2; i++) {
      final id = 'bounded-$i';
      await repository.saveAlbum(
        Album(id: id, title: id, tracks: const [historyA]),
      );
      await record(id, historyA, i);
    }
    expect(
      (await repository.loadAlbumHistory(limit: 10000)).length,
      maxAlbumHistoryEntries,
    );
    expect(await repository.albumHistory('bounded-0'), isNull);
    expect(
      await repository.loadAlbumPosition('bounded-0', historyA),
      Duration.zero,
    );
  });

  test(
    'v1 migration preserves all legacy data without inventing history and v5 survives reopen',
    () async {
      final directory = Directory(
        '.scratch/history-migration-$pid-${DateTime.now().microsecondsSinceEpoch}',
      );
      await directory.create(recursive: true);
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.absolute.path}/library.sqlite';
      final factory = databaseFactoryFfiNoIsolate;
      final legacy = await factory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            for (final sql in [
              'CREATE TABLE albums(id TEXT PRIMARY KEY, title TEXT NOT NULL, tracks TEXT NOT NULL)',
              'CREATE TABLE progress(track_id TEXT PRIMARY KEY, milliseconds INTEGER NOT NULL)',
              'CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)',
              'CREATE TABLE offline(track_id TEXT PRIMARY KEY, path TEXT NOT NULL)',
              'CREATE TABLE bookmarks(id INTEGER PRIMARY KEY, track_id TEXT NOT NULL, milliseconds INTEGER NOT NULL, label TEXT NOT NULL)',
            ]) {
              await db.execute(sql);
            }
          },
        ),
      );
      await legacy.insert('albums', {
        'id': 'one',
        'title': 'Legacy',
        'tracks': jsonEncode([historyA.toJson()]),
      });
      await legacy.insert('progress', {'track_id': 'a', 'milliseconds': 45000});
      await legacy.insert('settings', {'key': 'lastTrack', 'value': 'a'});
      await legacy.insert('settings', {'key': 'language', 'value': 'zh'});
      await legacy.insert('offline', {'track_id': 'a', 'path': 'owned.wav'});
      await legacy.insert('bookmarks', {
        'track_id': 'a',
        'milliseconds': 4000,
        'label': 'Original',
      });
      await legacy.close();
      var migrated = await SqliteLibrary.open(factory, path);
      expect(await migrated.database.getVersion(), 5);
      expect((await migrated.loadAlbums()).single.title, 'Legacy');
      expect((await migrated.loadPosition('a')).inSeconds, 45);
      expect(await migrated.loadLastTrack(), 'a');
      expect(await migrated.offlinePath('a'), 'owned.wav');
      expect((await migrated.bookmarks('a')).single.label, 'Original');
      expect(
        (await migrated.database.query(
          'settings',
          where: 'key = ?',
          whereArgs: ['language'],
        )).single['value'],
        'zh',
      );
      expect(await migrated.loadAlbumHistory(), isEmpty);
      expect(await migrated.loadTimeline(), isEmpty);
      expect(await migrated.loadAlbumPosition('one', historyA), Duration.zero);
      await migrated.saveAlbumMode('one', PlaybackMode.shuffle);
      await migrated.recordPlayback(
        track: historyA,
        position: const Duration(seconds: 7),
        playedAt: date,
        albumId: 'one',
        albumTitle: 'Legacy',
      );
      await migrated.close();
      migrated = await SqliteLibrary.open(factory, path);
      try {
        expect(await migrated.loadAlbumMode('one'), PlaybackMode.shuffle);
        expect((await migrated.albumHistory('one'))!.position.inSeconds, 7);
        expect((await migrated.loadTimeline()).single.playedAt, date);
        expect((await migrated.loadPosition('a')).inSeconds, 45);
      } finally {
        await migrated.close();
      }
    },
  );
}
