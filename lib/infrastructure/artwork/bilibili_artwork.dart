import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import '../../core/artwork.dart';
import '../../core/cache.dart';

/// Separate from the session client: images never receive account headers.
class BilibiliArtwork implements ArtworkProvider, ArtworkCache {
  BilibiliArtwork({HttpClientAdapter? adapter})
    : _http = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          followRedirects: false,
        ),
      ) {
    if (adapter != null) _http.httpClientAdapter = adapter;
  }
  final Dio _http;
  final ImageCache cache = ImageCache()
    ..maximumSize = 48
    ..maximumSizeBytes = 12 * 1024 * 1024;
  final Queue<Completer<void>> _waiting = Queue();
  final CancelToken _cancel = CancelToken();
  int _active = 0;
  bool _disposed = false;
  static const maxBytes = 2 * 1024 * 1024;

  @override
  int get cachedBytes => cache.currentSizeBytes;
  @override
  int get cachedEntries => cache.currentSize;
  @override
  void clearCachedArtwork() => cache.clear();

  @override
  ImageProvider image(CoverUri cover, {required int pixels}) =>
      _ArtworkImage(this, cover, pixels.clamp(1, 512));

  Future<Uint8List> _load(CoverUri cover) async {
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
