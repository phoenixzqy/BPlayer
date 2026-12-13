import 'dart:io';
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
}
