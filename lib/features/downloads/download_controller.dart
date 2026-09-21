import 'dart:io';
import 'dart:async';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../core/contracts.dart';
import '../../core/cache.dart';
import '../../core/downloads.dart';
import '../../core/models.dart';

enum DownloadState { copying, ready, cancelled, failed, paused }

class DownloadItem {
  const DownloadItem(
    this.track,
    this.state, {
    this.bytes = 0,
    this.total = 0,
    this.errorMessage,
    this.orphan = false,
    this.resumable = false,
  });
  final Track track;
  final DownloadState state;
  final int bytes;
  final int total;
  final AppMessage? errorMessage;
  String? get error => errorMessage?.message;
  final bool orphan;
  final bool resumable;
}

class DownloadController extends ChangeNotifier {
  DownloadController(
    this.repository,
    this.resolver,
    this.directory, {
    this.remoteStore,
    this.isInUse,
    this.downloadResolver,
  });
  final LibraryRepository repository;
  final PlaybackResolver resolver;
  final Directory directory;
  final RemoteDownloadStore? remoteStore;
  final bool Function(String trackId)? isInUse;
  final AuthorizedAudioDownloadResolver? downloadResolver;
  static const _localAudioExtensions = {
    '.wav',
    '.mp3',
    '.m4a',
    '.flac',
    '.ogg',
    '.aac',
    '.opus',
  };
  static bool _supportsLocalAudio(String path) =>
      _localAudioExtensions.contains(p.extension(path).toLowerCase());
  bool canSaveAudio(Track track) => switch (track.kind) {
    SourceKind.local => _supportsLocalAudio(track.source),
    SourceKind.demo => true,
    SourceKind.bilibili =>
      remoteStore != null &&
          (downloadResolver?.supportsAudioDownload(track) ?? false),
  };

  Future<PlaybackSource> _resolveDownload(Track track) =>
      track.kind == SourceKind.bilibili
      ? downloadResolver!.resolveAudioDownload(
          track,
          cancellation: _remoteCancellation,
        )
      : resolver.resolve(track);
  static const quota = 1024 * 1024 * 1024;
  final Map<String, DownloadItem> items = {};
  bool _busy = false;
  bool _maintaining = false;
  bool _cancelled = false;
  bool _closing = false;
  Completer<void>? _activeDone;
  DownloadCancellation? _remoteCancellation;
  bool get busy => _busy || _maintaining;
  bool get transferring => _busy;
  Future<void> restore(List<Album> albums) async {
    await directory.create(recursive: true);
    final recovered = await remoteStore?.recover() ?? <RecoveredDownload>[];
    if (remoteStore == null) {
      await for (final file in directory.list()) {
        if (file is File && p.extension(file.path) == '.part') {
          await file.delete();
        }
      }
    }
    final tracks = {
      for (final album in albums)
        for (final track in album.tracks) track.id: track,
    };
    for (final entry in (await repository.offlineFiles()).entries) {
      final file = File(entry.value);
      final track =
          tracks[entry.key] ??
          Track(
            id: entry.key,
            title: '',
            kind: SourceKind.local,
            source: entry.value,
          );
      if (await file.exists()) {
        items[entry.key] = DownloadItem(
          track,
          DownloadState.ready,
          bytes: await file.length(),
          orphan: !tracks.containsKey(entry.key),
        );
      } else if (!await file.exists()) {
        await repository.setOfflinePath(entry.key, null);
      }
    }
    for (final item in recovered) {
      if (item.completedPath != null) {
        await repository.setOfflinePath(item.track.id, item.completedPath);
        await remoteStore!.acknowledge(item.track.id);
      }
      items[item.track.id] = DownloadItem(
        item.track,
        item.completedPath == null ? DownloadState.paused : DownloadState.ready,
        bytes: item.bytes,
        total: item.total,
        resumable: item.completedPath == null,
      );
    }
    notifyListeners();
  }

  Future<void> save(Track track) async {
    if (!items.containsKey(track.id) && items.length >= 200) {
      throw const AppFailure.localized(MessageKey.offlineListLimit);
    }
    if (!canSaveAudio(track)) {
      throw AppFailure.localized(
        track.kind == SourceKind.local
            ? MessageKey.unsupportedContainer
            : MessageKey.offlineUnsupported,
      );
    }
    if (busy || _closing) {
      throw const AppFailure.localized(MessageKey.downloadBusy);
    }
    _busy = true;
    _activeDone = Completer<void>();
    _cancelled = false;
    _remoteCancellation = DownloadCancellation();
    File? partial;
    try {
      final source = await _resolveDownload(track);
      if (_cancelled) {
        final previous = items[track.id];
        items[track.id] = DownloadItem(
          track,
          DownloadState.cancelled,
          bytes: previous?.bytes ?? 0,
          total: previous?.total ?? 0,
          resumable: previous?.resumable ?? false,
        );
        return;
      }
      final uri = Uri.tryParse(source.uri);
      if (uri?.scheme == 'https' || uri?.scheme == 'http') {
        await _saveRemote(track, source);
        return;
      }
      final input = File(source.uri);
      final length = await input.length();
      var used = 0;
      await directory.create(recursive: true);
      await for (final entry in directory.list()) {
        if (entry is File) used += await entry.length();
      }
      if (length == 0 || used + length > quota) {
        throw const AppFailure.localized(MessageKey.storageLimit);
      }
      final extension = p.extension(input.path).toLowerCase();
      if (!_supportsLocalAudio(input.path)) {
        throw const AppFailure.localized(MessageKey.unsupportedContainer);
      }
      final name = sha256.convert(utf8.encode(track.id)).toString();
      final destination = File(p.join(directory.path, '$name$extension'));
      partial = File('${destination.path}.part');
      final sink = partial.openWrite();
      var copied = 0;
      var lastNotify = DateTime.now();
      items[track.id] = DownloadItem(
        track,
        DownloadState.copying,
        total: length,
      );
      notifyListeners();
      try {
        await for (final chunk in input.openRead()) {
          if (_cancelled) break;
          sink.add(chunk);
          copied += chunk.length;
          if (DateTime.now().difference(lastNotify).inMilliseconds >= 200) {
            await sink.flush();
            items[track.id] = DownloadItem(
              track,
              DownloadState.copying,
              total: length,
              bytes: copied,
            );
            notifyListeners();
            lastNotify = DateTime.now();
          }
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      if (_cancelled) {
        await partial.delete();
        items[track.id] = DownloadItem(track, DownloadState.cancelled);
      } else {
        if (await partial.length() != length ||
            await sha256.bind(partial.openRead()).first !=
                await sha256.bind(input.openRead()).first) {
          throw const AppFailure.localized(MessageKey.fileChanged);
        }
        await partial.rename(destination.path);
        await repository.setOfflinePath(track.id, destination.path);
        items[track.id] = DownloadItem(
          track,
          DownloadState.ready,
          bytes: length,
          total: length,
        );
      }
    } catch (e) {
      if (partial != null && await partial.exists()) await partial.delete();
      items[track.id] = DownloadItem(
        track,
        _cancelled ? DownloadState.cancelled : DownloadState.failed,
        errorMessage: _cancelled
            ? null
            : e is AppFailure
            ? e.presentation
            : const AppMessage(MessageKey.saveAudioFailed),
        resumable: e is DownloadTransferFailure && e.resumable,
        bytes: e is DownloadTransferFailure ? e.bytes : 0,
        total: e is DownloadTransferFailure ? e.total : 0,
      );
    } finally {
      _busy = false;
      _activeDone?.complete();
      _activeDone = null;
      _remoteCancellation = null;
      if (!_closing) notifyListeners();
    }
  }

  Future<void> _saveRemote(Track track, PlaybackSource source) async {
    final store = remoteStore;
    if (store == null || source.downloadGrant == null) {
      throw const AppFailure.localized(MessageKey.downloadUnauthorized);
    }
    items[track.id] = DownloadItem(
      track,
      DownloadState.copying,
      total: source.downloadGrant!.bytes ?? 0,
    );
    notifyListeners();
    final result = await store.download(track, source, _remoteCancellation!, (
      bytes,
      total,
    ) {
      items[track.id] = DownloadItem(
        track,
        DownloadState.copying,
        bytes: bytes,
        total: total,
      );
      notifyListeners();
    }, refreshSource: () => _resolveDownload(track));
    if (result.completedPath != null) {
      await repository.setOfflinePath(track.id, result.completedPath);
      await store.acknowledge(track.id);
    }
    items[track.id] = DownloadItem(
      track,
      result.completedPath != null
          ? DownloadState.ready
          : DownloadState.cancelled,
      bytes: result.bytes,
      total: result.total,
      resumable: result.completedPath == null && result.bytes > 0,
    );
  }

  void cancel() {
    _cancelled = true;
    _remoteCancellation?.cancel();
  }

  Future<void> shutdown() async {
    _closing = true;
    cancel();
    await _activeDone?.future;
  }

  Future<void> remove(String trackId) async {
    if (busy || _closing) {
      throw const AppFailure.localized(MessageKey.waitForCopy);
    }
    if (isInUse?.call(trackId) ?? false) {
      throw const AppFailure.localized(MessageKey.cacheAudioInUse);
    }
    _maintaining = true;
    _activeDone = Completer<void>();
    try {
      final path = await repository.offlinePath(trackId);
      if (path != null) {
        final expected = sha256.convert(utf8.encode(trackId)).toString();
        final absolute = p.normalize(File(path).absolute.path);
        if (p.dirname(absolute) != p.normalize(directory.absolute.path) ||
            !_completedName.hasMatch(p.basename(absolute)) ||
            !p.basename(absolute).startsWith(expected)) {
          throw const AppFailure.localized(MessageKey.cacheUnsafePath);
        }
        if (await FileSystemEntity.type(path, followLinks: false) ==
            FileSystemEntityType.file) {
          if (isInUse?.call(trackId) ?? false) {
            throw const AppFailure.localized(MessageKey.cacheAudioInUse);
          }
          await File(path).delete();
        }
      }
      await remoteStore?.remove(trackId);
      await repository.setOfflinePath(trackId, null);
      items.remove(trackId);
    } finally {
      _maintaining = false;
      _activeDone?.complete();
      _activeDone = null;
      if (!_closing) notifyListeners();
    }
  }

  static final _completedName = RegExp(
    r'^[a-f0-9]{64}\.(wav|mp3|m4a|flac|ogg|aac|opus)$',
  );
  static final _incompleteName = RegExp(
    r'^[a-f0-9]{64}\.((wav|mp3|m4a|flac|ogg|aac|opus)\.part|resume\.json(\.new)?)$',
  );

  Future<CacheUsage> storageUsage() async {
    var offline = 0;
    var incomplete = 0;
    if (await directory.exists()) {
      await for (final entry in directory.list(followLinks: false)) {
        if (entry is! File) continue;
        final name = p.basename(entry.path);
        if (_completedName.hasMatch(name)) {
          offline += await entry.length();
        } else if (_incompleteName.hasMatch(name)) {
          incomplete += await entry.length();
        }
      }
    }
    return CacheUsage(offlineBytes: offline, incompleteBytes: incomplete);
  }

  Future<void> clearIncomplete() async {
    if (busy || _closing) {
      throw const AppFailure.localized(MessageKey.waitForCopy);
    }
    _maintaining = true;
    _activeDone = Completer<void>();
    notifyListeners();
    try {
      if (await directory.exists()) {
        await for (final entry in directory.list(followLinks: false)) {
          if (entry is File &&
              _incompleteName.hasMatch(p.basename(entry.path))) {
            await entry.delete();
          }
        }
      }
      items.removeWhere((_, item) => item.state != DownloadState.ready);
    } finally {
      _maintaining = false;
      _activeDone?.complete();
      _activeDone = null;
      if (!_closing) notifyListeners();
    }
  }
}
