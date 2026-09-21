import 'dart:typed_data';

class BackupPreview {
  const BackupPreview({
    required this.createdAt,
    required this.albums,
    required this.chapters,
    required this.localChapters,
  });
  final DateTime createdAt;
  final int albums;
  final int chapters;
  final int localChapters;
}

class BackupArtifact {
  const BackupArtifact(this.name, this.bytes, this.preview);
  final String name;
  final Uint8List bytes;
  final BackupPreview preview;
}

abstract interface class BackupStore {
  Future<BackupArtifact> create();
  Future<BackupPreview> inspect(Uint8List bytes);
  Future<void> stageRestore(Uint8List bytes);
  Future<bool> hasPendingRestore();
  Future<void> cancelRestore();
  Future<BackupArtifact?> rollbackBackup();
}

abstract interface class BackupFilePicker {
  Future<bool> save(BackupArtifact artifact);
  Future<Uint8List?> open();
}

const maxBackupBytes = 32 * 1024 * 1024;
const backupExtension = '.json';
