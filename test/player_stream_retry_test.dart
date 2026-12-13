import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/diagnostics.dart';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/video_fakes.dart';

const _track = Track(
  id: 'remote',
  title: 'Remote',
  kind: SourceKind.bilibili,
  source: 'BV1xx411c7mD',
  duration: Duration(hours: 1),
);

class _Resolver implements PlaybackResolver, ModePlaybackResolver {
  int calls = 0;
  Object? failure;
  String? source;

  @override
  Future<PlaybackSource> resolveForMode(Track track, MediaMode mode) =>
      resolve(track);

  @override
  Future<PlaybackSource> resolve(Track track) async {
    calls++;
    if (failure case final error?) throw error;
    return PlaybackSource(source ?? 'https://example.com/audio/$calls');
  }
}

class _DiagnosticRecorder implements DiagnosticSink {
  final events = <DiagnosticEvent>[];

  @override
  void record(DiagnosticEvent event) => events.add(event);
}

class _OpeningFailureEngine extends FakeEngine {
  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) async {
    await super.open(source, initialPosition: initialPosition);
    errorController.add('HTTP 503');
    errorController.add('tcp: connection reset by peer');
  }
}

void main() {
  for (final recovered in [false, true]) {
    testWidgets('mode switches do not report recovery after retry=$recovered', (
      tester,
    ) async {
      final engine = FakeVideoEngine();
      final diagnostics = _DiagnosticRecorder();
      final player = PlayerController(
        engine,
        _Resolver(),
        MemoryLibrary(),
        diagnostics: diagnostics,
      );
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([_track], 0);
      if (recovered) {
        engine.errorController.add('HTTP error 403 Forbidden');
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        engine.positionController.add(const Duration(seconds: 1));
        await tester.pump();
        engine.positionController.add(const Duration(seconds: 2));
        await tester.pump();
        expect(diagnostics.events.last.phase, DiagnosticPhase.recovered);
      }
      diagnostics.events.clear();
      for (final mode in [MediaMode.video, MediaMode.audio]) {
        await player.setMediaMode(mode);
        expect(player.mediaMode, mode);
        expect(engine.active, isTrue);
        engine.positionController.add(const Duration(seconds: 3));
        await tester.pump();
        engine.positionController.add(const Duration(seconds: 4));
        await tester.pump();
        expect(diagnostics.events, isEmpty);
      }
    });
  }
  for (final changed in [false, true]) {
    testWidgets('retry reports URL changed=$changed and advancing playback', (
      tester,
    ) async {
      final engine = FakeEngine();
      final resolver = _Resolver()..source = 'https://first.example.com/audio';
      final diagnostics = _DiagnosticRecorder();
      final player = PlayerController(
        engine,
        resolver,
        MemoryLibrary(),
        diagnostics: diagnostics,
      );
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([_track], 0);
      if (changed) resolver.source = 'https://second.example.com/audio';
      engine.errorController.add('HTTP error 403 Forbidden');
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      final opening = diagnostics.events.singleWhere(
        (event) => event.phase == DiagnosticPhase.retryOpening,
      );
      expect(opening.sourceChanged, changed);
      expect(opening.cdnHostChanged, changed);
      expect(diagnostics.events.map((event) => event.phase), [
        DiagnosticPhase.failure,
        DiagnosticPhase.retry,
        DiagnosticPhase.retryResolving,
        DiagnosticPhase.retryOpening,
        DiagnosticPhase.retryOpened,
      ]);
      engine.positionController.add(const Duration(seconds: 1));
      await tester.pump();
      expect(diagnostics.events.last.phase, DiagnosticPhase.retryOpened);
      engine.positionController.add(const Duration(seconds: 2));
      await tester.pump();
      expect(diagnostics.events.last.phase, DiagnosticPhase.recovered);
      engine.positionController.add(const Duration(seconds: 3));
      await tester.pump();
      expect(
        diagnostics.events.where(
          (event) => event.phase == DiagnosticPhase.recovered,
        ),
        hasLength(1),
      );
    });
  }
  testWidgets('mid-stream recovery waits 2, 4, 8 seconds, then stops', (
    tester,
  ) async {
    final engine = FakeEngine();
    final resolver = _Resolver();
    final player = PlayerController(engine, resolver, MemoryLibrary());
    addTearDown(() async {
      await player.shutdown();
      player.dispose();
    });
    await player.start([_track], 0);
    engine.positionController.add(const Duration(seconds: 42));
    for (final seconds in [2, 4, 8]) {
      final calls = resolver.calls;
      engine.errorController.add('tcp: connection reset by peer');
      await tester.pump();
      expect(engine.active, isFalse);
      await tester.pump(Duration(milliseconds: seconds * 1000 - 1));
      expect(resolver.calls, calls);
      await tester.pump(const Duration(milliseconds: 1));
      expect(resolver.calls, calls + 1);
      expect(engine.sought, const Duration(seconds: 42));
      expect(engine.active, isTrue);
    }
    engine.errorController.add('HTTP 503');
    await tester.pump();
    await tester.pump(const Duration(minutes: 1));
    expect(resolver.calls, 4);
    expect(player.loading, isFalse);
    expect(player.errorMessage, isNotNull);
    expect(engine.active, isFalse);
    await player.play();
    expect(resolver.calls, 5);
    expect(player.errorMessage, isNull);
  });

  testWidgets('initial API failures share the bounded delayed retry policy', (
    tester,
  ) async {
    final resolver = _Resolver()
      ..failure = const AppFailure.localized(MessageKey.networkFailed);
    final player = PlayerController(FakeEngine(), resolver, MemoryLibrary());
    addTearDown(() async {
      await player.shutdown();
      player.dispose();
    });
    final opening = player.start([_track], 0);
    await tester.pump();
    expect(resolver.calls, 1);
    for (final seconds in [2, 4, 8]) {
      final calls = resolver.calls;
      await tester.pump(Duration(milliseconds: seconds * 1000 - 1));
      expect(resolver.calls, calls);
      await tester.pump(const Duration(milliseconds: 1));
      expect(resolver.calls, calls + 1);
    }
    await opening;
    expect(player.errorMessage?.key, MessageKey.networkFailed);
    expect(player.loading, isFalse);
  });

  for (final message in [
    'HTTP 401 https://media.example/audio',
    'HTTP 412 Precondition Failed',
    'HTTP 429 Too Many Requests',
    'https://media.example/audio: decoder failed',
    'Failed to open codec.',
  ]) {
    testWidgets('access or URL-only engine failure is terminal: $message', (
      tester,
    ) async {
      final engine = FakeEngine();
      final resolver = _Resolver();
      final player = PlayerController(engine, resolver, MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([_track], 0);
      engine.errorController.add(message);
      await tester.pump();
      await tester.pump(const Duration(seconds: 15));
      expect(resolver.calls, 1);
      expect(player.errorMessage, isNotNull);
    });
  }

  testWidgets('local Bilibili audio open failures do not trigger CDN retries', (
    tester,
  ) async {
    final engine = FakeEngine();
    final resolver = _Resolver()..source = 'C:/fixture/saved.m4a';
    final player = PlayerController(engine, resolver, MemoryLibrary());
    addTearDown(() async {
      await player.shutdown();
      player.dispose();
    });
    await player.start([_track], 0);
    engine.errorController.add('Failed to open C:/fixture/saved.m4a.');
    await tester.pump();
    await tester.pump(const Duration(minutes: 1));
    expect(resolver.calls, 1);
    expect(player.errorMessage?.key, MessageKey.decodeFailed);
  });

  for (final message in [
    'HTTP 403 https://media.example/audio',
    'HTTP error 403 Forbidden https://media.example/audio',
    'HTTP error 404 Not Found',
    'HTTP 410 Gone',
    'Failed to open https://media.example/audio.',
  ]) {
    testWidgets(
      'remote CDN failure refreshes and preserves position: $message',
      (tester) async {
        final engine = FakeEngine();
        final resolver = _Resolver();
        final player = PlayerController(engine, resolver, MemoryLibrary());
        addTearDown(() async {
          await player.shutdown();
          player.dispose();
        });
        await player.start([_track], 0);
        engine.positionController.add(const Duration(seconds: 42));
        await tester.pump();
        engine.errorController.add(message);
        await tester.pump();
        expect(resolver.calls, 1);
        await tester.pump(const Duration(seconds: 2));
        expect(resolver.calls, 2);
        expect(engine.sought, const Duration(seconds: 42));
        expect(player.errorMessage, isNull);
        expect(engine.active, isTrue);
      },
    );
  }

  testWidgets('CDN rejection cannot retry a fresh API entitlement denial', (
    tester,
  ) async {
    final engine = FakeEngine();
    final resolver = _Resolver();
    final player = PlayerController(engine, resolver, MemoryLibrary());
    addTearDown(() async {
      await player.shutdown();
      player.dispose();
    });
    await player.start([_track], 0);
    resolver.failure = const AppFailure.localized(MessageKey.restrictedContent);
    engine.errorController.add('HTTP 403 Forbidden');
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(minutes: 1));
    expect(resolver.calls, 2);
    expect(player.errorMessage?.key, MessageKey.restrictedContent);
    expect(engine.active, isFalse);
  });

  testWidgets('errors emitted during every engine open exhaust three retries', (
    tester,
  ) async {
    final resolver = _Resolver();
    final engine = _OpeningFailureEngine();
    final player = PlayerController(engine, resolver, MemoryLibrary());
    addTearDown(() async {
      await player.shutdown();
      player.dispose();
    });
    final opening = player.start([_track], 0);
    await tester.pump();
    expect(resolver.calls, 1);
    for (final seconds in [2, 4, 8]) {
      final calls = resolver.calls;
      await tester.pump(Duration(seconds: seconds));
      expect(resolver.calls, calls + 1);
      expect(engine.active, isFalse);
    }
    await opening;
    expect(player.errorMessage, isNotNull);
    expect(player.loading, isFalse);
  });

  testWidgets(
    'API failures while recovering preserve progress and coalesce errors',
    (tester) async {
      final engine = FakeEngine();
      final resolver = _Resolver();
      final player = PlayerController(engine, resolver, MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([_track], 0);
      engine.positionController.add(const Duration(minutes: 59, seconds: 55));
      resolver.failure = const AppFailure.localized(MessageKey.networkFailed);
      engine.errorController.add('HTTP 403 expired');
      engine.errorController.add('HTTP 503');
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(resolver.calls, 2);
      await tester.pump(const Duration(seconds: 4));
      expect(resolver.calls, 3);
      resolver.failure = null;
      await tester.pump(const Duration(seconds: 8));
      expect(resolver.calls, 4);
      expect(engine.sought, const Duration(minutes: 59, seconds: 55));
      expect(engine.active, isTrue);
      expect(player.errorMessage, isNull);
    },
  );

  for (final interruption in ['none', 'pause', 'buffering', 'seek', 'stall']) {
    testWidgets(
      'retry budget requires healthy progress, interruption: $interruption',
      (tester) async {
        final engine = FakeEngine();
        final resolver = _Resolver();
        final player = PlayerController(
          engine,
          resolver,
          MemoryLibrary(),
          clock: tester.binding.clock.now,
        );
        addTearDown(() async {
          await player.shutdown();
          player.dispose();
        });
        await player.start([_track], 0);
        engine.errorController.add('HTTP 503');
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        for (var second = 1; second <= 31; second++) {
          if (second == 20) {
            switch (interruption) {
              case 'pause':
                await player.pause();
                await player.play();
              case 'buffering':
                engine.bufferingController.add(true);
                engine.bufferingController.add(false);
              case 'seek':
                await player.seek(const Duration(seconds: 19));
              case 'stall':
                await tester.pump(const Duration(minutes: 1));
              default:
                break;
            }
          }
          await tester.pump(const Duration(seconds: 1));
          engine.positionController.add(Duration(seconds: second));
        }
        engine.errorController.add('HTTP 503');
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        expect(resolver.calls, interruption == 'none' ? 3 : 2);
        if (interruption != 'none') {
          await tester.pump(const Duration(seconds: 2));
          expect(resolver.calls, 3);
        }
      },
    );
  }

  testWidgets('local transport failures never request another source', (
    tester,
  ) async {
    final engine = FakeEngine();
    final resolver = _Resolver();
    final player = PlayerController(engine, resolver, MemoryLibrary());
    addTearDown(() async {
      await player.shutdown();
      player.dispose();
    });
    await player.start(const [
      Track(
        id: 'local',
        title: 'Local',
        kind: SourceKind.local,
        source: 'audio.m4a',
      ),
    ], 0);
    engine.errorController.add('HTTP 503');
    await tester.pump();
    await tester.pump(const Duration(minutes: 1));
    expect(resolver.calls, 1);
    expect(player.errorMessage, isNotNull);
  });

  for (final action in ['pause', 'stop', 'shutdown']) {
    testWidgets('$action cancels a pending recovery immediately', (
      tester,
    ) async {
      final engine = FakeEngine();
      final resolver = _Resolver();
      final player = PlayerController(engine, resolver, MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([_track], 0);
      engine.errorController.add('HTTP 503');
      await tester.pump();
      await switch (action) {
        'pause' => player.pause(),
        'stop' => player.stop(),
        _ => tester.runAsync(player.shutdown),
      };
      await tester.pump(const Duration(minutes: 1));
      expect(resolver.calls, 1);
      expect(engine.active, isFalse);
      expect(player.loading, isFalse);
    });
  }

  for (final key in [
    MessageKey.loginRequired,
    MessageKey.riskControl,
    MessageKey.riskRejected,
    MessageKey.restrictedContent,
    MessageKey.itemUnavailable,
    MessageKey.requestRejected,
  ]) {
    testWidgets('$key is terminal without retries', (tester) async {
      final resolver = _Resolver()..failure = AppFailure.localized(key);
      final player = PlayerController(FakeEngine(), resolver, MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      final opening = player.start([_track], 0);
      await tester.pump();
      expect(resolver.calls, 1);
      expect(player.loading, isFalse);
      await opening;
      expect(player.errorMessage?.key, key);
    });
  }
}
