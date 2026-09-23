import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;

import '../../core/artwork.dart';
import '../../core/cache.dart';

/// Separate from the session client: images never receive account headers.
class BilibiliArtwork
    implements ArtworkProvider, ArtworkCache, AlbumArtworkStore {
  BilibiliArtwork({
    HttpClientAdapter? adapter,
    Directory? directory,
    Future<void> Function(File destination, Uint8List bytes)? persistFile,
    Future<void> Function(File file)? deleteFile,
    Stream<FileSystemEntity> Function(Directory directory)? listDirectory,
  }) : _persistFile = persistFile,
       _deleteFileOverride = deleteFile,
       _listDirectory = listDirectory,
       _directory = directory,
       _http = Dio(
         BaseOptions(
           connectTimeout: const Duration(seconds: 8),
           receiveTimeout: const Duration(seconds: 8),
           followRedirects: false,
         ),
       ) {
    if (adapter != null) _http.httpClientAdapter = adapter;
  }
  final Dio _http;
  final Directory? _directory;
  final Future<void> Function(File destination, Uint8List bytes)? _persistFile;
  final Future<void> Function(File file)? _deleteFileOverride;
  final Stream<FileSystemEntity> Function(Directory directory)? _listDirectory;
  final ImageCache cache = ImageCache()
    ..maximumSize = 48
    ..maximumSizeBytes = 12 * 1024 * 1024;
  final Queue<Completer<void>> _waiting = Queue();
  final Map<CoverUri, Future<_ArtworkLoad>> _loads = {};
  final Map<CoverUri, Future<_ArtworkLoad>> _networkLoads = {};
  final Map<String, CoverUri> _albumCovers = {};
  final Set<String> _retainedFileNames = {};
  final CancelToken _cancel = CancelToken();
  Future<void> _fileOperations = Future.value();
  int _active = 0;
  int _temporaryFileRevision = 0;
  bool _disposed = false;
  static const maxBytes = 2 * 1024 * 1024;
  static final _managedName = RegExp(r'^[0-9a-f]{64}$');
  static const _temporaryPrefix = '.bplayer-artwork-';

  @override
  int get cachedBytes => cache.currentSizeBytes;
  @override
  int get cachedEntries => cache.currentSize;
  @override
  void clearCachedArtwork() => cache.clear();

  @override
  ImageProvider image(CoverUri cover, {required int pixels}) =>
      _ArtworkImage(this, cover, pixels.clamp(1, 512));

  String _fileName(CoverUri cover) =>
      sha256.convert(utf8.encode(cover.toString())).toString();

  File? _file(CoverUri cover) {
    final directory = _directory;
    return directory == null
        ? null
        : File(p.join(directory.path, _fileName(cover)));
  }

  bool _isRetained(CoverUri cover) => _albumCovers.containsValue(cover);

  bool _isFileRetained(String name) => _retainedFileNames.contains(name);

  void _refreshRetainedFileNames() {
    _retainedFileNames
      ..clear()
      ..addAll(_albumCovers.values.map(_fileName));
  }

  Future<T> _serializeFileOperation<T>(Future<T> Function() operation) {
    if (_disposed) {
      return Future<T>.error(const ArtworkStoreDisposed(), StackTrace.current);
    }
    final result = _fileOperations.then((_) {
      // Disposal can begin while this operation waits its turn; a sweep started
      // after shutdown could delete a reopened store's active files.
      if (_disposed) throw const ArtworkStoreDisposed();
      return operation();
    });
    _fileOperations = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  @override
  Future<void> synchronizeAlbums(Map<String, CoverUri?> covers) async {
    _albumCovers
      ..clear()
      ..addEntries(
        covers.entries
            .where((entry) => entry.value != null)
            .map((entry) => MapEntry(entry.key, entry.value!)),
      );
    _refreshRetainedFileNames();
    await _reconcileFiles();
  }

  Future<void> _reconcileFiles() async {
    await _serializeFileOperation(_reconcileFilesLocked);
  }

  Future<void> _reconcileFilesLocked() async {
    final directory = _directory;
    if (directory == null) return;
    await directory.create(recursive: true);
    final entities =
        _listDirectory?.call(directory) ?? directory.list(followLinks: false);
    await for (final entity in entities) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name.startsWith(_temporaryPrefix) ||
          (_managedName.hasMatch(name) && !_isFileRetained(name))) {
        await _removeFile(entity);
      }
    }
  }

  @override
  Future<void> upsertAlbum(String albumId, CoverUri? cover) async {
    if (cover == null) {
      _albumCovers.remove(albumId);
    } else {
      _albumCovers[albumId] = cover;
    }
    _refreshRetainedFileNames();
    await _reconcileFiles();
  }

  @override
  Future<void> removeAlbum(String albumId) async {
    _albumCovers.remove(albumId);
    _refreshRetainedFileNames();
    await _reconcileFiles();
  }

  Future<void> _deleteFile(CoverUri cover) async {
    await _serializeFileOperation(() => _deleteFileLocked(cover));
  }

  Future<void> _deleteFileLocked(CoverUri cover) async {
    final file = _file(cover);
    if (file != null && await file.exists()) await _removeFile(file);
  }

  Future<void> _removeFile(File file) =>
      (_deleteFileOverride ?? (file) => file.delete())(file);

  Future<_ArtworkLoad> _load(CoverUri cover) {
    final active = _loads[cover];
    if (active != null) return active;
    final load = _loadOnce(cover);
    _loads[cover] = load;
    return load.whenComplete(() {
      if (identical(_loads[cover], load)) _loads.remove(cover);
    });
  }

  Future<_ArtworkLoad> _loadOnce(CoverUri cover) async {
    final persisted = _isRetained(cover) ? _file(cover) : null;
    if (persisted != null && await persisted.exists()) {
      if (await persisted.length() <= maxBytes) {
        return _ArtworkLoad(await persisted.readAsBytes(), persisted: true);
      }
      await _deleteFile(cover);
    }
    return _loadNetwork(cover);
  }

  Future<_ArtworkLoad> _loadNetwork(CoverUri cover) {
    final active = _networkLoads[cover];
    if (active != null) return active;
    final load = _downloadAndPersist(cover);
    _networkLoads[cover] = load;
    return load.whenComplete(() {
      if (identical(_networkLoads[cover], load)) _networkLoads.remove(cover);
    });
  }

  Future<_ArtworkLoad> _downloadAndPersist(CoverUri cover) async {
    final bytes = await _download(cover);
    try {
      await _serializeFileOperation(() async {
        final persisted = _isRetained(cover) ? _file(cover) : null;
        if (persisted == null) return;
        await (_persistFile ?? _persist)(persisted, bytes);
        if (!_isRetained(cover)) await _deleteFileLocked(cover);
      });
    } on ArtworkStoreDisposed {
      // Shutdown deliberately rejected optional persistence; the downloaded
      // bytes still render for the remaining lifetime of this provider.
    } catch (error, stack) {
      _report(error, stack, 'persisting downloaded album artwork');
    }
    return _ArtworkLoad(bytes, persisted: false);
  }

  Future<void> _persist(File destination, Uint8List bytes) async {
    final directory = _directory!;
    await directory.create(recursive: true);
    final temporary = File(
      p.join(
        directory.path,
        '$_temporaryPrefix${_fileNameFromPath(destination.path)}-'
        '${_temporaryFileRevision++}.tmp',
      ),
    );
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      if (await destination.exists()) await destination.delete();
      await temporary.rename(destination.path);
    } finally {
      try {
        if (await temporary.exists()) await temporary.delete();
      } catch (error, stack) {
        _report(error, stack, 'cleaning a temporary album artwork file');
      }
    }
  }

  String _fileNameFromPath(String path) => p.basename(path);

  void _report(Object error, StackTrace stack, String context) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'BPlayer album artwork cache',
        context: ErrorDescription(context),
      ),
    );
  }

  Future<Uint8List> _download(CoverUri cover) async {
    if (_disposed || _waiting.length >= 64) {
      throw StateError('Artwork unavailable');
    }
    if (_active >= 4) {
      final ready = Completer<void>();
      _waiting.add(ready);
      await ready.future;
    } else {
      _active++;
    }
    try {
      if (_disposed) throw StateError('Artwork unavailable');
      final response = await _http.getUri<ResponseBody>(
        cover.uri,
        cancelToken: _cancel,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (status) => status == 200,
          headers: const {'Accept': 'image/*'},
        ),
      );
      final body = response.data!;
      final length = int.tryParse(
        response.headers.value('content-length') ?? '',
      );
      final chunks = StreamIterator(body.stream);
      try {
        if (length != null && length > maxBytes) {
          throw StateError('Artwork too large');
        }
        final bytes = BytesBuilder(copy: false);
        await (() async {
          while (await chunks.moveNext()) {
            final chunk = chunks.current;
            if (bytes.length + chunk.length > maxBytes) {
              throw StateError('Artwork too large');
            }
            bytes.add(chunk);
          }
        })().timeout(const Duration(seconds: 15));
        return bytes.takeBytes();
      } finally {
        await chunks.cancel();
      }
    } finally {
      if (_waiting.isEmpty) {
        _active--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }

  /// Stops accepting work and cancels in-flight network requests. Queued
  /// filesystem operations that have not started are rejected.
  void dispose() {
    _disposed = true;
    _cancel.cancel();
    _http.close(force: true);
    cache.clear();
    cache.clearLiveImages();
    while (_waiting.isNotEmpty) {
      _waiting.removeFirst().completeError(StateError('Artwork unavailable'));
    }
  }

  /// Disposes, then completes once the filesystem operation that was already
  /// running has finished. Await this before the same account artwork
  /// directory is reopened by a replacement provider.
  Future<void> shutdown() {
    dispose();
    return _fileOperations;
  }
}

class _ArtworkLoad {
  const _ArtworkLoad(this.bytes, {required this.persisted});
  final Uint8List bytes;
  final bool persisted;
}

class _ArtworkImage extends ImageProvider<_ArtworkImage> {
  const _ArtworkImage(this.owner, this.cover, this.pixels);
  final BilibiliArtwork owner;
  final CoverUri cover;
  final int pixels;
  @override
  Future<_ArtworkImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  void resolveStreamForKey(
    ImageConfiguration configuration,
    ImageStream stream,
    _ArtworkImage key,
    ImageErrorListener handleError,
  ) {
    final completer = owner.cache.putIfAbsent(
      key,
      () =>
          stream.completer ??
          loadImage(
            key,
            PaintingBinding.instance.instantiateImageCodecWithSize,
          ),
      onError: handleError,
    );
    if (completer != null) stream.setCompleter(completer);
  }

  @override
  ImageStreamCompleter loadImage(
    _ArtworkImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_firstFrame(decode));

  Future<ImageInfo> _firstFrame(ImageDecoderCallback decode) async {
    final codec = await _decode(decode);
    try {
      // Covers are static: animated uploads must not create perpetual idle work.
      return ImageInfo(image: (await codec.getNextFrame()).image);
    } catch (_) {
      scheduleMicrotask(() => owner.cache.evict(this));
      rethrow;
    } finally {
      codec.dispose();
    }
  }

  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    final loaded = await owner._load(cover);
    try {
      return await _decodeBytes(decode, loaded.bytes);
    } catch (error, stack) {
      await _evictPersistedFile();
      if (loaded.persisted) {
        owner._report(error, stack, 'decoding persisted album artwork');
        try {
          final downloaded = await owner._loadNetwork(cover);
          return await _decodeBytes(decode, downloaded.bytes);
        } catch (_) {
          await _evictPersistedFile();
          scheduleMicrotask(() => owner.cache.evict(this));
          rethrow;
        }
      }
      scheduleMicrotask(() => owner.cache.evict(this));
      rethrow;
    }
  }

  Future<void> _evictPersistedFile() async {
    try {
      await owner._deleteFile(cover);
    } on ArtworkStoreDisposed {
      // The provider is shutting down; its files belong to shutdown, not here.
    } catch (error, stack) {
      owner._report(error, stack, 'evicting invalid album artwork');
    }
  }

  Future<ui.Codec> _decodeBytes(
    ImageDecoderCallback decode,
    Uint8List bytes,
  ) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(
      buffer,
      getTargetSize: (width, height) {
        final scale = math.min(1.0, pixels / math.max(width, height));
        return ui.TargetImageSize(
          width: math.max(1, (width * scale).round()),
          height: math.max(1, (height * scale).round()),
        );
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _ArtworkImage &&
      identical(owner, other.owner) &&
      cover == other.cover &&
      pixels == other.pixels;
  @override
  int get hashCode => Object.hash(owner, cover, pixels);
}
