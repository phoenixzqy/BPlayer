import 'dart:async';
import 'support/native_operation.dart';
import 'dart:io';
import 'dart:math';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/infrastructure/playback/media_kit_engine.dart';
import 'package:bplayer/infrastructure/playback/media_kit_video_output.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart' show Media, MediaKit, NativePlayer;
import 'package:media_kit_video/media_kit_video.dart';
import '../test/support/fakes.dart' show MemoryLibrary;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native hardware negotiation still decodes an AVC frame', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final server = await _VideoServer.start();
    final engine = MediaKitEngine();
    final diagnostics = <String>[];
    final subscription = engine.player.stream.error.listen((value) {
      if (diagnostics.length < 32) diagnostics.add(value);
    });
    try {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await pumpNativeOperation(tester, engine.setMediaMode(MediaMode.video));
      await tester.pumpWidget(
        MaterialApp(home: Video(controller: engine.videoController.value!)),
      );
      await pumpNativeOperation(
        tester,
        engine.player.open(
          Media(
            '${server.base}/original-colour.mp4',
            httpHeaders: const {'X-BPlayer-Video-Fixture': 'original'},
          ),
          play: false,
        ),
      );
      await pumpNativeOperation(
        tester,
        engine.videoController.value!.waitUntilFirstFrameRendered,
      );
      final frame = await engine.player.screenshot();
      expect(frame, isNotNull, reason: '$diagnostics');
      expect(frame!.length, greaterThan(100));
    } finally {
      await tester.pumpWidget(const SizedBox());
      await subscription.cancel();
      await engine.dispose();
      await server.close();
    }
  });
  testWidgets(
    'native split video/audio uses one clock and preserves mode-switch intent',
    (tester) async {
      MediaKit.ensureInitialized();
      final server = await _VideoServer.start();
      final engine = MediaKitEngine();
      final nativeErrors = <String>[];
      final errors = engine.errors.listen((message) {
        if (nativeErrors.length < 32) nativeErrors.add(message);
      });
      final native = engine.player.platform as NativePlayer;
      final cacheAtLoad = <Map<String, Object>>[];
      native.onLoadHooks.add(() async {
        if (cacheAtLoad.length < 8) {
          cacheAtLoad.add(await _readNativeCachePolicy(native));
        }
      });
      final player = PlayerController(
        engine,
        _VideoResolver(server),
        MemoryLibrary(),
        videoOutput: MediaKitVideoOutput(engine),
      );
      const track = Track(
        id: 'native-video',
        title: 'Original split video test',
        kind: SourceKind.local,
        source: 'original-fixture',
        duration: Duration(seconds: 24),
      );
      await native.setProperty('ao', 'null');
      try {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: PlayerView(player: player)),
          ),
        );
        await pumpNativeOperation(
          tester,
          player.start([
            track,
            const Track(
              id: 'native-video-next',
              title: 'Original second video chapter',
              kind: SourceKind.local,
              source: 'original-fixture',
              duration: Duration(seconds: 24),
            ),
          ], 0),
        );
        expect(
          server.videoRequests,
          0,
          reason: 'audio mode never fetches video',
        );
        expect(cacheAtLoad, [_ramCachePolicy]);
        expect(await _readNativeCachePolicy(native), _ramCachePolicy);
        expect(
          engine.videoController.value,
          isNull,
          reason: 'audio startup allocates no video output',
        );
        await pumpNativeOperation(tester, player.pause());
        await pumpNativeOperation(
          tester,
          player.seek(const Duration(seconds: 4)),
        );
        await pumpNativeOperation(tester, player.setRate(1.25));
        final audioRequestsBeforeVideo = server.audioRequests;
        await pumpNativeOperation(tester, player.setMediaMode(MediaMode.video));
        expect(
          player.errorMessage,
          isNull,
          reason:
              'Synthetic fixture native errors: $nativeErrors; '
              'video=${server.videoRequests} audio=${server.audioRequests} '
              'rejected=${server.rejectedRequests}',
        );
        expect(identical(native, engine.player.platform), isTrue);
        expect(engine.player.state.playing, isFalse);
        expect(
          (player.position.value - const Duration(seconds: 4)).inMilliseconds
              .abs(),
          lessThan(1000),
        );
        await pumpNativeOperation(
          tester,
          engine.videoController.value!.waitUntilFirstFrameRendered,
        );
        expect(engine.videoController.value!.rect.value!.width, greaterThan(0));
        final tracks = int.parse(await native.getProperty('track-list/count'));
        var externalAudioSelected = false;
        for (var i = 0; i < min(tracks, 16); i++) {
          if (await native.getProperty('track-list/$i/type') == 'audio' &&
              await native.getProperty('track-list/$i/external') == 'yes' &&
              await native.getProperty('track-list/$i/selected') == 'yes') {
            externalAudioSelected = true;
          }
        }
        expect(externalAudioSelected, isTrue);
        expect(await _readNativeCachePolicy(native), _ramCachePolicy);
        expect(cacheAtLoad.length, greaterThanOrEqualTo(2));
        expect(cacheAtLoad, everyElement(_ramCachePolicy));
        expect(await native.getProperty('video-format'), 'h264');
        expect(await native.getProperty('audio-codec-name'), 'aac');
        expect(server.videoRequests, greaterThan(0));
        expect(
          server.audioRequests,
          greaterThan(audioRequestsBeforeVideo),
          reason: 'external audio was fetched separately',
        );
        expect(
          server.rejectedRequests,
          0,
          reason: 'both streams inherit required headers',
        );
        await pumpNativeOperation(tester, player.play());
        await _waitForPosition(player, const Duration(seconds: 5));
        final fullscreen = find.byKey(const ValueKey('video-fullscreen'));
        await tester.ensureVisible(fullscreen);
        await tester.pump();
        await tester.tap(fullscreen);
        await tester.pumpAndSettle();
        expect(player.videoFullscreen.value, isTrue);
        await tester.tap(find.byKey(const ValueKey('video-exit-fullscreen')));
        await tester.pumpAndSettle();
        expect(player.videoFullscreen.value, isFalse);
        expect(player.isPlaying, isTrue);
        await _waitForPosition(
          player,
          player.position.value + const Duration(seconds: 1),
        );
        expect(await native.getProperty('video-sync'), 'audio');
        expect(await native.getProperty('hr-seek-framedrop'), 'yes');
        expect(
          double.parse(await native.getProperty('avsync')).abs(),
          lessThan(0.2),
        );
        expect(
          int.tryParse(await native.getProperty('audio-params/samplerate')),
          greaterThan(0),
        );
        expect(engine.player.state.rate, 1.25);
        final at = player.position.value;
        await pumpNativeOperation(tester, player.setMediaMode(MediaMode.audio));
        expect(player.errorMessage, isNull);
        expect(player.isPlaying, isTrue);
        expect(await native.getProperty('vid'), 'no');
        await _waitForPosition(player, at + const Duration(seconds: 1));
        await pumpNativeOperation(tester, player.pause());
        await pumpNativeOperation(tester, player.setMediaMode(MediaMode.video));
        expect(player.isPlaying, isFalse);
        await pumpNativeOperation(
          tester,
          player.seek(const Duration(seconds: 17)),
        );
        expect(
          (player.position.value - const Duration(seconds: 17)).inMilliseconds
              .abs(),
          lessThan(1000),
        );
        expect(player.isPlaying, isFalse);
        await pumpNativeOperation(tester, player.play());
        await _waitForPosition(player, const Duration(seconds: 18));
        expect(
          double.parse(await native.getProperty('avsync')).abs(),
          lessThan(0.2),
        );
        await pumpNativeOperation(tester, player.next());
        expect(player.errorMessage, isNull, reason: '$nativeErrors');
        expect(player.current!.id, 'native-video-next');
        expect(player.mediaMode, MediaMode.video);
        expect(engine.player.state.rate, 1.25);
        expect(int.parse(await native.getProperty('track-list/count')), 2);
        expect(await native.getProperty('audio-codec-name'), 'aac');
        await _waitForPosition(player, const Duration(seconds: 1));
        expect(server.rejectedRequests, 0);
        expect(await _readNativeCachePolicy(native), _ramCachePolicy);
        expect(cacheAtLoad, everyElement(_ramCachePolicy));
      } finally {
        await errors.cancel();
        await tester.pumpWidget(const SizedBox.shrink());
        await player.shutdown();
        player.dispose();
        await server.close();
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
  testWidgets('invalid video still produces a fatal decode failure', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final server = await _VideoServer.start();
    server.files['/broken.mp4'] = Uint8List.fromList(List.filled(128, 13));
    final engine = MediaKitEngine();
    final errors = <String>[];
    final subscription = engine.errors.listen((message) {
      if (errors.length < 32) errors.add(message);
    });
    try {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await pumpNativeOperation(tester, engine.setMediaMode(MediaMode.video));
      Object? failure;
      try {
        await pumpNativeOperation(
          tester,
          engine.open(
            PlaybackSource(
              '${server.base}/broken.mp4',
              headers: const {'X-BPlayer-Video-Fixture': 'original'},
            ),
          ),
        );
      } catch (error) {
        failure = error;
      }
      expect(failure, isA<AppFailure>());
      expect(errors, isNotEmpty);
      expect(engine.player.state.playing, isFalse);
    } finally {
      await subscription.cancel();
      await engine.dispose();
      await server.close();
    }
  });
}

const _ramCachePolicy = <String, Object>{
  'cache': 'yes',
  'cache-on-disk': 'no',
  'demuxer-max-bytes': 33554432,
  'demuxer-max-back-bytes': 4194304,
  'cache-secs': 300,
};

Future<Map<String, Object>> _readNativeCachePolicy(NativePlayer native) async {
  final properties = <String, Object>{};
  for (final key in _ramCachePolicy.keys) {
    final value = await native.getProperty(key);
    properties[key] = key == 'cache' || key == 'cache-on-disk'
        ? value
        : num.parse(value);
  }
  return properties;
}

Future<void> _waitForPosition(PlayerController player, Duration target) async {
  final done = Completer<void>();
  void check() {
    if (!done.isCompleted && player.position.value >= target) done.complete();
  }

  player.position.addListener(check);
  check();
  try {
    await done.future.timeout(const Duration(seconds: 15));
  } finally {
    player.position.removeListener(check);
  }
}

class _VideoResolver implements PlaybackResolver, ModePlaybackResolver {
  _VideoResolver(this.server);
  final _VideoServer server;
  @override
  Future<PlaybackSource> resolve(Track track) =>
      resolveForMode(track, MediaMode.audio);
  @override
  Future<PlaybackSource> resolveForMode(
    Track track,
    MediaMode mode,
  ) async => PlaybackSource(
    '${server.base}/${mode == MediaMode.audio ? 'original-tone.m4a' : 'original-colour.mp4'}',
    headers: const {'X-BPlayer-Video-Fixture': 'original'},
    externalAudioUri: mode == MediaMode.video
        ? '${server.base}/original-tone.m4a'
        : null,
  );
}

class _VideoServer {
  _VideoServer(this.server, this.files);
  final HttpServer server;
  final Map<String, Uint8List> files;
  int videoRequests = 0;
  int audioRequests = 0;
  int rejectedRequests = 0;
  final _active = <Future<void>>{};
  String get base => 'http://127.0.0.1:${server.port}';

  static Future<_VideoServer> start() async {
    final files = <String, Uint8List>{};
    for (final name in ['original-colour.mp4', 'original-tone.m4a']) {
      final data = await rootBundle.load('assets/video/$name');
      files['/$name'] = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
    }
    final value = _VideoServer(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      files,
    );
    value.server.listen((request) {
      final serving = value._serve(request);
      value._active.add(serving);
      unawaited(serving.whenComplete(() => value._active.remove(serving)));
    });
    return value;
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    if (request.headers.value('X-BPlayer-Video-Fixture') != 'original') {
      rejectedRequests++;
      response.statusCode = HttpStatus.forbidden;
      await response.close();
      return;
    }
    final data = files[request.uri.path];
    if (data == null) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    if (request.uri.path.endsWith('.mp4')) {
      videoRequests++;
    } else {
      audioRequests++;
    }
    final header = request.headers.value(HttpHeaders.rangeHeader);
    final range = header == null
        ? null
        : RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(header);
    final start = range == null ? 0 : int.parse(range[1]!);
    final end = range == null || range[2]!.isEmpty
        ? data.length - 1
        : min(int.parse(range[2]!), data.length - 1);
    if (start > end ||
        start >= data.length ||
        (header != null && range == null)) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      await response.close();
      return;
    }
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    response.contentLength = end - start + 1;
    if (range != null) {
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/${data.length}',
      );
    }
    try {
      for (var offset = start; offset <= end; offset += 16384) {
        response.add(
          Uint8List.sublistView(data, offset, min(offset + 16384, end + 1)),
        );
        await response.flush();
      }
      await response.close();
    } on SocketException {
      // libmpv cancels superseded range responses during seek/mode switches.
    } on HttpException {
      // A cancelled response may be shorter than its announced range.
    }
  }

  Future<void> close() async {
    await server.close(force: true);
    await Future.wait(_active.toList());
  }
}
