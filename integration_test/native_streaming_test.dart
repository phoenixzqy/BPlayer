import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:bplayer/infrastructure/playback/media_kit_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart' show MediaKit, NativePlayer;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../test/support/fragmented_test_audio.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('native CDN rejection refreshes the source and resumes', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    sqfliteFfiInit();
    final directory = await Directory.systemTemp.createTemp('bplayer-cdn-');
    final server = await _RangeAudioServer.start(fragmented: true);
    final repository = await SqliteLibrary.open(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    final engine = MediaKitEngine();
    final resolver = _RefreshingFixtureResolver(server.uri);
    final controller = PlayerController(engine, resolver, repository);
    const track = Track(
      id: 'cdn-recovery',
      title: 'Original tone',
      kind: SourceKind.bilibili,
      source: 'fixture-only-stable-identity',
      duration: Duration(minutes: 61),
    );
    const middle = Duration(minutes: 30);
    try {
      final native = engine.player.platform as NativePlayer;
      await native.setProperty('ao', 'pcm');
      await native.setProperty('ao-pcm-file', '${directory.path}/decoded.wav');
      await repository.savePosition(track.id, middle);
      await controller.start([track], 0);
      expect(controller.error, isNull);
      expect(resolver.calls, 2);
      expect(server.rejectedRequests, greaterThan(0));
      await _waitForControllerPosition(
        controller,
        middle + const Duration(seconds: 1),
      );
      expect(controller.isPlaying, isTrue);
      await controller.toggle();
      expect(
        await File('${directory.path}/decoded.wav').length(),
        greaterThan(32000),
      );
    } finally {
      await controller.shutdown();
      controller.dispose();
      await repository.close();
      await server.close();
      await directory.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(seconds: 45)));

  for (final fragmented in [false, true]) {
    testWidgets(
      'native ${fragmented ? 'DASH AAC' : 'PCM WAV'} range seek and restart resume',
      (tester) async {
        MediaKit.ensureInitialized();
        sqfliteFfiInit();
        final directory = await Directory(
          'build/native-streaming-${DateTime.now().microsecondsSinceEpoch}',
        ).create(recursive: true);
        final server = await _RangeAudioServer.start(fragmented: fragmented);
        const album = Album(
          id: 'native-streaming',
          title: 'Original synthetic audio',
          tracks: [
            Track(
              id: 'original-hour',
              title: 'Original tone',
              kind: SourceKind.bilibili,
              source: 'fixture-only-stable-identity',
              duration: Duration(minutes: 61),
            ),
          ],
        );
        try {
          for (final resume in [false, true]) {
            final repository = await SqliteLibrary.open(
              databaseFactoryFfiNoIsolate,
              '${directory.path}/library.db',
            );
            final engine = MediaKitEngine();
            final controller = PlayerController(
              engine,
              _FixtureResolver(server.uri),
              repository,
            );
            var disposed = false;
            var nativeErrors = 0;
            final subscription = engine.errors.listen((_) => nativeErrors++);
            final output = File('${directory.path}/decoded-$resume.wav');
            final before = server.bytesSent;
            final rangeCount = server.ranges.length;
            var target = const Duration(minutes: 30);
            try {
              final native = engine.player.platform;
              expect(native, isA<NativePlayer>());
              native as NativePlayer;
              // Real decoding with PCM evidence, never a shipping null sink.
              await native.setProperty('ao', 'pcm');
              await native.setProperty('ao-pcm-file', output.absolute.path);
              await native.setProperty('ao-pcm-waveheader', 'yes');
              await native.setProperty('audio-format', 's16');
              if (resume) {
                await controller.restore(await repository.loadAlbums());
                target = controller.position.value;
                expect(
                  target,
                  greaterThanOrEqualTo(const Duration(minutes: 30)),
                );
                expect(controller.isPlaying, isFalse);
                expect(engine.player.state.playlist.medias, isEmpty);
                await controller.toggle();
              } else {
                await repository.saveAlbum(album);
                await controller.startAlbum(album);
                if (fragmented) await controller.toggle();
                await controller.seek(target);
                if (fragmented) await controller.toggle();
              }
              final advanced = engine.positions.firstWhere(
                (position) => position > target + const Duration(seconds: 1),
              );
              await advanced.timeout(const Duration(seconds: 20));
              await controller.toggle();
              expect(controller.error, isNull);
              expect(
                nativeErrors,
                0,
                reason: 'Native decoder errors must surface.',
              );
              expect(server.bytesSent - before, lessThan(8 * 1024 * 1024));
              final targetOffset = server.byteOffset(target);
              expect(
                server.ranges
                    .skip(rangeCount)
                    .any(
                      (offset) => (offset - targetOffset).abs() < 512 * 1024,
                    ),
                isTrue,
              );
              expect(server.rejectedRequests, 0);
              await controller.shutdown();
              disposed = true;
              final decoded = await output.readAsBytes();
              expect(ascii.decode(decoded.sublist(0, 4)), 'RIFF');
              expect(ascii.decode(decoded.sublist(8, 12)), 'WAVE');
              final data = ByteData.sublistView(decoded);
              var nonSilentSamples = 0;
              for (var offset = 12; offset + 8 <= decoded.length;) {
                final length = data.getUint32(offset + 4, Endian.little);
                final end = offset + 8 + length;
                expect(end, lessThanOrEqualTo(decoded.length));
                if (ascii.decode(decoded.sublist(offset, offset + 4)) ==
                    'data') {
                  for (var sample = offset + 8; sample + 1 < end; sample += 2) {
                    if (data.getInt16(sample, Endian.little).abs() > 100) {
                      nonSilentSamples++;
                    }
                  }
                  break;
                }
                offset = end + (length.isOdd ? 1 : 0);
              }
              expect(nonSilentSamples, greaterThan(8000));
            } finally {
              await subscription.cancel();
              if (!disposed) await controller.shutdown();
              controller.dispose();
              await repository.close();
            }
          }
          expect(server.bytesSent, lessThan(server.length ~/ 4));
        } finally {
          await server.close();
          await directory.delete(recursive: true);
        }
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }

  testWidgets('disposing cancels an unfinished native load', (tester) async {
    MediaKit.ensureInitialized();
    final server = await _RangeAudioServer.start(hold: true);
    final engine = MediaKitEngine();
    var disposed = false;
    try {
      final opening = expectLater(
        engine.open(
          PlaybackSource(server.uri),
          initialPosition: const Duration(minutes: 30),
        ),
        throwsA(isA<AppFailure>()),
      );
      await server.firstRequest.future.timeout(const Duration(seconds: 5));
      await engine.dispose().timeout(const Duration(seconds: 5));
      disposed = true;
      await opening.timeout(const Duration(seconds: 5));
    } finally {
      if (!disposed) await engine.dispose();
      await server.close();
    }
  }, timeout: const Timeout(Duration(seconds: 20)));

  testWidgets('native load timeout can retry without losing position events', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final directory = await Directory.systemTemp.createTemp('bplayer-timeout-');
    final stalled = await _RangeAudioServer.start(hold: true);
    final playable = await _RangeAudioServer.start(
      fragmented: true,
      responseDelay: const Duration(seconds: 6),
    );
    final engine = MediaKitEngine();
    try {
      final native = engine.player.platform as NativePlayer;
      await native.setProperty('ao', 'pcm');
      await native.setProperty('ao-pcm-file', '${directory.path}/decoded.wav');
      const middle = Duration(minutes: 30);
      await expectLater(
        engine.open(PlaybackSource(stalled.uri), initialPosition: middle),
        throwsA(
          isA<AppFailure>().having(
            (error) => error.presentation.key,
            'message',
            MessageKey.playbackTimedOut,
          ),
        ),
      );
      expect(engine.player.state.playing, isFalse);
      await engine.open(
        PlaybackSource(
          playable.uri,
          headers: const {'X-BPlayer-Fixture': 'range-audio'},
        ),
        initialPosition: middle,
      );
      final advancing = engine.positions.firstWhere(
        (position) => position > middle + const Duration(seconds: 1),
      );
      await engine.play();
      await advancing.timeout(const Duration(seconds: 10));
      await engine.pause();
      expect(
        await File('${directory.path}/decoded.wav').length(),
        greaterThan(32000),
      );
    } finally {
      await engine.dispose();
      await stalled.close();
      await playable.close();
      await directory.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 1)));

  testWidgets(
    'repeated remote play pause seek and resume keep controller progress live',
    (tester) async {
      MediaKit.ensureInitialized();
      sqfliteFfiInit();
      final directory = await Directory.systemTemp.createTemp(
        'bplayer-stress-',
      );
      final server = await _RangeAudioServer.start(fragmented: true);
      final repository = await SqliteLibrary.open(
        databaseFactoryFfiNoIsolate,
        inMemoryDatabasePath,
      );
      final engine = MediaKitEngine();
      final controller = PlayerController(
        engine,
        _FixtureResolver(server.uri),
        repository,
      );
      const album = Album(
        id: 'stress',
        title: 'Original streaming stress fixture',
        tracks: [
          Track(
            id: 'stress-audio',
            title: 'Original tone',
            kind: SourceKind.bilibili,
            source: 'fixture-only',
            duration: Duration(minutes: 61),
          ),
        ],
      );
      final output = File('${directory.path}/decoded.wav');
      try {
        final native = engine.player.platform as NativePlayer;
        await native.setProperty('ao', 'pcm');
        await native.setProperty('ao-pcm-file', output.path);
        await native.setProperty('ao-pcm-waveheader', 'yes');
        await native.setProperty('audio-format', 's16');
        await repository.saveAlbum(album);
        await controller.startAlbum(album);
        for (final minute in [48, 5, 30, 1]) {
          final target = Duration(minutes: minute);
          final before = server.bytesSent;
          final seeking = controller.seek(target);
          expect(controller.loading, isTrue);
          await Future.wait([
            seeking,
            controller.toggle(),
            controller.seek(Duration.zero),
          ]);
          expect(controller.loading, isFalse);
          expect(controller.error, isNull);
          await _waitForControllerPosition(
            controller,
            target + const Duration(milliseconds: 500),
          );
          expect(controller.isPlaying, engine.player.state.playing);
          await controller.toggle();
          await controller.seek(target + const Duration(seconds: 3));
          expect(controller.isPlaying, isFalse);
          expect(engine.player.state.playing, isFalse);
          await controller.resumeAlbum(album);
          await _waitForControllerPosition(
            controller,
            target + const Duration(seconds: 4),
          );
          expect(controller.isPlaying, isTrue);
          expect(controller.error, isNull);
          expect(server.bytesSent - before, lessThan(8 * 1024 * 1024));
        }
        await controller.toggle();
        expect(engine.player.state.playing, isFalse);
        expect(await output.length(), greaterThan(32000));
      } finally {
        await controller.shutdown();
        controller.dispose();
        await repository.close();
        await server.close();
        await directory.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

class _RefreshingFixtureResolver implements PlaybackResolver {
  _RefreshingFixtureResolver(this.uri);
  final String uri;
  int calls = 0;
  @override
  Future<PlaybackSource> resolve(Track track) async => PlaybackSource(
    uri,
    headers: ++calls == 1
        ? const {}
        : const {'X-BPlayer-Fixture': 'range-audio'},
  );
}

Future<void> _waitForControllerPosition(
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

class _FixtureResolver implements PlaybackResolver {
  _FixtureResolver(this.uri);
  final String uri;

  @override
  Future<PlaybackSource> resolve(Track track) async =>
      PlaybackSource(uri, headers: const {'X-BPlayer-Fixture': 'range-audio'});
}

/// A 61-minute original tone, generated in bounded 16 KiB chunks. A range
/// request computes its samples directly, without generating the preceding audio.
class _RangeAudioServer {
  _RangeAudioServer(
    this.server,
    this.hold,
    this.fragmented,
    this.responseDelay,
  );
  final HttpServer server;
  final bool hold;
  final FragmentedTestAudio? fragmented;
  final Duration responseDelay;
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
      'http://127.0.0.1:${server.port}/original.${fragmented == null ? 'wav' : 'm4a'}';

  static Future<_RangeAudioServer> start({
    bool hold = false,
    bool fragmented = false,
    Duration responseDelay = const Duration(milliseconds: 200),
  }) async {
    final value = _RangeAudioServer(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      hold,
      fragmented ? FragmentedTestAudio() : null,
      responseDelay,
    );
    value.server.listen((request) {
      final handling = value._serve(request);
      value._active.add(handling);
      unawaited(handling.whenComplete(() => value._active.remove(handling)));
    });
    return value;
  }

  Future<void> _serve(HttpRequest request) async {
    if (!firstRequest.isCompleted) firstRequest.complete();
    if (hold) {
      await _stopped.future;
      return;
    }
    final response = request.response;
    if (request.headers.value('X-BPlayer-Fixture') != 'range-audio') {
      rejectedRequests++;
      response.statusCode = HttpStatus.forbidden;
      await response.close();
      return;
    }
    final range = request.headers.value(HttpHeaders.rangeHeader);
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
    try {
      // Keep initial open and out-of-cache range reads observably asynchronous.
      await Future<void>.delayed(responseDelay);
      for (var offset = start; offset <= end && !_closed;) {
        final chunk = _chunk(offset, min(16384, end - offset + 1));
        response.add(chunk);
        bytesSent += chunk.length;
        await Future.any([response.flush(), _stopped.future]);
        if (_closed) return;
        offset += chunk.length;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      if (!_closed) await Future.any([response.close(), _stopped.future]);
    } on SocketException {
      // libmpv cancels the old HTTP response when seeking outside its cache.
    } on HttpException {
      // A cancelled range can leave the response shorter than Content-Length.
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
