import 'package:flutter/foundation.dart';

import '../../core/backup.dart';
import '../../core/models.dart';

class BackupController extends ChangeNotifier {
  BackupController({
    required this.store,
    required this.files,
    required this.persistPlayback,
    this.startupRestoreFailed = false,
  });

  final BackupStore store;
  final BackupFilePicker files;
  final Future<void> Function() persistPlayback;
  final bool startupRestoreFailed;
  bool busy = false;
  bool pendingRestore = false;
  bool _closed = false;
  AppMessage? message;
  bool failed = false;
  Uint8List? _restoreBytes;
  BackupPreview? preview;

  Future<void> _run(Future<void> Function() action) async {
    if (busy || _closed) return;
    busy = true;
    failed = false;
    message = null;
    notifyListeners();
    try {
      await action();
      _checkActive();
    } catch (error) {
      if (!_closed) {
        failed = true;
        message = error is AppFailure
            ? error.presentation
            : const AppMessage(MessageKey.backupFailed);
      }
    } finally {
      busy = false;
      if (!_closed) notifyListeners();
    }
  }

  void _checkActive() {
    if (_closed) {
      throw const AppFailure.localized(MessageKey.backupCancelled);
    }
  }

  Future<void> load() => _run(() async {
    pendingRestore = await store.hasPendingRestore();
    if (startupRestoreFailed && pendingRestore) {
      message = const AppMessage(MessageKey.backupRestoreFailed);
      failed = true;
    }
  });

  Future<void> exportFile({bool rollback = false}) => _run(() async {
    await persistPlayback();
    final artifact = rollback
        ? await store.rollbackBackup()
        : await store.create();
    if (artifact == null) {
      throw const AppFailure.localized(MessageKey.backupRollbackMissing);
    }
    _checkActive();
    if (await files.save(artifact)) {
      message = const AppMessage(MessageKey.backupSaved);
    }
  });

  Future<void> previewFile() => _run(() async {
    discardPreview();
    if (pendingRestore) {
      throw const AppFailure.localized(MessageKey.backupRestorePending);
    }
    final bytes = await files.open();
    _checkActive();
    if (bytes == null) return;
    final inspected = await store.inspect(bytes);
    _checkActive();
    _restoreBytes = bytes;
    preview = inspected;
  });

  void discardPreview() {
    _restoreBytes = null;
    preview = null;
  }

  Future<void> restore() => _run(() async {
    final bytes = _restoreBytes;
    if (bytes == null) return;
    await store.stageRestore(bytes);
    discardPreview();
    pendingRestore = true;
    message = const AppMessage(MessageKey.backupStaged);
  });

  Future<void> cancelRestore() => _run(() async {
    await store.cancelRestore();
    pendingRestore = false;
    message = const AppMessage(MessageKey.backupPendingCancelled);
  });

  @override
  void dispose() {
    _closed = true;
    discardPreview();
    super.dispose();
  }
}
