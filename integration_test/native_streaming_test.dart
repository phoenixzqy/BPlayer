import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/diagnostics.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_stream_probe.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:bplayer/infrastructure/playback/media_kit_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart' show MediaKit, NativePlayer;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/native_streaming_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'native playback falls through DASH mirrors without resolving again',
    (tester) async {
      MediaKit.ensureInitialized();
      sqfliteFfiInit();
      final server = await RangeAudioServer.start(fragmented: true);
      final repository = await SqliteLibrary.open(
        databaseFactoryFfiNoIsolate,
        inMemoryDatabasePath,
      );
      final logs = NativeStreamingDiagnostics();
      final engine = MediaKitEngine(diagnostics: logs);
      final resolver = FixturePlaybackResolver(
        '${server.uri}?reject=1',
        mirrors: StreamMirrors(
          primary: ['${server.uri}?probe-only=1', server.uri],
        ),
      );
      final player = PlayerController(
        engine,
        resolver,
        repository,
        diagnostics: logs,
        streamProbe: (uri, headers, cancelled) =>
            probeStreamRange(HttpClient(), Uri.parse(uri), headers, cancelled),
      );
      const track = Track(
        id: 'mirrors',
        title: 'Original tone',
        kind: SourceKind.bilibili,
        source: 'fixture-only',
        duration: Duration(minutes: 61),
      );
      const middle = Duration(minutes: 30);
      try {
        await (engine.player.platform as NativePlayer).setProperty(
          'ao',
          'null',
        );
        await repository.savePosition(track.id, middle);
        await player.start([track], 0);
        expect(player.error, isNull);
        expect(resolver.calls, 1);
        expect(server.rejectedRequests, greaterThanOrEqualTo(2));
        expect(
          logs.events
              .where((event) => event.stage == DiagnosticStage.probe)
              .map((event) => event.httpStatus),
          [403, 206, 206],
        );
        expect(
          logs.events.map((event) => event.phase),
          isNot(contains(DiagnosticPhase.retry)),
        );
        await waitForControllerPosition(
          player,
          middle + const Duration(seconds: 1),
        );
      } finally {
        await player.shutdown();
        player.dispose();
        await repository.close();
        await server.close();
      }
    },
  );

  testWidgets('five-minute prefetch reconnects behind uninterrupted playback', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    sqfliteFfiInit();
    final directory = await Directory.systemTemp.createTemp(
      'bplayer-prefetch-',
    );
    final server = await RangeAudioServer.start(
      dropOnce: true,
      fragmented: true,
    );
    final repository = await SqliteLibrary.open(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    final logs = NativeStreamingDiagnostics();
    final engine = MediaKitEngine(diagnostics: logs);
    final resolver = FixturePlaybackResolver(server.uri);
    final controller = PlayerController(
      engine,
      resolver,
      repository,
      diagnostics: logs,
    );
    const track = Track(
      id: 'prefetch',
      title: 'Original tone',
      kind: SourceKind.bilibili,
      source: 'fixture-only',
      duration: Duration(minutes: 61),
    );
    final bufferingStates = <bool>[];
    final subscription = engine.buffering.listen(bufferingStates.add);
    try {
      final native = engine.player.platform as NativePlayer;
      // PCM file output is untimed and drains a chapter immediately.
      // Use a paced sink for buffering, then verify real PCM separately.
      await native.setProperty('ao', 'null');
      await native.setProperty('ao-pcm-file', '${directory.path}/decoded.wav');
      final startup = Stopwatch()..start();
      await controller.start([track], 0);
      expect(
        startup.elapsed,
        lessThan(const Duration(seconds: 10)),
        reason: 'Startup must not wait for the five-minute cache.',
      );
      bufferingStates.clear();
      await engine.player.stream.buffer
          .firstWhere(
            (value) =>
                value - engine.player.state.position >=
                const Duration(seconds: 290),
          )
          .timeout(
            const Duration(seconds: 40),
            onTimeout: () => throw TestFailure(
              'buffer=${engine.player.state.buffer} pos=${engine.player.state.position} '
              'playing=${controller.isPlaying} error=${controller.errorMessage?.key} '
              'requests=${server.ranges.length} sent=${server.bytesSent} '
              'drops=${server.droppedConnections} rejections=${server.transientRejections} '
              'events=${logs.events.map((e) => e.toJson(DateTime.utc(2026))).toList()}',
            ),
          );
      final ahead = engine.player.state.buffer - engine.player.state.position;
      expect(ahead, greaterThanOrEqualTo(const Duration(seconds: 290)));
      expect(ahead, lessThan(const Duration(seconds: 330)));
      expect(server.droppedConnections, 1);
      expect(server.transientRejections, 1);
      expect(
        server.ranges.where(
          (offset) => offset >= server.byteOffset(const Duration(seconds: 60)),
        ),
        isNotEmpty,
        reason: 'Reconnect resumes at the interrupted byte offset.',
      );
      expect(controller.error, isNull);
      expect(
        resolver.calls,
        1,
        reason: 'Background reconnect keeps the demuxer and source.',
      );
      expect(
        bufferingStates,
        isNot(contains(true)),
        reason: 'Cached playback must not stall.',
      );
      expect(server.bytesSent, lessThan(server.length ~/ 2));
      expect(await native.getProperty('cache-on-disk'), 'no');
      expect(await native.getProperty('demuxer-max-bytes'), '33554432');
      expect(
        logs.events.any(
          (event) => event.phase == DiagnosticPhase.nativeReconnectScheduled,
        ),
        isTrue,
      );
      await waitForControllerPosition(
        controller,
        controller.position.value + const Duration(seconds: 1),
      );
      await controller.pause();
      await engine.stop();
      await native.setProperty('ao', 'pcm');
      await engine.open(
        PlaybackSource(
          server.uri,
          headers: const {'X-BPlayer-Fixture': 'range-audio'},
        ),
      );
      final decoded = engine.positions.firstWhere(
        (value) => value > const Duration(seconds: 1),
      );
      await engine.play();
      await decoded.timeout(const Duration(seconds: 10));
      await engine.stop();
      expect(
        await File('${directory.path}/decoded.wav').length(),
        greaterThan(32000),
      );
    } finally {
      await subscription.cancel();
      await controller.shutdown();
      controller.dispose();
      await repository.close();
      await server.close();
      await directory.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 1)));

  testWidgets('exhausted background reconnects never complete a truncated chapter', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final directory = await Directory.systemTemp.createTemp(
      'bplayer-prefetch-eof-',
    );
    final server = await RangeAudioServer.start(
      dropOnce: true,
      permanentReject: true,
      fragmented: true,
    );
    final engine = MediaKitEngine();
    final completions = <bool>[];
    final errors = <String>[];
    final errorSubscription = engine.errors.listen((value) {
      if (errors.length < 10) errors.add(value);
    });
    final completion = engine.completed.listen(completions.add);
    try {
      final native = engine.player.platform as NativePlayer;
      await native.setProperty('ao', 'null');
      await native.setProperty('ao-pcm-file', '${directory.path}/decoded.wav');
      await engine.open(
        PlaybackSource(
          server.uri,
          headers: const {'X-BPlayer-Fixture': 'range-audio'},
        ),
      );
      await engine.setRate(4);
      final failure = engine.errors.firstWhere(
        (e) => e == 'Connection interrupted during prefetch',
      );
      await engine.play();
      await failure.timeout(
        const Duration(seconds: 35),
        onTimeout: () => throw TestFailure(
          'pos=${engine.player.state.position} duration=${engine.player.state.duration} '
          'buffer=${engine.player.state.buffer} playing=${engine.player.state.playing} '
          'buffering=${engine.player.state.buffering} rejections=${server.transientRejections} '
          'completed=$completions errors=$errors',
        ),
      );
      expect(completions, isNot(contains(true)));
      expect(
        engine.player.state.position,
        lessThan(const Duration(minutes: 2)),
      );
      expect(server.transientRejections, inInclusiveRange(3, 4));
    } finally {
      await completion.cancel();
      await errorSubscription.cancel();
      await engine.dispose();
      await server.close();
      await directory.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(seconds: 45)));

  testWidgets('native CDN rejection refreshes the source and resumes', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    sqfliteFfiInit();
    final directory = await Directory.systemTemp.createTemp('bplayer-cdn-');
    final server = await RangeAudioServer.start(fragmented: true);
    final repository = await SqliteLibrary.open(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    final logs = NativeStreamingDiagnostics();
    final engine = MediaKitEngine(diagnostics: logs);
    final resolver = _RefreshingFixtureResolver(server.uri);
    final controller = PlayerController(
      engine,
      resolver,
      repository,
      diagnostics: logs,
    );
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
      expect(
        logs.events
            .where((event) => event.httpStatus == 403)
            .map((event) => event.phase),
        contains(DiagnosticPhase.httpResponse),
      );
      expect(
        logs.events
            .where((event) => event.phase == DiagnosticPhase.retryOpening)
            .single
            .sourceChanged,
        isFalse,
      );
      await waitForControllerPosition(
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
        final server = await RangeAudioServer.start(fragmented: fragmented);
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
              FixturePlaybackResolver(server.uri),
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
              expect(server.bytesSent - before, lessThan(20 * 1024 * 1024));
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
          expect(server.bytesSent, lessThan(server.length ~/ 2));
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
    final server = await RangeAudioServer.start(hold: true);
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
    final stalled = await RangeAudioServer.start(hold: true);
    final playable = await RangeAudioServer.start(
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
      final server = await RangeAudioServer.start(fragmented: true);
      final repository = await SqliteLibrary.open(
        databaseFactoryFfiNoIsolate,
        inMemoryDatabasePath,
      );
      final engine = MediaKitEngine();
      final controller = PlayerController(
        engine,
        FixturePlaybackResolver(server.uri),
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
          await waitForControllerPosition(
            controller,
            target + const Duration(milliseconds: 500),
          );
          expect(controller.isPlaying, engine.player.state.playing);
          await controller.toggle();
          await controller.seek(target + const Duration(seconds: 3));
          expect(controller.isPlaying, isFalse);
          expect(engine.player.state.playing, isFalse);
          await controller.resumeAlbum(album);
          await waitForControllerPosition(
            controller,
            target + const Duration(seconds: 4),
          );
          expect(controller.isPlaying, isTrue);
          expect(controller.error, isNull);
          expect(server.bytesSent - before, lessThan(20 * 1024 * 1024));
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
