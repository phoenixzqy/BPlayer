import 'dart:convert';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../../core/contracts.dart';
import '../../core/models.dart';

class SqliteLibrary implements LibraryRepository {
  SqliteLibrary._(this.database);
  final Database database;
  static Future<SqliteLibrary> open(
    DatabaseFactory factory,
    String path,
  ) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE albums(id TEXT PRIMARY KEY, title TEXT NOT NULL, tracks TEXT NOT NULL)',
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
        },
      ),
    );
    return SqliteLibrary._(db);
  }

  @override
  Future<List<Album>> loadAlbums() async =>
      (await database.query('albums', orderBy: 'rowid DESC', limit: 200))
          .map(
            (row) => Album(
              id: row['id'] as String,
              title: row['title'] as String,
              tracks: (jsonDecode(row['tracks'] as String) as List)
                  .map(
                    (e) => Track.fromJson(Map<String, dynamic>.from(e as Map)),
                  )
                  .toList(),
            ),
          )
          .toList();
  @override
  Future<void> saveAlbum(Album album) async {
    if (album.tracks.length > 500) {
      throw const AppFailure('An album can contain up to 500 chapters.');
    }
    await database.insert('albums', {
      'id': album.id,
      'title': album.title,
      'tracks': jsonEncode(album.tracks.map((t) => t.toJson()).toList()),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> deleteAlbum(String id) async {
    await database.delete('albums', where: 'id = ?', whereArgs: [id]);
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
            ),
          )
          .toList();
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
  Future<void> close() => database.close();
}
