import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/backup.dart';
import '../../core/models.dart';
import 'backup_codec.dart';

Future<String> _encodeTables(BackupTables tables) =>
    Isolate.run(() => jsonEncode(tables));

class SqliteBackupStore implements BackupStore {
  SqliteBackupStore(this.database, this.directory);
  final Database database;
  final Directory directory;
  File get _pending => File('${directory.path}/pending-restore.bplayer-backup');

  Future<BackupTables> _read(DatabaseExecutor db) async {
    final tables = <String, List<Map<String, Object?>>>{};
    var estimatedBytes = 0;
    for (final table in backupColumns.entries) {
      final lengths = table.value.keys
          .map((column) => 'coalesce(length(CAST($column AS BLOB)), 0)')
          .join(' + ');
      final size = (await db.rawQuery(
        'SELECT count(*) AS n, coalesce(sum($lengths), 0) AS bytes '
        'FROM ${table.key}${table.key == 'settings' ? " WHERE key = 'lastTrack'" : ""}',
      )).single;
      final count = size['n'] as int;
      estimatedBytes +=
          (size['bytes'] as int) + count * table.value.length * 32;
      if (count > backupRowLimit(table.key) ||
          estimatedBytes > maxBackupBytes) {
        throw const AppFailure.localized(MessageKey.backupTooLarge);
      }
      final rows = await db.query(
        table.key,
        columns: table.value.keys.toList(),
        where: table.key == 'settings' ? 'key = ?' : null,
        whereArgs: table.key == 'settings' ? ['lastTrack'] : null,
        orderBy: table.key == 'albums' || table.key == 'favorite_creators'
            ? 'rowid ASC'
            : null,
        limit: backupRowLimit(table.key) + 1,
      );
      if (rows.length > backupRowLimit(table.key)) {
        throw const AppFailure.localized(MessageKey.backupTooLarge);
      }
      tables[table.key] = rows;
    }
    return tables;
  }

  @override
  Future<BackupArtifact> create() async {
    final tables = await database.transaction(_read);
    final time = DateTime.now().toUtc();
    return Isolate.run(() => encodeBackup(tables, time));
  }

  @override
  Future<BackupPreview> inspect(Uint8List bytes) =>
      Isolate.run(() => decodeBackup(bytes).preview);

  @override
  Future<void> stageRestore(Uint8List bytes) async {
    await inspect(bytes);
    if (await _pending.exists()) {
      throw const AppFailure.localized(MessageKey.backupRestorePending);
    }
    await directory.create(recursive: true);
    final temporary = File('${_pending.path}.tmp');
    try {
      final nonce = base64UrlEncode(
        List<int>.generate(16, (_) => Random.secure().nextInt(256)),
      );
      final staged = await Isolate.run(() {
        final envelope = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
        envelope['restoreRequestId'] = nonce;
        final output = Uint8List.fromList(utf8.encode(jsonEncode(envelope)));
        decodeBackup(output);
        return output;
      });
      await temporary.writeAsBytes(staged, flush: true);
      await temporary.rename(_pending.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  @override
  Future<bool> hasPendingRestore() => _pending.exists();

  @override
  Future<void> cancelRestore() async {
    if (await _pending.exists()) await _pending.delete();
  }

  Future<void> applyPendingRestore() async {
    if (!await _pending.exists()) return;
    if (await _pending.length() > maxBackupBytes) invalidBackup();
    final bytes = await _pending.readAsBytes();
    final decoded = await Isolate.run(() => decodeBackup(bytes));
    final id = await Isolate.run(() => sha256.convert(bytes).toString());
    // The marker and rollback are committed with the replacement. A crash
    // before deleting the pending file must not overwrite the rollback.
    await database.transaction((txn) async {
      await txn.execute(
        'CREATE TABLE IF NOT EXISTS backup_recovery '
        '(id INTEGER PRIMARY KEY, applied TEXT NOT NULL, original TEXT NOT NULL)',
      );
      final previous = await txn.query('backup_recovery', where: 'id = 1');
      if (previous.isNotEmpty && previous.single['applied'] == id) return;
      final originalTables = await _read(txn);
      final original = await _encodeTables(originalTables);
      await txn.insert('backup_recovery', {
        'id': 1,
        'applied': id,
        'original': original,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      for (final table in decoded.tables.keys) {
        if (table == 'settings') {
          await txn.delete(table, where: 'key = ?', whereArgs: ['lastTrack']);
        } else {
          await txn.delete(table);
        }
        final batch = txn.batch();
        for (final row in decoded.tables[table]!) {
          batch.insert(table, row);
        }
        await batch.commit(noResult: true);
      }
      // Old offline files stay device-local; never associate them with IDs
      // supplied by an imported archive.
      await txn.delete('offline');
    });
    await _pending.delete();
  }

  @override
  Future<BackupArtifact?> rollbackBackup() async {
    final exists = await database.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'backup_recovery'",
    );
    if (exists.isEmpty) return null;
    final rows = await database.query('backup_recovery', where: 'id = 1');
    if (rows.isEmpty) return null;
    final original = rows.single['original'] as String;
    return Isolate.run(() {
      final raw = jsonDecode(original) as Map<String, dynamic>;
      final version = raw.containsKey('favorite_creators') ? 2 : 1;
      final tables = validateTables(raw, exporting: true, version: version);
      return encodeBackup(tables, DateTime.now().toUtc(), version: version);
    });
  }
}
