import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../core/backup.dart';
import '../../core/artwork.dart';
import '../../core/following.dart';
import '../../core/models.dart';

typedef BackupTables = Map<String, List<Map<String, Object?>>>;

// A portable export deliberately excludes credentials, offline paths, caches,
// and device-specific local media paths. Only these columns may be restored.
const backupColumns = <String, Map<String, String>>{
  'albums': {
    'id': 's',
    'title': 's',
    'tracks': 's',
    'cover': 's?',
    'provenance': 's?',
  },
  'favorite_creators': {'id': 's', 'name': 's', 'avatar': 's?'},
  'progress': {'track_id': 's', 'milliseconds': 'i'},
  'settings': {'key': 's', 'value': 's'},
  'bookmarks': {'id': 'i', 'track_id': 's', 'milliseconds': 'i', 'label': 's'},
  'album_positions': {
    'album_id': 's',
    'track_id': 's',
    'track_json': 's',
    'milliseconds': 'i',
  },
  'album_modes': {'album_id': 's', 'mode': 's'},
  'playback_history': {
    'id': 'i',
    'track_id': 's',
    'track_json': 's',
    'album_id': 's?',
    'album_title': 's?',
    'milliseconds': 'i',
    'played_at': 'i',
  },
  'album_history': {
    'album_id': 's',
    'track_json': 's',
    'milliseconds': 'i',
    'played_at': 'i',
    'session_id': 'i',
    'available': 'i',
  },
};

int backupRowLimit(String table) => switch (table) {
  'albums' || 'album_modes' || 'album_history' => 201,
  'favorite_creators' => favoriteCreatorLimit,
  'settings' => 1,
  'playback_history' => 1000,
  _ => 100000,
};

Never invalidBackup() =>
    throw const AppFailure.localized(MessageKey.backupInvalid);

Map<String, Object?> _map(Object? value) {
  if (value is! Map<String, dynamic>) invalidBackup();
  return value;
}

String _text(Object? value, {bool empty = true}) {
  if (value is! String || value.length > 16384 || (!empty && value.isEmpty)) {
    invalidBackup();
  }
  return value;
}

int _number(Object? value) {
  if (value is! int || value < 0 || value > 1 << 53) invalidBackup();
  return value;
}

Map<String, Object?> _portableTrack(Object? value, bool exporting) {
  final row = _map(value);
  final kind = _text(row['kind']);
  if (!['bilibili', 'local', 'demo'].contains(kind)) invalidBackup();
  final source = kind == 'local' && exporting ? '' : _text(row['source']);
  if (kind == 'local' && source != '') invalidBackup();
  if (kind == 'bilibili' &&
      (!RegExp(r'^BV[0-9A-Za-z]{10}$').hasMatch(source) ||
          row['cid'] is! int ||
          _number(row['cid']) == 0)) {
    invalidBackup();
  }
  if (kind == 'demo' && !RegExp(r'^[a-zA-Z0-9_./-]+$').hasMatch(source)) {
    invalidBackup();
  }
  final creatorId = row['creatorId'];
  if (creatorId != null &&
      (kind != 'bilibili' ||
          creatorId is! String ||
          !RegExp(r'^[1-9]\d*$').hasMatch(creatorId))) {
    invalidBackup();
  }
  final track = <String, Object?>{
    'id': _text(row['id'], empty: false),
    'title': _text(row['title']),
    'kind': kind,
    'source': source,
    'cid': row['cid'] == null ? null : _number(row['cid']),
    'page': _number(row['page']),
    'duration': _number(row['duration']),
    'author': _text(row['author']),
    'creatorId': creatorId,
    'cover': row['cover'] == null ? null : _text(row['cover']),
  };
  // Use the same artwork allowlist as normal library imports.
  if (track['cover'] != null && Track.fromJson(track).cover == null) {
    track['cover'] = null;
  }
  return track;
}

String _portableProvenance(String value, bool exporting) {
  final data = _map(jsonDecode(value));
  final source = _map(data['source']);
  _text(source['id'], empty: false);
  if (source['creatorId'] != null) _text(source['creatorId'], empty: false);
  if (source['page'] != null) _number(source['page']);
  final tracks = data['tracks'];
  final excluded = data['excluded'];
  if (tracks is! List ||
      tracks.length > 500 ||
      excluded is! List ||
      excluded.length > 5000 ||
      excluded.toSet().length != excluded.length) {
    invalidBackup();
  }
  final identities = <String>{};
  for (final identity in excluded) {
    final text = _text(identity, empty: false);
    if (!RegExp(r'^bilibili:BV[0-9A-Za-z]{10}:[1-9]\d*$').hasMatch(text)) {
      invalidBackup();
    }
    identities.add(text);
  }
  try {
    return jsonEncode(
      AlbumProvenance(
        source: AlbumSourceIdentity.fromJson(source),
        tracks: [
          for (final track in tracks)
            Track.fromJson(_portableTrack(track, exporting)),
        ],
        title: data['title'] == null ? null : _text(data['title']),
        cover: data['cover'] == null
            ? null
            : CoverUri.parse(_text(data['cover'])),
        excluded: identities,
      ).toJson(),
    );
  } on AppFailure {
    invalidBackup();
  }
}

BackupTables validateTables(
  Object? value, {
  bool exporting = false,
  int version = 2,
}) {
  if (version != 1 && version != 2) invalidBackup();
  final columns = version == 1
      ? {
          for (final entry in backupColumns.entries)
            if (entry.key != 'favorite_creators')
              entry.key: {
                for (final column in entry.value.entries)
                  if (column.key != 'provenance') column.key: column.value,
              },
        }
      : backupColumns;
  final tables = _map(value);
  if (tables.length != columns.length ||
      !tables.keys.every(columns.containsKey)) {
    invalidBackup();
  }
  final result = <String, List<Map<String, Object?>>>{};
  for (final table in columns.entries) {
    final rows = tables[table.key];
    if (rows is! List || rows.length > backupRowLimit(table.key)) {
      invalidBackup();
    }
    result[table.key] = [
      for (final value in rows)
        (() {
          final row = _map(value);
          if (row.length != table.value.length ||
              !row.keys.every(table.value.containsKey)) {
            invalidBackup();
          }
          for (final column in table.value.entries) {
            final cell = row[column.key];
            if (cell == null && column.value.endsWith('?')) continue;
            if (column.value.startsWith('i')) {
              _number(cell);
              if (column.key == 'played_at' &&
                  (cell as int) > 253402300799999) {
                invalidBackup();
              }
            } else if (column.key == 'tracks' || column.key == 'provenance') {
              if (cell is! String || cell.length > maxBackupBytes) {
                invalidBackup();
              }
            } else {
              _text(cell);
            }
          }
          final clean = Map<String, Object?>.from(row);
          if (table.key == 'albums' && row['id'] == Album.likeId) {
            if (row['title'] != Album.like.title || row['provenance'] != null) {
              invalidBackup();
            }
          }
          if (table.key == 'favorite_creators') {
            final id = row['id'] as String;
            final name = row['name'] as String;
            if (!RegExp(r'^[1-9]\d*$').hasMatch(id) ||
                name.trim().isEmpty ||
                name.length > 500) {
              invalidBackup();
            }
            clean['avatar'] = CoverUri.parse(row['avatar'])?.toString();
          }
          if (row['provenance'] case final String provenance) {
            clean['provenance'] = _portableProvenance(provenance, exporting);
          }
          if (table.key == 'settings' && row['key'] != 'lastTrack') {
            invalidBackup();
          }
          if (table.key == 'album_modes' &&
              !['sequential', 'listLoop', 'shuffle'].contains(row['mode'])) {
            invalidBackup();
          }
          if (table.key == 'album_history' &&
              row['available'] != 0 &&
              row['available'] != 1) {
            invalidBackup();
          }
          if (row.containsKey('tracks')) {
            final tracks = jsonDecode(row['tracks'] as String);
            if (tracks is! List || tracks.length > 500) invalidBackup();
            final portable = [
              for (final track in tracks) _portableTrack(track, exporting),
            ];
            if (portable.map((t) => t['id']).toSet().length !=
                portable.length) {
              invalidBackup();
            }
            clean['tracks'] = jsonEncode(portable);
          }
          if (row.containsKey('track_json')) {
            final track = _portableTrack(
              jsonDecode(row['track_json'] as String),
              exporting,
            );
            if (row.containsKey('track_id') && row['track_id'] != track['id']) {
              invalidBackup();
            }
            clean['track_json'] = jsonEncode(track);
          }
          return clean;
        })(),
    ];
  }
  final ids = result['albums']!.map((r) => r['id']).toSet();
  if (ids.where((id) => id != Album.likeId).length > 200) invalidBackup();
  if (ids.length != result['albums']!.length) invalidBackup();
  for (final table in result.entries) {
    final keys = <String>{};
    for (final row in table.value) {
      if (row['album_id'] != null && !ids.contains(row['album_id'])) {
        invalidBackup();
      }
      final key = switch (table.key) {
        'albums' ||
        'favorite_creators' ||
        'bookmarks' ||
        'playback_history' => '${row['id']}',
        'album_positions' => jsonEncode([row['album_id'], row['track_id']]),
        'album_history' || 'album_modes' => '${row['album_id']}',
        'settings' => '${row['key']}',
        _ => '${row['track_id']}',
      };
      if (!keys.add(key)) invalidBackup();
    }
  }
  return result;
}

class DecodedBackup {
  const DecodedBackup(this.tables, this.preview);
  final BackupTables tables;
  final BackupPreview preview;
}

DecodedBackup decodeBackup(Uint8List bytes) {
  if (bytes.length > maxBackupBytes) invalidBackup();
  try {
    final envelope = _map(jsonDecode(utf8.decode(bytes)));
    final payload = envelope['payload'];
    final version = envelope['version'];
    if (envelope['format'] != 'bplayer-backup' ||
        version is! int ||
        (version != 1 && version != 2) ||
        payload is! String ||
        sha256.convert(utf8.encode(payload)).toString() != envelope['sha256']) {
      invalidBackup();
    }
    final data = _map(jsonDecode(payload));
    final time = DateTime.tryParse(_text(data['createdAt']));
    if (time == null || !time.isUtc) invalidBackup();
    final tables = validateTables(data['tables'], version: version);
    var chapters = 0;
    var local = 0;
    for (final album in tables['albums']!) {
      final tracks = jsonDecode(album['tracks'] as String) as List;
      chapters += tracks.length;
      local += tracks.where((t) => (t as Map)['kind'] == 'local').length;
    }
    return DecodedBackup(
      tables,
      BackupPreview(
        createdAt: time,
        albums: tables['albums']!.length,
        chapters: chapters,
        localChapters: local,
      ),
    );
  } on FormatException {
    invalidBackup();
  } on TypeError {
    invalidBackup();
  } on ArgumentError {
    invalidBackup();
  }
}

BackupArtifact encodeBackup(
  BackupTables tables,
  DateTime createdAt, {
  int version = 2,
}) {
  final payload = jsonEncode({
    'createdAt': createdAt.toUtc().toIso8601String(),
    'tables': validateTables(tables, exporting: true, version: version),
  });
  final bytes = Uint8List.fromList(
    utf8.encode(
      jsonEncode({
        'format': 'bplayer-backup',
        'version': version,
        'sha256': sha256.convert(utf8.encode(payload)).toString(),
        'payload': payload,
      }),
    ),
  );
  final decoded = decodeBackup(bytes);
  final id = createdAt.toUtc().microsecondsSinceEpoch;
  return BackupArtifact('bplayer-$id$backupExtension', bytes, decoded.preview);
}
