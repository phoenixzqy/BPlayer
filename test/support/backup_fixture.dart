import 'dart:typed_data';

import 'package:bplayer/core/backup.dart';
import 'package:bplayer/features/backup/backup_controller.dart';

class MemoryBackupStore implements BackupStore {
  final artifact = BackupArtifact(
    'bplayer-2026.json',
    Uint8List.fromList([1, 2, 3]),
    BackupPreview(
      createdAt: DateTime.utc(2026, 9, 21),
      albums: 2,
      chapters: 15,
      localChapters: 0,
    ),
  );
  bool pending = false;
  int restoreCount = 0;
  @override
  Future<BackupArtifact> create() async => artifact;
  @override
  Future<BackupPreview> inspect(Uint8List bytes) async => artifact.preview;
  @override
  Future<bool> hasPendingRestore() async => pending;
  @override
  Future<void> stageRestore(Uint8List bytes) async {
    pending = true;
    restoreCount++;
  }

  @override
  Future<void> cancelRestore() async {
    pending = false;
  }

  @override
  Future<BackupArtifact?> rollbackBackup() async => artifact;
}

class MemoryBackupFiles implements BackupFilePicker {
  BackupArtifact? saved;
  @override
  Future<bool> save(BackupArtifact artifact) async {
    saved = artifact;
    return true;
  }

  @override
  Future<Uint8List?> open() async => Uint8List.fromList([1, 2, 3]);
}

BackupController backupFixture({bool startupRestoreFailed = false}) =>
    BackupController(
      store: MemoryBackupStore(),
      files: MemoryBackupFiles(),
      persistPlayback: () async {},
      startupRestoreFailed: startupRestoreFailed,
    );
