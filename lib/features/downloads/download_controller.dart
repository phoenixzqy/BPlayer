import 'dart:io';
import 'dart:async';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../core/contracts.dart';
import '../../core/downloads.dart';
import '../../core/models.dart';

enum DownloadState { copying, ready, cancelled, failed, paused }

class DownloadItem {
  const DownloadItem(
    this.track,
    this.state, {
    this.bytes = 0,
    this.total = 0,
    this.error,
    this.resumable = false,
  });
  final Track track;
  final DownloadState state;
  final int bytes;
  final int total;
  final String? error;
  final bool resumable;
}

class DownloadController extends ChangeNotifier {
  DownloadController(
    this.repository,
    this.resolver,
    this.directory, {
    this.remoteStore,
  });
  final LibraryRepository repository;
  final PlaybackResolver resolver;
  final Directory directory;
  final RemoteDownloadStore? remoteStore;
  static const quota = 1024 * 1024 * 1024;
  final Map<String, DownloadItem> items = {};
  bool _busy = false;
  bool _cancelled = false;
  bool _closing = false;
  Completer<void>? _activeDone;
  DownloadCancellation? _remoteCancellation;
  bool get busy => _busy;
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
            title: 'Saved audio from a deleted album',
            kind: SourceKind.local,
            source: entry.value,
            author: 'Offline copy',
          );
      if (await file.exists()) {
        items[entry.key] = DownloadItem(
          track,
          DownloadState.ready,
          bytes: await file.length(),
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
      throw const AppFailure(
        'The offline list is limited to 200 items. Remove saved copies before adding more.',
      );
    }
    if (track.downloadPermission != DownloadPermission.allowed) {
      throw const AppFailure(
        'Bilibili downloads are unsupported: permission to store this content has not been established.',
      );
    }
    if (_busy || _closing) {
      throw const AppFailure(
        'One download is active. Wait or cancel it first.',
      );
    }
    _busy = true;
    _activeDone = Completer<void>();
    _cancelled = false;
    _remoteCancellation = DownloadCancellation();
    File? partial;
    try {
      final source = await resolver.resolve(track);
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
        throw const AppFailure(
          'Offline storage is limited to 1 GB; remove files before saving more.',
        );
      }
      final extension = p.extension(input.path).toLowerCase();
      if (!{
        '.wav',
        '.mp3',
        '.m4a',
        '.flac',
        '.ogg',
        '.aac',
        '.opus',
      }.contains(extension)) {
        throw const AppFailure('Unsupported local audio container.');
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
          throw const AppFailure('File changed during copy. Try again.');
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
        DownloadState.failed,
        error: e is AppFailure
            ? e.message
            : 'Unable to save audio. Check disk space and file access.',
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
      throw const AppFailure(
        'This provider has not supplied an authorized remote download.',
      );
    }
    items[track.id] = DownloadItem(
      track,
      DownloadState.copying,
      total: source.downloadGrant!.bytes,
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
    });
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
    if (_busy) {
      throw const AppFailure('Wait for the active copy before removing files.');
    }
    final path = await repository.offlinePath(trackId);
    if (path != null && await File(path).exists()) await File(path).delete();
    await remoteStore?.remove(trackId);
    await repository.setOfflinePath(trackId, null);
    items.remove(trackId);
    notifyListeners();
  }
}
