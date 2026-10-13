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
import '../../core/diagnostics.dart';
import '../../core/network_failure.dart';
import 'download_schedule.dart';

part 'download_controller_retry.dart';

enum DownloadState {
  queued,
  copying,
  ready,
  cancelled,
  failed,
  paused,
  waiting,
}

enum DownloadWaitReason { pacing, retry, cooldown }

class DownloadItem {
  const DownloadItem(
    this.track,
    this.state, {
    this.bytes = 0,
    this.total = 0,
    this.errorMessage,
    this.orphan = false,
    this.resumable = false,
    this.waitReason,
    this.waitSeconds = 0,
    this.attempt = 0,
  });
  final Track track;
  final DownloadState state;
  final int bytes;
  final int total;
  final AppMessage? errorMessage;
  String? get error => errorMessage?.message;
  final bool orphan;
  final bool resumable;
  final DownloadWaitReason? waitReason;
  final int waitSeconds;
  final int attempt;
}

class _QueuedDownload {
  _QueuedDownload(this.track);
  final Track track;
  final done = Completer<void>();
}

class DownloadController extends ChangeNotifier {
  DownloadController(
    this.repository,
    this.resolver,
    this.directory, {
    this.remoteStore,
    this.isInUse,
    this.downloadResolver,
    this.diagnostics,
    DownloadSchedule? schedule,
  }) : schedule = schedule ?? DownloadSchedule();
  final DiagnosticSink? diagnostics;
  final DownloadSchedule schedule;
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
  void _notify() => notifyListeners();
  final Map<String, DownloadItem> items = {};
  final List<_QueuedDownload> _queue = [];
  final Map<String, _QueuedDownload> _jobs = {};
  bool _busy = false;
  bool _draining = false;
  bool _maintaining = false;
  bool _cancelled = false;
  bool _closing = false;
  Completer<void>? _activeDone;
  Completer<void>? _drainDone;
  DownloadCancellation? _remoteCancellation;
  String? _activeTrackId;
  final Set<String> _pauseRequested = {};
  int _enqueueRevision = 0;
  int _lastEnqueuedCount = 0;
  final Set<String> _batchTrackIds = {};
  final Set<String> _batchSettledTrackIds = {};
  bool get busy => _busy || _queue.isNotEmpty || _maintaining;
  bool get transferring => _busy;
  int get queuedCount => _queue.length;
  int get enqueueRevision => _enqueueRevision;
  int get lastEnqueuedCount => _lastEnqueuedCount;
  int get batchCompletedCount => _batchSettledTrackIds.length;
  int get batchTotalCount => _batchTrackIds.length;
  bool get batchInProgress =>
      _batchTrackIds.isNotEmpty &&
      _batchSettledTrackIds.length < _batchTrackIds.length;
  bool canSaveAlbum(Album album) => album.tracks.any(
    (track) =>
        canSaveAudio(track) &&
        items[track.id]?.state != DownloadState.ready &&
        !_jobs.containsKey(track.id),
  );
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
    final jobs = _enqueue([track]);
    if (jobs.isEmpty) return;
    schedule.held = false;
    _startDrain();
    await jobs.single.done.future;
  }

  Future<void> saveTracks(Iterable<Track> selected) async {
    final source = selected.toList(growable: false);
    final tracks = source
        .where(canSaveAudio)
        .where((track) => items[track.id]?.state != DownloadState.ready)
        .toList();
    if (tracks.isEmpty) {
      if (source.any(canSaveAudio)) return;
      throw const AppFailure.localized(MessageKey.offlineUnsupported);
    }
    final jobs = _enqueue(tracks);
    if (jobs.isEmpty) return;
    schedule.held = false;
    _startDrain();
    await Future.wait(jobs.map((job) => job.done.future));
  }

  Future<void> saveAlbum(Album album) => saveTracks(album.tracks);

  List<_QueuedDownload> _enqueue(List<Track> tracks) {
    if (_closing) {
      throw const AppFailure.localized(MessageKey.downloadBusy);
    }
    for (final track in tracks) {
      if (!canSaveAudio(track)) {
        throw AppFailure.localized(
          track.kind == SourceKind.local
              ? MessageKey.unsupportedContainer
              : MessageKey.offlineUnsupported,
        );
      }
    }
    final unique = <String, Track>{for (final track in tracks) track.id: track};
    final additions = unique.values
        .where((track) => !_jobs.containsKey(track.id))
        .where((track) => items[track.id]?.state != DownloadState.ready)
        .toList();
    final newItems = additions
        .where((track) => !items.containsKey(track.id))
        .length;
    if (items.length + newItems > 200) {
      throw const AppFailure.localized(MessageKey.offlineListLimit);
    }
    if (additions.isNotEmpty) {
      if (_jobs.isEmpty &&
          _batchTrackIds.isNotEmpty &&
          additions.every((track) => !_batchTrackIds.contains(track.id))) {
        _batchTrackIds.clear();
        _batchSettledTrackIds.clear();
      }
      for (final track in additions) {
        _batchTrackIds.add(track.id);
        _batchSettledTrackIds.remove(track.id);
      }
    }
    final jobs = <_QueuedDownload>[];
    for (final track in unique.values) {
      final existing = _jobs[track.id];
      if (existing != null) {
        jobs.add(existing);
        continue;
      }
      if (items[track.id]?.state == DownloadState.ready) continue;
      final job = _QueuedDownload(track);
      _jobs[track.id] = job;
      _queue.add(job);
      final previous = items[track.id];
      items[track.id] = DownloadItem(
        track,
        DownloadState.queued,
        bytes: previous?.bytes ?? 0,
        total: previous?.total ?? 0,
        resumable: previous?.resumable ?? false,
      );
      jobs.add(job);
    }
    if (additions.isNotEmpty) {
      _lastEnqueuedCount = additions.length;
      _enqueueRevision++;
      notifyListeners();
    }
    return jobs;
  }

  void _startDrain() {
    if (_draining || _closing) return;
    _draining = true;
    _drainDone = Completer<void>();
    unawaited(_drain());
  }

  Future<void> _drain() async {
    try {
      while (_queue.isNotEmpty && !_closing) {
        final job = _queue.removeAt(0);
        Object? unexpected;
        StackTrace? unexpectedStack;
        try {
          await _saveNow(job.track);
          if (schedule.held) _holdQueue();
        } catch (error, stackTrace) {
          unexpected = error;
          unexpectedStack = stackTrace;
          items[job.track.id] = DownloadItem(
            job.track,
            DownloadState.failed,
            errorMessage: const AppMessage(MessageKey.saveAudioFailed),
          );
          notifyListeners();
        } finally {
          _jobs.remove(job.track.id);
          _batchSettledTrackIds.add(job.track.id);
          if (!_closing) notifyListeners();
          if (!job.done.isCompleted) {
            if (unexpected == null) {
              job.done.complete();
            } else {
              job.done.completeError(unexpected, unexpectedStack);
            }
          }
        }
      }
    } finally {
      _draining = false;
      _drainDone?.complete();
      _drainDone = null;
      if (!_closing) notifyListeners();
    }
  }

  Future<void> _saveNow(Track track) async {
    _busy = true;
    _activeTrackId = track.id;
    _activeDone = Completer<void>();
    _cancelled = false;
    _remoteCancellation = DownloadCancellation();
    try {
      await _runWithRetries(track, () => _copyNow(track));
    } catch (e) {
      _recordDownloadFailure(e);
      final previous = items[track.id];
      items[track.id] = DownloadItem(
        track,
        _cancelled
            ? _pauseRequested.contains(track.id)
                  ? DownloadState.paused
                  : DownloadState.cancelled
            : DownloadState.failed,
        errorMessage: _cancelled
            ? null
            : e is AppFailure
            ? e.presentation
            : const AppMessage(MessageKey.saveAudioFailed),
        resumable:
            _pauseRequested.contains(track.id) ||
            (e is DownloadTransferFailure
                ? e.resumable
                : previous?.resumable ?? false),
        bytes: e is DownloadTransferFailure ? e.bytes : previous?.bytes ?? 0,
        total: e is DownloadTransferFailure ? e.total : previous?.total ?? 0,
      );
    } finally {
      _busy = false;
      _activeDone?.complete();
      _activeDone = null;
      _remoteCancellation = null;
      _activeTrackId = null;
      _pauseRequested.remove(track.id);
      if (!_closing) notifyListeners();
    }
  }

  Future<void> _copyNow(Track track) async {
    File? partial;
    try {
      final source = await _resolveDownload(track);
      if (_cancelled) {
        final previous = items[track.id];
        items[track.id] = DownloadItem(
          track,
          _pauseRequested.contains(track.id)
              ? DownloadState.paused
              : DownloadState.cancelled,
          bytes: previous?.bytes ?? 0,
          total: previous?.total ?? 0,
          resumable:
              _pauseRequested.contains(track.id) ||
              (previous?.resumable ?? false),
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
      await directory.create(recursive: true);
      if (length == 0) throw const AppFailure.localized(MessageKey.fileChanged);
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
        items[track.id] = DownloadItem(
          track,
          _pauseRequested.contains(track.id)
              ? DownloadState.paused
              : DownloadState.cancelled,
          resumable: _pauseRequested.contains(track.id),
        );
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
    } catch (_) {
      if (partial != null && await partial.exists()) await partial.delete();
      rethrow;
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
      bytes: items[track.id]?.bytes ?? 0,
      total: source.downloadGrant!.bytes ?? items[track.id]?.total ?? 0,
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
        resumable: bytes > 0,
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
          : _pauseRequested.contains(track.id)
          ? DownloadState.paused
          : DownloadState.cancelled,
      bytes: result.bytes,
      total: result.total,
      resumable:
          result.completedPath == null &&
          (result.bytes > 0 || _pauseRequested.contains(track.id)),
    );
  }

  void pauseAll(Iterable<String> trackIds) {
    final ids = trackIds.toSet();
    final queued = _queue
        .where((job) => ids.contains(job.track.id))
        .toList(growable: false);
    for (final job in queued) {
      _queue.remove(job);
      _jobs.remove(job.track.id);
      _batchSettledTrackIds.add(job.track.id);
      final previous = items[job.track.id];
      items[job.track.id] = DownloadItem(
        job.track,
        DownloadState.paused,
        bytes: previous?.bytes ?? 0,
        total: previous?.total ?? 0,
        resumable: true,
      );
      if (!job.done.isCompleted) job.done.complete();
    }
    final activeTrackId = _activeTrackId;
    if (activeTrackId != null && ids.contains(activeTrackId)) {
      _pauseRequested.add(activeTrackId);
      _cancelled = true;
      _remoteCancellation?.cancel();
    }
    if (!_closing) notifyListeners();
  }

  void cancel() {
    _pauseRequested.clear();
    for (final job in _queue) {
      final previous = items[job.track.id];
      items[job.track.id] = DownloadItem(
        job.track,
        DownloadState.cancelled,
        bytes: previous?.bytes ?? 0,
        total: previous?.total ?? 0,
        resumable: previous?.resumable ?? false,
      );
      _jobs.remove(job.track.id);
      _batchSettledTrackIds.add(job.track.id);
      if (!job.done.isCompleted) job.done.complete();
    }
    _queue.clear();
    _cancelled = true;
    _remoteCancellation?.cancel();
    if (!_closing) notifyListeners();
  }

  Future<void> shutdown() async {
    _closing = true;
    cancel();
    await (_drainDone?.future ?? _activeDone?.future);
  }

  Future<void> remove(String trackId) => removeAll([trackId]);

  Future<void> removeAll(Iterable<String> trackIds) async {
    if (busy || _closing) {
      throw const AppFailure.localized(MessageKey.waitForCopy);
    }
    final ids = trackIds.toSet();
    if (ids.any((id) => isInUse?.call(id) ?? false)) {
      throw const AppFailure.localized(MessageKey.cacheAudioInUse);
    }
    _maintaining = true;
    _activeDone = Completer<void>();
    try {
      for (final trackId in ids) {
        await _removeNow(trackId);
      }
    } finally {
      _maintaining = false;
      _activeDone?.complete();
      _activeDone = null;
      if (!_closing) notifyListeners();
    }
  }

  Future<void> _removeNow(String trackId) async {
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
    _batchTrackIds.remove(trackId);
    _batchSettledTrackIds.remove(trackId);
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
