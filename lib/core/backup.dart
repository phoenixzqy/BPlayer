import 'dart:typed_data';

enum CloudDrive { google, oneDrive, baidu }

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

class CloudFolder {
  const CloudFolder(this.id, this.name);
  final String id;
  final String name;
}

class CloudBackupFile {
  const CloudBackupFile(this.id, this.name, this.size);
  final String id;
  final String name;
  final int size;
}

class CloudListing {
  const CloudListing({
    this.folders = const [],
    this.backups = const [],
    this.nextPage,
  });
  final List<CloudFolder> folders;
  final List<CloudBackupFile> backups;
  final String? nextPage;
}

abstract interface class CloudBackupProvider {
  CloudDrive get drive;
  bool get configured;
  Future<bool> isConnected();
  Future<void> connect();
  Future<void> disconnect();
  Future<CloudFolder> root();
  Future<CloudListing> list(CloudFolder folder, {String? page});
  Future<CloudFolder> createFolder(CloudFolder parent, String name);
  Future<void> upload(CloudFolder folder, BackupArtifact backup);
  Future<Uint8List> download(CloudBackupFile backup);
  void cancel();
  void dispose();
}

abstract interface class BackupFilePicker {
  Future<void> save(BackupArtifact artifact);
  Future<Uint8List?> open();
}

const maxBackupBytes = 32 * 1024 * 1024;
const backupExtension = '.bplayer-backup';
