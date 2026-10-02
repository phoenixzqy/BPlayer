import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/contracts.dart';
import '../../core/artwork.dart';
import '../../core/history.dart';
import '../../core/models.dart';
import '../../core/album_source.dart';
import '../../core/following.dart';

class SqliteLibrary
    implements
        LibraryRepository,
        HistoryRepository,
        SourceSyncRepository,
        FavoriteCreatorRepository {
  SqliteLibrary._(this.database);
  final Database database;
  static Future<SqliteLibrary> open(
    DatabaseFactory factory,
    String path,
  ) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 5,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE albums(id TEXT PRIMARY KEY, title TEXT NOT NULL, tracks TEXT NOT NULL, cover TEXT, provenance TEXT)',
          );
          await db.execute(
            'CREATE TABLE progress(track_id TEXT PRIMARY KEY, milliseconds INTEGER NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE offline(track_id TEXT PRIMARY KEY, path TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE bookmarks(id INTEGER PRIMARY KEY, track_id TEXT NOT NULL, milliseconds INTEGER NOT NULL, label TEXT NOT NULL)',
          );
          await _createHistoryTables(db);
          await _createFavorites(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) await _createHistoryTables(db);
          if (oldVersion < 3) {
            await db.execute('ALTER TABLE albums ADD COLUMN cover TEXT');
          }
          if (oldVersion < 4) {
            await db.execute(
              'DELETE FROM playback_history WHERE album_id IS NOT NULL '
              'AND NOT EXISTS (SELECT 1 FROM albums WHERE albums.id = playback_history.album_id)',
            );
          }
          if (oldVersion < 5) {
            await db.execute('ALTER TABLE albums ADD COLUMN provenance TEXT');
            await _createFavorites(db);
          }
        },
      ),
    );
    return SqliteLibrary._(db);
  }

  static Future<void> _createFavorites(DatabaseExecutor db) => db.execute(
    'CREATE TABLE favorite_creators(id TEXT PRIMARY KEY, name TEXT NOT NULL, avatar TEXT)',
  );

  @override
  Future<List<FollowedCreator>> loadFavoriteCreators() async =>
      (await database.query(
            'favorite_creators',
            orderBy: 'rowid DESC',
            limit: favoriteCreatorLimit,
          ))
          .map(
            (row) => FollowedCreator(
              id: row['id'] as String,
              name: row['name'] as String,
              avatar: CoverUri.parse(row['avatar']),
            ),
          )
          .toList();

  @override
  Future<void> saveFavoriteCreator(FollowedCreator creator) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(creator.id) ||
        creator.name.trim().isEmpty ||
        creator.name.length > 500) {
      throw const AppFailure.localized(MessageKey.invalidCreator);
    }
    await database.transaction((txn) async {
      final existing = await txn.query(
        'favorite_creators',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [creator.id],
      );
      final count =
          (await txn.rawQuery(
                'SELECT COUNT(*) AS total FROM favorite_creators',
              )).single['total']
              as int;
      if (existing.isEmpty && count >= favoriteCreatorLimit) {
        throw const AppFailure.localized(MessageKey.favoriteLimit);
      }
      await txn.insert('favorite_creators', {
        'id': creator.id,
        'name': creator.name,
        'avatar': creator.avatar?.toString(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  @override
  Future<void> removeFavoriteCreator(String id) async {
    await database.delete(
      'favorite_creators',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  static Future<void> _createHistoryTables(DatabaseExecutor db) async {
    await db.execute(
      'CREATE TABLE album_positions(album_id TEXT NOT NULL, track_id TEXT NOT NULL, track_json TEXT NOT NULL, milliseconds INTEGER NOT NULL, PRIMARY KEY(album_id, track_id))',
    );
    await db.execute(
      'CREATE TABLE album_modes(album_id TEXT PRIMARY KEY, mode TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE playback_history(id INTEGER PRIMARY KEY AUTOINCREMENT, track_id TEXT NOT NULL, track_json TEXT NOT NULL, album_id TEXT, album_title TEXT, milliseconds INTEGER NOT NULL, played_at INTEGER NOT NULL)',
    );
    await db.execute(
      'CREATE INDEX playback_history_recent ON playback_history(played_at DESC, id DESC)',
    );
    await db.execute(
      'CREATE TABLE album_history(album_id TEXT PRIMARY KEY, track_json TEXT NOT NULL, milliseconds INTEGER NOT NULL, played_at INTEGER NOT NULL, session_id INTEGER NOT NULL, available INTEGER NOT NULL DEFAULT 1)',
    );
  }

  static Track _track(Object? json) => Track.fromJson(
    Map<String, dynamic>.from(jsonDecode(json as String) as Map),
  );
  static Album _album(Map<String, Object?> row) => Album(
    id: row['id'] as String,
    title: row['title'] as String,
    cover: CoverUri.parse(row['cover']),
    provenance: row['provenance'] == null
        ? null
        : AlbumProvenance.fromJson(
            Map<String, dynamic>.from(
              jsonDecode(row['provenance'] as String) as Map,
            ),
          ),
    tracks: (jsonDecode(row['tracks'] as String) as List)
        .map((value) => Track.fromJson(Map<String, dynamic>.from(value as Map)))
        .toList(),
  );
  static PlaybackMode _mode(Object? value) => PlaybackMode.values.firstWhere(
    (mode) => mode.name == value,
    orElse: () => PlaybackMode.sequential,
  );

  @override
  Future<List<Album>> loadAlbums() async => (await database.query(
    'albums',
    orderBy: "CASE WHEN id = '${Album.likeId}' THEN 0 ELSE 1 END, rowid DESC",
    limit: 201,
  )).map(_album).toList();
  @override
  Future<void> saveAlbum(Album album) async {
    await database.transaction((txn) => _saveAlbum(txn, album));
  }

  @override
  Future<void> applySourceSync(Album expected, Album replacement) async {
    await database.transaction((txn) async {
      final rows = await txn.query(
        'albums',
        where: 'id = ?',
        whereArgs: [expected.id],
      );
      if (replacement.id != expected.id ||
          rows.isEmpty ||
          albumSnapshot(_album(rows.single)) != albumSnapshot(expected)) {
        throw const AppFailure.localized(MessageKey.sourceSyncConflict);
      }
      await _saveAlbum(txn, replacement);
    });
  }

  Future<void> _saveAlbum(Transaction txn, Album album) async {
    if (album.isLike &&
        (album.title != Album.like.title || album.provenance != null)) {
      throw const AppFailure.localized(MessageKey.likeAlbumProtected);
    }
    if (album.tracks.length > 500) {
      throw const AppFailure.localized(MessageKey.chapterLimit);
    }
    await txn.insert('albums', {
      'id': album.id,
      'title': album.title,
      'cover': album.cover?.toString(),
      'tracks': jsonEncode(album.tracks.map((t) => t.toJson()).toList()),
      'provenance': album.provenance == null
          ? null
          : jsonEncode(album.provenance!.toJson()),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    final tracks = {for (final track in album.tracks) track.id: track};
    final oldPositions = await txn.query(
      'album_positions',
      where: 'album_id = ?',
      whereArgs: [album.id],
    );
    final removed = oldPositions
        .where((row) {
          final old = _track(row['track_json']);
          final current = tracks[old.id];
          return current == null || !sameTrackIdentity(old, current);
        })
        .map((row) => row['track_id'])
        .toList();
    if (removed.isNotEmpty) {
      await txn.delete(
        'album_positions',
        where:
            'album_id = ? AND track_id IN (${List.filled(removed.length, '?').join(',')})',
        whereArgs: [album.id, ...removed],
      );
    }
    final resume = await txn.query(
      'album_history',
      where: 'album_id = ?',
      whereArgs: [album.id],
    );
    if (resume.isNotEmpty) {
      final previous = _track(resume.single['track_json']);
      final current = tracks[previous.id];
      final available = current != null && sameTrackIdentity(previous, current);
      await txn.update(
        'album_history',
        {
          'available': available ? 1 : 0,
          if (available) 'track_json': jsonEncode(current.toJson()),
        },
        where: 'album_id = ?',
        whereArgs: [album.id],
      );
    }
  }

  @override
  Future<void> deleteAlbum(String id) async {
    if (id == Album.likeId) {
      throw const AppFailure.localized(MessageKey.likeAlbumProtected);
    }
    await database.transaction((txn) async {
      final rows = await txn.query('albums', where: 'id = ?', whereArgs: [id]);
      final last = await txn.query(
        'settings',
        where: 'key = ?',
        whereArgs: ['lastTrack'],
      );
      if (rows.isNotEmpty &&
          last.isNotEmpty &&
          _album(
            rows.single,
          ).tracks.any((track) => track.id == last.single['value'])) {
        await txn.delete(
          'settings',
          where: 'key = ?',
          whereArgs: ['lastTrack'],
        );
      }
      for (final table in [
        'albums',
        'album_positions',
        'album_history',
        'album_modes',
        'playback_history',
      ]) {
        await txn.delete(
          table,
          where: '${table == 'albums' ? 'id' : 'album_id'} = ?',
          whereArgs: [id],
        );
      }
    });
  }

  @override
  Future<Duration> loadPosition(String trackId) async {
    final rows = await database.query(
      'progress',
      where: 'track_id = ?',
      whereArgs: [trackId],
    );
    return Duration(
      milliseconds: rows.isEmpty ? 0 : rows.first['milliseconds'] as int,
    );
  }

  @override
  Future<void> savePosition(String trackId, Duration position) async {
    await database.insert('progress', {
      'track_id': trackId,
      'milliseconds': position.inMilliseconds,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> saveLastTrack(String trackId) async {
    await database.insert('settings', {
      'key': 'lastTrack',
      'value': trackId,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<String?> loadLastTrack() async {
    final rows = await database.query(
      'settings',
      where: 'key = ?',
      whereArgs: ['lastTrack'],
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  @override
  Future<void> addBookmark(Bookmark bookmark) async {
    await database.insert('bookmarks', {
      'track_id': bookmark.trackId,
      'milliseconds': bookmark.position.inMilliseconds,
      'label': bookmark.label,
    });
  }

  @override
  Future<List<Bookmark>> bookmarks(String trackId) async =>
      (await database.query(
            'bookmarks',
            where: 'track_id = ?',
            whereArgs: [trackId],
            limit: 200,
            orderBy: 'milliseconds',
          ))
          .map(
            (r) => Bookmark(
              trackId,
              Duration(milliseconds: r['milliseconds'] as int),
              r['label'] as String,
              id: r['id'] as int,
            ),
          )
          .toList();
  @override
  Future<void> deleteBookmark(Bookmark bookmark) async {
    final id = ArgumentError.checkNotNull(bookmark.id, 'bookmark.id');
    await database.delete(
      'bookmarks',
      where: 'id = ? AND track_id = ?',
      whereArgs: [id, bookmark.trackId],
    );
  }

  @override
  Future<String?> offlinePath(String trackId) async {
    final rows = await database.query(
      'offline',
      where: 'track_id = ?',
      whereArgs: [trackId],
    );
    return rows.isEmpty ? null : rows.first['path'] as String;
  }

  @override
  Future<void> setOfflinePath(String trackId, String? path) async {
    if (path == null) {
      await database.delete(
        'offline',
        where: 'track_id = ?',
        whereArgs: [trackId],
      );
    } else {
      await database.insert('offline', {
        'track_id': trackId,
        'path': path,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  @override
  Future<Map<String, String>> offlineFiles() async => {
    for (final r in await database.query('offline'))
      r['track_id'] as String: r['path'] as String,
  };
  @override
  Future<Album?> historyAlbum(String albumId) async {
    final rows = await database.query(
      'albums',
      where: 'id = ?',
      whereArgs: [albumId],
      limit: 1,
    );
    return rows.isEmpty ? null : _album(rows.single);
  }

  static AlbumHistoryEntry _albumEntry(Map<String, Object?> row) =>
      AlbumHistoryEntry(
        albumId: row['album_id'] as String,
        albumTitle: row['album_title'] as String,
        track: _track(row['track_json']),
        position: Duration(milliseconds: row['milliseconds'] as int),
        lastPlayedAt: DateTime.fromMillisecondsSinceEpoch(
          row['played_at'] as int,
          isUtc: true,
        ),
        mode: _mode(row['mode']),
        canResume: row['available'] == 1,
        sessionId: row['session_id'] as int,
      );
  static const _historyJoin =
      'SELECT h.*, a.title AS album_title, m.mode FROM album_history h JOIN albums a ON a.id = h.album_id LEFT JOIN album_modes m ON m.album_id = h.album_id';

  @override
  Future<List<AlbumHistoryEntry>> loadAlbumHistory({int limit = 200}) async =>
      (await database.rawQuery(
        '$_historyJoin ORDER BY h.played_at DESC, h.session_id DESC LIMIT ?',
        [limit.clamp(1, maxAlbumHistoryEntries)],
      )).map(_albumEntry).toList();

  @override
  Future<AlbumHistoryEntry?> albumHistory(String albumId) async {
    final rows = await database.rawQuery(
      '$_historyJoin WHERE h.album_id = ? LIMIT 1',
      [albumId],
    );
    return rows.isEmpty ? null : _albumEntry(rows.single);
  }

  @override
  Future<Duration> loadAlbumPosition(String albumId, Track track) async {
    final rows = await database.query(
      'album_positions',
      where: 'album_id = ? AND track_id = ?',
      whereArgs: [albumId, track.id],
      limit: 1,
    );
    if (rows.isNotEmpty &&
        sameTrackIdentity(_track(rows.single['track_json']), track)) {
      return resumablePosition(
        Duration(milliseconds: rows.single['milliseconds'] as int),
        _track(rows.single['track_json']).duration,
      );
    }
    final resume = await albumHistory(albumId);
    return resume != null &&
            resume.canResume &&
            sameTrackIdentity(resume.track, track)
        ? resumablePosition(resume.position, resume.track.duration)
        : Duration.zero;
  }

  @override
  Future<PlaybackMode> loadAlbumMode(String albumId) async {
    final rows = await database.query(
      'album_modes',
      where: 'album_id = ?',
      whereArgs: [albumId],
      limit: 1,
    );
    return rows.isEmpty ? PlaybackMode.sequential : _mode(rows.single['mode']);
  }

  @override
  Future<void> saveAlbumMode(String albumId, PlaybackMode mode) async {
    await database.transaction((txn) async {
      final exists = await txn.query(
        'albums',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [albumId],
        limit: 1,
      );
      if (exists.isEmpty) {
        throw const AppFailure.localized(MessageKey.albumMissing);
      }
      await txn.insert('album_modes', {
        'album_id': albumId,
        'mode': mode.name,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  @override
  Future<List<PlaybackHistoryEntry>> loadTimeline({
    int limit = 100,
    int offset = 0,
  }) async =>
      (await database.query(
            'playback_history',
            orderBy: 'played_at DESC, id DESC',
            limit: limit.clamp(1, maxHistoryPageSize),
            offset: offset.clamp(0, maxTimelineEntries),
          ))
          .map(
            (row) => PlaybackHistoryEntry(
              id: row['id'] as int,
              track: _track(row['track_json']),
              position: Duration(milliseconds: row['milliseconds'] as int),
              playedAt: DateTime.fromMillisecondsSinceEpoch(
                row['played_at'] as int,
                isUtc: true,
              ),
              albumId: row['album_id'] as String?,
              albumTitle: row['album_title'] as String?,
            ),
          )
          .toList();

  @override
  Future<int> recordPlayback({
    required Track track,
    required Duration position,
    required DateTime playedAt,
    String? albumId,
    String? albumTitle,
  }) => database.transaction((txn) async {
    if (albumId != null) {
      final exists = await txn.query(
        'albums',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [albumId],
        limit: 1,
      );
      if (exists.isEmpty) {
        throw const AppFailure.localized(MessageKey.albumMissing);
      }
    }
    // A successful v2 play supersedes the ambiguous legacy restoration pointer.
    await txn.delete('settings', where: 'key = ?', whereArgs: ['lastTrack']);
    final encoded = jsonEncode(track.toJson());
    final milliseconds = position.inMilliseconds.clamp(0, 1 << 53);
    final timestamp = playedAt.millisecondsSinceEpoch;
    final session = await txn.insert('playback_history', {
      'track_id': track.id,
      'track_json': encoded,
      'album_id': albumId,
      'album_title': albumTitle,
      'milliseconds': milliseconds,
      'played_at': timestamp,
    });
    if (albumId != null) {
      final albums = await txn.query(
        'albums',
        where: 'id = ?',
        whereArgs: [albumId],
        limit: 1,
      );
      if (albums.isNotEmpty &&
          _album(
            albums.single,
          ).tracks.any((candidate) => sameTrackIdentity(candidate, track))) {
        await txn.insert('album_positions', {
          'album_id': albumId,
          'track_id': track.id,
          'track_json': encoded,
          'milliseconds': milliseconds,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        await txn.insert('album_history', {
          'album_id': albumId,
          'track_json': encoded,
          'milliseconds': milliseconds,
          'played_at': timestamp,
          'session_id': session,
          'available': 1,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    }
    await txn.rawDelete(
      'DELETE FROM playback_history WHERE id NOT IN (SELECT id FROM playback_history ORDER BY played_at DESC, id DESC LIMIT $maxTimelineEntries)',
    );
    await txn.rawDelete(
      'DELETE FROM album_history WHERE album_id NOT IN (SELECT album_id FROM album_history ORDER BY played_at DESC, session_id DESC LIMIT $maxAlbumHistoryEntries)',
    );
    await txn.rawDelete(
      'DELETE FROM album_positions WHERE album_id NOT IN (SELECT album_id FROM album_history)',
    );
    return session;
  });

  @override
  Future<void> updateHistoryPosition({
    required int sessionId,
    required Track track,
    required Duration position,
    String? albumId,
  }) => database.transaction((txn) async {
    final milliseconds = position.inMilliseconds.clamp(0, 1 << 53);
    final progress = {
      'milliseconds': milliseconds,
      'track_json': jsonEncode(track.toJson()),
    };
    await txn.update(
      'playback_history',
      progress,
      where:
          'id = ? AND track_id = ? AND album_id ${albumId == null ? 'IS NULL' : '= ?'}',
      whereArgs: [sessionId, track.id, ?albumId],
    );
    if (albumId == null) return;
    final owners = await txn.query(
      'album_history',
      where: 'album_id = ? AND session_id = ? AND available = 1',
      whereArgs: [albumId, sessionId],
      limit: 1,
    );
    if (owners.isEmpty ||
        !sameTrackIdentity(_track(owners.single['track_json']), track)) {
      return;
    }
    await txn.update(
      'album_history',
      progress,
      where: 'album_id = ? AND session_id = ?',
      whereArgs: [albumId, sessionId],
    );
    await txn.update(
      'album_positions',
      progress,
      where: 'album_id = ? AND track_id = ?',
      whereArgs: [albumId, track.id],
    );
  });

  @override
  Future<void> removeAlbumHistory(String albumId) =>
      database.transaction((txn) async {
        await txn.delete(
          'album_history',
          where: 'album_id = ?',
          whereArgs: [albumId],
        );
        await txn.delete(
          'album_positions',
          where: 'album_id = ?',
          whereArgs: [albumId],
        );
      });

  @override
  Future<void> clearAlbumHistory() => database.transaction((txn) async {
    await txn.delete('album_history');
    await txn.delete('album_positions');
  });

  @override
  Future<void> removeTimelineEntry(int id) async {
    await database.delete('playback_history', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> clearTimeline() async {
    await database.delete('playback_history');
  }

  @override
  Future<void> clearHistory() => database.transaction((txn) async {
    await txn.delete('playback_history');
    await txn.delete('album_history');
    await txn.delete('album_positions');
    await txn.delete('settings', where: 'key = ?', whereArgs: ['lastTrack']);
  });

  @override
  Future<void> close() => database.close();
}
