import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../../core/backup.dart';
import '../../core/models.dart';

class LocalBackupFiles implements BackupFilePicker {
  @override
  Future<void> save(BackupArtifact artifact) async {
    final path = await FilePicker.saveFile(
      fileName: artifact.name,
      type: FileType.custom,
      allowedExtensions: ['bplayer-backup'],
      bytes: artifact.bytes,
    );
    if (path == null) {
      throw const AppFailure.localized(MessageKey.backupCancelled);
    }
  }

  @override
  Future<Uint8List?> open() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['bplayer-backup'],
    );
    if (files.isEmpty) return null;
    final path = files.single.path;
    if (path == null) {
      throw const AppFailure.localized(MessageKey.backupInvalid);
    }
    final file = File(path);
    if (await file.length() > maxBackupBytes) {
      throw const AppFailure.localized(MessageKey.backupTooLarge);
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in file.openRead()) {
      if (builder.length + chunk.length > maxBackupBytes) {
        throw const AppFailure.localized(MessageKey.backupTooLarge);
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }
}
