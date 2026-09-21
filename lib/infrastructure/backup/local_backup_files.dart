import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/backup.dart';
import '../../core/models.dart';

abstract interface class BackupFileDialog {
  Future<bool> save(
    BackupArtifact artifact, {
    required String? initialDirectory,
  });
  Future<BackupInputFile?> open({required String? initialDirectory});
}

abstract interface class BackupInputFile {
  Future<int?> length();
  Stream<Uint8List> read();
}

class LocalBackupFiles implements BackupFilePicker {
  LocalBackupFiles({
    Future<Directory?> Function()? downloadsDirectory,
    BackupFileDialog? dialog,
  }) : _downloadsDirectory = downloadsDirectory ?? getDownloadsDirectory,
       _dialog = dialog ?? const _PlatformBackupFileDialog();

  final Future<Directory?> Function() _downloadsDirectory;
  final BackupFileDialog _dialog;

  Future<String?> _initialDirectory() async =>
      (await _downloadsDirectory())?.path;

  @override
  Future<bool> save(BackupArtifact artifact) async =>
      _dialog.save(artifact, initialDirectory: await _initialDirectory());

  @override
  Future<Uint8List?> open() async {
    final file = await _dialog.open(
      initialDirectory: await _initialDirectory(),
    );
    if (file == null) return null;
    final length = await file.length();
    if (length != null && length > maxBackupBytes) {
      throw const AppFailure.localized(MessageKey.backupTooLarge);
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in file.read()) {
      if (builder.length + chunk.length > maxBackupBytes) {
        throw const AppFailure.localized(MessageKey.backupTooLarge);
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }
}

class _PlatformBackupFileDialog implements BackupFileDialog {
  const _PlatformBackupFileDialog();

  @override
  Future<bool> save(
    BackupArtifact artifact, {
    required String? initialDirectory,
  }) async =>
      await FilePicker.saveFile(
        fileName: artifact.name,
        bytes: artifact.bytes,
        mimeType: 'application/json',
        initialDirectory: initialDirectory,
        type: FileType.custom,
        allowedExtensions: ['json'],
      ) !=
      null;

  @override
  Future<BackupInputFile?> open({required String? initialDirectory}) async {
    final files = await FilePicker.pickFiles(
      initialDirectory: initialDirectory,
      type: FileType.custom,
      allowedExtensions: ['json', 'bplayer-backup'],
    );
    return files.isEmpty ? null : _PlatformBackupInputFile(files.single);
  }
}

class _PlatformBackupInputFile implements BackupInputFile {
  const _PlatformBackupInputFile(this.file);

  final PlatformFile file;

  @override
  Future<int?> length() => file.length();

  @override
  Stream<Uint8List> read() => file.readAsByteStream();
}
