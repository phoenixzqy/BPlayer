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
  BilibiliArtwork({HttpClientAdapter? adapter, Directory? directory})
    : _directory = directory,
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
  final ImageCache cache = ImageCache()
    ..maximumSize = 48
    ..maximumSizeBytes = 12 * 1024 * 1024;
  final Queue<Completer<void>> _waiting = Queue();
  final Map<CoverUri, Future<Uint8List>> _loads = {};
  final Map<String, CoverUri> _albumCovers = {};
  final CancelToken _cancel = CancelToken();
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

  @override
  Future<void> synchronizeAlbums(Map<String, CoverUri?> covers) async {
    _albumCovers
      ..clear()
      ..addEntries(
        covers.entries
            .where((entry) => entry.value != null)
            .map((entry) => MapEntry(entry.key, entry.value!)),
      );
    final directory = _directory;
    if (directory == null) return;
    await directory.create(recursive: true);
    final retained = _albumCovers.values.map(_fileName).toSet();
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name.startsWith(_temporaryPrefix) ||
          (_managedName.hasMatch(name) && !retained.contains(name))) {
        await entity.delete();
      }
    }
  }

  @override
  Future<void> upsertAlbum(String albumId, CoverUri? cover) async {
    final previous = _albumCovers[albumId];
    if (cover == null) {
      _albumCovers.remove(albumId);
    } else {
      _albumCovers[albumId] = cover;
    }
    if (previous != null &&
        previous != cover &&
        !_albumCovers.containsValue(previous)) {
      await _deleteFile(previous);
    }
  }

  @override
  Future<void> removeAlbum(String albumId) async {
    final removed = _albumCovers.remove(albumId);
    if (removed != null && !_albumCovers.containsValue(removed)) {
      await _deleteFile(removed);
    }
  }

  Future<void> _deleteFile(CoverUri cover) async {
    final file = _file(cover);
    if (file != null && await file.exists()) await file.delete();
  }

  Future<Uint8List> _load(CoverUri cover) {
    final active = _loads[cover];
    if (active != null) return active;
    final load = _loadOnce(cover);
    _loads[cover] = load;
    return load.whenComplete(() {
      if (identical(_loads[cover], load)) _loads.remove(cover);
    });
  }

  Future<Uint8List> _loadOnce(CoverUri cover) async {
    final persisted = _isRetained(cover) ? _file(cover) : null;
    if (persisted != null && await persisted.exists()) {
      if (await persisted.length() <= maxBytes) {
        return persisted.readAsBytes();
      }
      await persisted.delete();
    }
    final bytes = await _download(cover);
    if (persisted != null && _isRetained(cover)) {
      await _persist(persisted, bytes);
      if (!_isRetained(cover)) await _deleteFile(cover);
    }
    return bytes;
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
      if (await temporary.exists()) await temporary.delete();
    }
  }

  String _fileNameFromPath(String path) => p.basename(path);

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
    try {
      final bytes = await owner._load(cover);
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      return await decode(
        buffer,
        getTargetSize: (width, height) {
          final scale = math.min(1.0, pixels / math.max(width, height));
          return ui.TargetImageSize(
            width: math.max(1, (width * scale).round()),
            height: math.max(1, (height * scale).round()),
          );
        },
      );
    } catch (_) {
      await owner._deleteFile(cover);
      scheduleMicrotask(() => owner.cache.evict(this));
      rethrow;
    }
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
