import 'package:bplayer/core/diagnostics.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:bplayer/infrastructure/playback/media_kit_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart' show MediaKit, NativePlayer;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/native_streaming_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('native TCP reconnect preserves buffered playback after a refused retry', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    sqfliteFfiInit();
    final server = await RangeAudioServer.start(
      dropOnce: true,
      fragmented: true,
      refuseReconnect: true,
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
    var refusedConnections = 0;
    final errorShapes = <String>[];
    final rawErrors = engine.player.stream.error.listen((message) {
      if (message.contains('Connection refused') ||
          message.endsWith('Error number -138 occurred')) {
        refusedConnections++;
      }
      if (errorShapes.length < 10) {
        errorShapes.add(
          message.replaceAll(RegExp(r'(?:https?|tcp)://\S+'), '[address]'),
        );
      }
    });
    final bufferingStates = <bool>[];
    final subscription = engine.buffering.listen(bufferingStates.add);
    try {
      final native = engine.player.platform as NativePlayer;
      // A paced sink measures uninterrupted buffered playback without audio
      // hardware; the original streaming suite separately verifies PCM output.
      await native.setProperty('ao', 'null');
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
      expect(server.transientRejections, 0);
      expect(
        refusedConnections,
        greaterThanOrEqualTo(1),
        reason:
            'Native TCP failure shapes=$errorShapes resolver=${resolver.calls}',
      );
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
          (event) => event.phase == DiagnosticPhase.transportWarning,
        ),
        isTrue,
      );
      await waitForControllerPosition(
        controller,
        controller.position.value + const Duration(seconds: 1),
      );
      await controller.pause();
    } finally {
      await rawErrors.cancel();
      await subscription.cancel();
      await controller.shutdown();
      controller.dispose();
      await repository.close();
      await server.close();
    }
  }, timeout: const Timeout(Duration(minutes: 1)));
}
