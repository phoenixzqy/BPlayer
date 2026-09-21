import 'dart:typed_data';

import 'package:bplayer/core/backup.dart';
import 'package:bplayer/features/backup/backup_controller.dart';

class MemoryBackupStore implements BackupStore {
  final artifact = BackupArtifact(
    'bplayer-2026.bplayer-backup',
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
  Future<void> save(BackupArtifact artifact) async {
    saved = artifact;
  }

  @override
  Future<Uint8List?> open() async => Uint8List.fromList([1, 2, 3]);
}

class MemoryCloudBackup implements CloudBackupProvider {
  MemoryCloudBackup(this.drive);
  @override
  final CloudDrive drive;
  @override
  bool configured = true;
  bool connected = false;
  bool cancelled = false;
  int uploads = 0;
  String? uploadedFolder;
  Object? error;
  @override
  Future<bool> isConnected() async => connected;
  @override
  Future<void> connect() async {
    connected = true;
  }

  @override
  Future<void> disconnect() async {
    connected = false;
  }

  @override
  Future<CloudFolder> root() async => const CloudFolder('root', '');
  @override
  Future<CloudListing> list(CloudFolder folder, {String? page}) async {
    if (error != null) throw error!;
    return CloudListing(
      folders: folder.id == 'root'
          ? const [CloudFolder('books', 'BPlayer Backups')]
          : [],
      backups: page == null
          ? const [
              CloudBackupFile(
                'one',
                'bplayer-2026-09-21.bplayer-backup',
                32768,
              ),
            ]
          : const [
              CloudBackupFile(
                'two',
                'bplayer-2026-09-20.bplayer-backup',
                32000,
              ),
            ],
      nextPage: page == null ? 'next' : null,
    );
  }

  @override
  Future<CloudFolder> createFolder(CloudFolder parent, String name) async =>
      CloudFolder('new', name);
  @override
  Future<void> upload(CloudFolder folder, BackupArtifact backup) async {
    uploads++;
    uploadedFolder = folder.id;
  }

  @override
  Future<Uint8List> download(CloudBackupFile backup) async =>
      Uint8List.fromList([1, 2, 3]);
  @override
  void cancel() {
    cancelled = true;
  }

  @override
  void dispose() {}
}

BackupController backupFixture({bool startupRestoreFailed = false}) =>
    BackupController(
      store: MemoryBackupStore(),
      files: MemoryBackupFiles(),
      providers: [
        for (final drive in CloudDrive.values) MemoryCloudBackup(drive),
      ],
      persistPlayback: () async {},
      startupRestoreFailed: startupRestoreFailed,
    );
