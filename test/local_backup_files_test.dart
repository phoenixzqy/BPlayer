import 'dart:io';
import 'dart:typed_data';

import 'package:bplayer/core/backup.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/backup/local_backup_files.dart';
import 'package:flutter_test/flutter_test.dart';

class _Dialog implements BackupFileDialog {
  String? saveDirectory;
  String? openDirectory;
  BackupInputFile? input;

  @override
  Future<bool> save(
    BackupArtifact artifact, {
    required String? initialDirectory,
  }) async {
    saveDirectory = initialDirectory;
    return true;
  }

  @override
  Future<BackupInputFile?> open({required String? initialDirectory}) async {
    openDirectory = initialDirectory;
    return input;
  }
}

class _Input implements BackupInputFile {
  _Input(this.chunks, {this.reportedLength});

  final List<Uint8List> chunks;
  final int? reportedLength;

  @override
  Future<int?> length() async => reportedLength;

  @override
  Stream<Uint8List> read() => Stream.fromIterable(chunks);
}

void main() {
  final artifact = BackupArtifact(
    'bplayer-test.json',
    Uint8List.fromList([1, 2, 3]),
    BackupPreview(
      createdAt: DateTime.utc(2026),
      albums: 1,
      chapters: 2,
      localChapters: 0,
    ),
  );

  test('export and import start in Downloads', () async {
    final dialog = _Dialog()
      ..input = _Input([
        Uint8List.fromList([1, 2, 3]),
      ], reportedLength: 3);
    final files = LocalBackupFiles(
      downloadsDirectory: () async => Directory('user-downloads'),
      dialog: dialog,
    );

    expect(await files.save(artifact), isTrue);
    expect(await files.open(), [1, 2, 3]);
    expect(dialog.saveDirectory, endsWith('user-downloads'));
    expect(dialog.openDirectory, endsWith('user-downloads'));
  });

  test('content URI streams stay bounded when size is unavailable', () async {
    final dialog = _Dialog()
      ..input = _Input([
        Uint8List(maxBackupBytes),
        Uint8List.fromList([1]),
      ]);
    final files = LocalBackupFiles(
      downloadsDirectory: () async => null,
      dialog: dialog,
    );

    await expectLater(
      files.open(),
      throwsA(
        isA<AppFailure>().having(
          (failure) => failure.presentation.key,
          'message',
          MessageKey.backupTooLarge,
        ),
      ),
    );
  });
}
