import 'package:flutter/foundation.dart';

import '../../core/backup.dart';
import '../../core/models.dart';

class BackupController extends ChangeNotifier {
  BackupController({
    required this.store,
    required this.files,
    required this.providers,
    required this.persistPlayback,
    this.startupRestoreFailed = false,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  DateTime? _lastMaintenance;
  Future<void>? _maintenance;
  final _sessionFailures = <CloudDrive, AppMessage>{};
  final BackupStore store;
  final BackupFilePicker files;
  final List<CloudBackupProvider> providers;
  final Future<void> Function() persistPlayback;
  final bool startupRestoreFailed;
  CloudBackupProvider? provider;
  final List<CloudFolder> _parents = [];
  CloudFolder? folder;
  CloudFolder? destination;
  CloudListing listing = const CloudListing();
  final List<String?> _pages = [];
  String? _page;
  bool connected = false;
  bool busy = false;
  bool canCancel = false;
  bool pendingRestore = false;
  bool _closed = false;
  bool _cancelled = false;
  AppMessage? message;
  bool failed = false;
  Uint8List? _restoreBytes;
  BackupPreview? preview;
  bool get canGoUp => _parents.isNotEmpty;
  bool get canGoBack => _pages.isNotEmpty;
  String get folderPath => [
    ..._parents.map((f) => f.name),
    if (folder != null) folder!.name,
  ].where((s) => s.isNotEmpty).join(' / ');

  Future<void> _run(
    Future<void> Function() action, {
    bool cancellable = false,
  }) async {
    if (busy || _closed) return;
    busy = true;
    canCancel = cancellable;
    _cancelled = false;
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
      canCancel = false;
      if (!_closed) notifyListeners();
    }
  }

  void _checkActive() {
    if (_closed || _cancelled) {
      throw const AppFailure.localized(MessageKey.backupCancelled);
    }
  }

  Future<void> maintainSessions() {
    if (_closed || busy) return Future.value();
    final pending = _maintenance;
    if (pending != null) return pending;
    final now = _now();
    final last = _lastMaintenance;
    if (last != null &&
        !now.isBefore(last) &&
        now.difference(last) < const Duration(minutes: 15)) {
      return Future.value();
    }
    _lastMaintenance = now;
    final operation = _maintainSessions();
    _maintenance = operation;
    return operation.whenComplete(() {
      if (identical(_maintenance, operation)) _maintenance = null;
    });
  }

  Future<void> _maintainSessions() async {
    for (final value in providers) {
      if (_closed || busy) return;
      if (!value.configured) continue;
      try {
        final valid = await value.isConnected();
        if (_closed) return;
        final previousFailure = _sessionFailures.remove(value.drive);
        if (!busy && provider == value) {
          connected = valid;
          if (!valid) {
            folder = null;
            destination = null;
            listing = const CloudListing();
          }
          if (previousFailure != null && identical(message, previousFailure)) {
            message = null;
            failed = false;
          }
        }
      } catch (error) {
        if (_closed) return;
        final failure = error is AppFailure
            ? error.presentation
            : const AppMessage(MessageKey.backupFailed);
        if (failure.key == MessageKey.backupCancelled) continue;
        _sessionFailures[value.drive] = failure;
        if (!busy && provider == value) {
          if (failure.key == MessageKey.cloudSessionExpired) {
            connected = false;
            folder = null;
            destination = null;
            listing = const CloudListing();
          }
          message = failure;
          failed = true;
        }
      }
    }
    if (!_closed) notifyListeners();
  }

  Future<void> load() => _run(() async {
    pendingRestore = await store.hasPendingRestore();
    if (startupRestoreFailed && pendingRestore) {
      message = const AppMessage(MessageKey.backupRestoreFailed);
      failed = true;
    } else if (_sessionFailures.isNotEmpty) {
      message = _sessionFailures.values.first;
      failed = true;
    }
  });

  Future<void> select(CloudBackupProvider value) => _run(() async {
    discardPreview();
    provider = value;
    connected = false;
    folder = null;
    destination = null;
    listing = const CloudListing();
    _parents.clear();
    _pages.clear();
    _page = null;
    if (!value.configured) {
      throw const AppFailure.localized(MessageKey.cloudNotConfigured);
    }
    connected = await value.isConnected();
    if (connected) await _openRoot();
  }, cancellable: true);

  Future<void> _openRoot() async {
    final root = await provider!.root();
    _checkActive();
    folder = root;
    listing = const CloudListing();
    _parents.clear();
    _pages.clear();
    _page = null;
    final result = await provider!.list(root);
    _checkActive();
    listing = result;
  }

  Future<void> connect() => _run(() async {
    if (provider == null) return;
    destination = null;
    connected = false;
    folder = null;
    listing = const CloudListing();
    _parents.clear();
    _pages.clear();
    await provider!.connect();
    _checkActive();
    connected = true;
    await _openRoot();
  }, cancellable: true);

  Future<void> disconnect() => _run(() async {
    await provider?.disconnect();
    connected = false;
    folder = null;
    destination = null;
    listing = const CloudListing();
    _parents.clear();
    _pages.clear();
    discardPreview();
  });

  Future<void> enter(CloudFolder value) => _run(() async {
    if (_parents.length >= 32) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    final result = await provider!.list(value);
    _checkActive();
    if (folder != null) _parents.add(folder!);
    folder = value;
    listing = result;
    _pages.clear();
    _page = null;
  }, cancellable: true);

  Future<void> up() => _run(() async {
    if (_parents.isEmpty) return;
    final parent = _parents.last;
    final result = await provider!.list(parent);
    _checkActive();
    _parents.removeLast();
    folder = parent;
    listing = result;
    _pages.clear();
    _page = null;
  }, cancellable: true);

  Future<void> refresh() => _run(() async {
    if (folder == null) return;
    final result = await provider!.list(folder!);
    _checkActive();
    listing = result;
    _pages.clear();
    _page = null;
  }, cancellable: true);

  Future<void> page({required bool forward}) => _run(() async {
    if (folder == null ||
        (forward ? listing.nextPage == null : _pages.isEmpty)) {
      return;
    }
    if (forward && _pages.length >= 1000) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    final next = forward ? listing.nextPage : _pages.last;
    final result = await provider!.list(folder!, page: next);
    _checkActive();
    if (forward) {
      _pages.add(_page);
    } else {
      _pages.removeLast();
    }
    _page = next;
    listing = result;
  }, cancellable: true);

  void useFolder() {
    if (busy || folder == null) return;
    destination = folder;
    notifyListeners();
  }

  Future<void> createFolder(String name) => _run(() async {
    if (folder == null) return;
    final created = await provider!.createFolder(folder!, name);
    _checkActive();
    final result = await provider!.list(created);
    _checkActive();
    _parents.add(folder!);
    folder = created;
    destination = created;
    listing = result;
    _pages.clear();
    _page = null;
  }, cancellable: true);

  Future<void> upload() => _run(() async {
    if (destination == null || provider == null) return;
    await persistPlayback();
    final artifact = await store.create();
    _checkActive();
    await provider!.upload(destination!, artifact);
    _checkActive();
    message = const AppMessage(MessageKey.backupSaved);
  }, cancellable: true);

  Future<void> exportFile({bool rollback = false}) => _run(() async {
    await persistPlayback();
    final artifact = rollback
        ? await store.rollbackBackup()
        : await store.create();
    if (artifact == null) {
      throw const AppFailure.localized(MessageKey.backupRollbackMissing);
    }
    _checkActive();
    await files.save(artifact);
    message = const AppMessage(MessageKey.backupSaved);
  });

  Future<void> previewFile([CloudBackupFile? remote]) => _run(() async {
    discardPreview();
    if (pendingRestore) {
      throw const AppFailure.localized(MessageKey.backupRestorePending);
    }
    final bytes = remote == null
        ? await files.open()
        : await provider!.download(remote);
    _checkActive();
    if (bytes == null) return;
    final inspected = await store.inspect(bytes);
    _checkActive();
    _restoreBytes = bytes;
    preview = inspected;
  }, cancellable: remote != null);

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
  void cancel() {
    if (!canCancel) return;
    _cancelled = true;
    provider?.cancel();
  }

  @override
  void dispose() {
    _closed = true;
    discardPreview();
    for (final provider in providers) {
      provider.dispose();
    }
    super.dispose();
  }
}
