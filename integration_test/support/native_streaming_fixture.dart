import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/diagnostics.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';

import '../../test/support/fragmented_test_audio.dart';

Future<void> waitForControllerPosition(
  PlayerController player,
  Duration target,
) async {
  final advanced = Completer<void>();
  void check() {
    if (!advanced.isCompleted && player.position.value >= target) {
      advanced.complete();
    }
  }

  player.position.addListener(check);
  check();
  try {
    await advanced.future.timeout(const Duration(seconds: 15));
  } finally {
    player.position.removeListener(check);
  }
}

class FixturePlaybackResolver implements PlaybackResolver {
  FixturePlaybackResolver(this.uri, {this.mirrors});
  final String uri;
  final StreamMirrors? mirrors;
  int calls = 0;

  @override
  Future<PlaybackSource> resolve(Track track) async {
    calls++;
    return PlaybackSource(
      uri,
      headers: {
        'X-BPlayer-Fixture': 'range-audio',
        if (mirrors != null) 'Referer': 'https://fixture.example/',
      },
      streamMirrors: mirrors,
    );
  }
}

/// A 61-minute original tone, generated in bounded 16 KiB chunks. A range
/// request computes its samples directly, without generating the preceding audio.
class RangeAudioServer {
  RangeAudioServer(
    this.server,
    this.hold,
    this.fragmented,
    this.responseDelay,
    this.dropOnce,
    this.permanentReject,
    this.refuseReconnect,
  );
  HttpServer server;
  late final int _port = server.port;
  final bool hold;
  final FragmentedTestAudio? fragmented;
  final Duration responseDelay;
  final bool dropOnce;
  final bool permanentReject;
  final bool refuseReconnect;
  int droppedConnections = 0;
  int transientRejections = 0;
  final firstRequest = Completer<void>();
  static const sampleRate = 16000;
  static const dataLength = sampleRate * 2 * 61 * 60;
  int get length => fragmented?.length ?? 44 + dataLength;
  int byteOffset(Duration position) =>
      fragmented?.byteOffset(position) ??
      44 + position.inMilliseconds * sampleRate * 2 ~/ 1000;
  int bytesSent = 0;
  int rejectedRequests = 0;
  final ranges = <int>[];
  final _active = <Future<void>>{};
  final _stopped = Completer<void>();
  bool _closed = false;
  String get uri =>
      'http://127.0.0.1:$_port/original.${fragmented == null ? 'wav' : 'm4a'}';

  static Future<RangeAudioServer> start({
    bool hold = false,
    bool dropOnce = false,
    bool permanentReject = false,
    bool refuseReconnect = false,
    bool fragmented = false,
    Duration responseDelay = const Duration(milliseconds: 200),
  }) async {
    final value = RangeAudioServer(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      hold,
      fragmented ? FragmentedTestAudio() : null,
      responseDelay,
      dropOnce,
      permanentReject,
      refuseReconnect,
    );
    value._listen();
    return value;
  }

  void _listen() {
    server.listen((request) {
      final handling = _serve(request);
      _active.add(handling);
      unawaited(handling.whenComplete(() => _active.remove(handling)));
    });
  }

  Future<void> _serve(HttpRequest request) async {
    if (!firstRequest.isCompleted) firstRequest.complete();
    if (hold) {
      await _stopped.future;
      return;
    }
    final response = request.response;
    final range = request.headers.value(HttpHeaders.rangeHeader);
    if ((request.headers.value('X-BPlayer-Fixture') != 'range-audio' &&
            request.headers.value(HttpHeaders.refererHeader) !=
                'https://fixture.example/') ||
        (request.uri.queryParameters.containsKey('probe-only') &&
            range != 'bytes=0-0') ||
        request.uri.queryParameters.containsKey('reject')) {
      rejectedRequests++;
      response.statusCode = HttpStatus.forbidden;
      await response.close();
      return;
    }
    if (dropOnce &&
        !refuseReconnect &&
        droppedConnections > 0 &&
        (permanentReject || transientRejections == 0)) {
      transientRejections++;
      response.statusCode = HttpStatus.serviceUnavailable;
      await response.close();
      return;
    }
    final match = range == null
        ? null
        : RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(range);
    final start = match == null ? 0 : int.parse(match[1]!);
    final end = match == null || match[2]!.isEmpty
        ? length - 1
        : min(int.parse(match[2]!), length - 1);
    if (start >= length || start > end || (range != null && match == null)) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      await response.close();
      return;
    }
    if (ranges.length < 100) ranges.add(start);
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    response.headers.set(
      HttpHeaders.contentTypeHeader,
      fragmented == null ? 'audio/wav' : 'audio/mp4',
    );
    response.contentLength = end - start + 1;
    if (match != null) {
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$length',
      );
    }
    Socket? detached;
    try {
      if (dropOnce && droppedConnections == 0) {
        detached = await response.detachSocket();
      }
      // Keep initial open and out-of-cache range reads observably asynchronous.
      await Future<void>.delayed(responseDelay);
      for (var offset = start; offset <= end && !_closed;) {
        if (dropOnce &&
            droppedConnections == 0 &&
            offset >=
                (fragmented == null
                    ? 2 * 1024 * 1024
                    : byteOffset(const Duration(seconds: 60)))) {
          droppedConnections++;
          if (refuseReconnect) await server.close(force: true);
          detached!.destroy();
          if (refuseReconnect) {
            // Keep the port closed through Windows TCP failure detection, then
            // allow a later native retry to connect to the same source.
            await Future.any([
              Future<void>.delayed(const Duration(milliseconds: 2200)),
              _stopped.future,
            ]);
            if (!_closed) {
              final restored = await HttpServer.bind(
                InternetAddress.loopbackIPv4,
                _port,
              );
              if (_closed) {
                await restored.close(force: true);
              } else {
                server = restored;
                _listen();
              }
            }
          }
          return;
        }
        final chunk = _chunk(offset, min(16384, end - offset + 1));
        if (detached != null) {
          detached.add(chunk);
        } else {
          response.add(chunk);
        }
        bytesSent += chunk.length;
        await Future.any([
          detached?.flush() ?? response.flush(),
          _stopped.future,
        ]);
        if (_closed) return;
        offset += chunk.length;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      if (!_closed) {
        await Future.any([
          detached?.close() ?? response.close(),
          _stopped.future,
        ]);
      }
    } on SocketException {
      // libmpv cancels the old HTTP response when seeking outside its cache.
    } on HttpException {
      // A cancelled range can leave the response shorter than Content-Length.
    } finally {
      detached?.destroy();
    }
  }

  Uint8List _chunk(int offset, int count) {
    if (fragmented != null) return fragmented!.read(offset, count);
    final header = ByteData(44)
      ..setUint32(0, 0x52494646)
      ..setUint32(4, 36 + dataLength, Endian.little)
      ..setUint32(8, 0x57415645)
      ..setUint32(12, 0x666d7420)
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 1, Endian.little)
      ..setUint32(24, sampleRate, Endian.little)
      ..setUint32(28, sampleRate * 2, Endian.little)
      ..setUint16(32, 2, Endian.little)
      ..setUint16(34, 16, Endian.little)
      ..setUint32(36, 0x64617461)
      ..setUint32(40, dataLength, Endian.little);
    final result = Uint8List(count);
    for (var i = 0; i < count; i++) {
      final absolute = offset + i;
      if (absolute < 44) {
        result[i] = header.getUint8(absolute);
      } else {
        final sample = (absolute - 44) ~/ 2;
        final value = (12000 * sin(2 * pi * 440 * sample / sampleRate)).round();
        result[i] = (absolute - 44).isEven ? value & 255 : (value >> 8) & 255;
      }
    }
    return result;
  }

  Future<void> close() async {
    _closed = true;
    _stopped.complete();
    await server.close(force: true);
    await Future.wait(_active);
  }
}

class NativeStreamingDiagnostics implements DiagnosticSink {
  final events = <DiagnosticEvent>[];
  @override
  void record(DiagnosticEvent event) => events.add(event);
}
