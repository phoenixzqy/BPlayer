import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:bplayer/core/mobile_audio.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/mobile_audio_coordinator.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/features/settings/settings_controller.dart';
import 'package:bplayer/infrastructure/playback/mobile_audio_service.dart';
import 'package:bplayer/infrastructure/playback/mobile_audio_session.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

const track = Track(
  id: 'chapter',
  title: 'A chapter',
  kind: SourceKind.local,
  source: '/private/audio.m4a',
  duration: Duration(minutes: 5),
);
const secondTrack = Track(
  id: 'second',
  title: 'Next chapter',
  kind: SourceKind.local,
  source: '/private/next.m4a',
  duration: Duration(minutes: 5),
);

class FakeSession implements MobileAudioSession {
  final controller = StreamController<MobileAudioEvent>.broadcast(sync: true);
  bool granted = true;
  int activations = 0;
  int deactivations = 0;
  Completer<bool>? pending;
  Set<String>? expectedRoute;
  @override
  Stream<MobileAudioEvent> get events => controller.stream;
  @override
  Future<bool> activate({Set<String>? expectedRoute}) async {
    activations++;
    this.expectedRoute = expectedRoute;
    return pending?.future ?? granted;
  }

  @override
  Future<void> deactivate() async => deactivations++;
  @override
  Future<void> dispose() => controller.close();

  void interrupt(
    bool begin, [
    MobileInterruption kind = MobileInterruption.pause,
  ]) {
    controller.add(MobileInterruptionEvent(begin, kind));
  }

  void lose([String? id = 'headphones']) => controller.add(
    MobileRouteEvent(
      removed: id == null ? const {} : {id},
      becomingNoisy: true,
    ),
  );
  void connect([String id = 'headphones']) =>
      controller.add(MobileRouteEvent(added: {id}));
}

class FakeNetworkLock implements PlaybackNetworkLock {
  final states = <bool>[];
  @override
  Future<void> setActive(bool active) async => states.add(active);
  @override
  Future<void> dispose() async {
    if (states.isEmpty || states.last != false) states.add(false);
  }
}

class StreamingResolver extends FakeResolver {
  @override
  Future<PlaybackSource> resolve(Track track) async =>
      const PlaybackSource('https://media.example/audio.m4a');
}

class Rig {
  Rig() {
    player = PlayerController(
      engine,
      FakeResolver(),
      MemoryLibrary(),
      audioFocus: session,
    );
    coordinator = MobileAudioCoordinator(player, session, clock: () => now);
  }
  final engine = FakeEngine();
  final session = FakeSession();
  late final PlayerController player;
  late final MobileAudioCoordinator coordinator;
  DateTime now = DateTime(2026);
  Future<void> start() => player.start([track, secondTrack], 0);
  Future<void> close() async {
    await coordinator.dispose();
    await player.shutdown();
    player.dispose();
    await session.dispose();
  }
}

class HeldSeekEngine extends FakeEngine {
  final seekEntered = Completer<void>();
  final seekReady = Completer<void>();
  bool? playingWhenSeekStarted;
  @override
  Future<void> seek(Duration position) async {
    playingWhenSeekStarted = active;
    seekEntered.complete();
    await seekReady.future;
    await super.seek(position);
    if (playingWhenSeekStarted!) await play();
  }
}

class HeldProgress extends MemoryLibrary {
  Completer<void>? gate;
  @override
  Future<void> savePosition(String trackId, Duration position) async {
    await gate?.future;
    await super.savePosition(trackId, position);
  }
}

void main() {
  test(
    'platform switcher detaches old account metadata and commands',
    () async {
      final a = Rig();
      final b = Rig();
      final oldHandler = BPlayerAudioHandler(a.player);
      final nextHandler = BPlayerAudioHandler(b.player);
      final platform = SwitchAudioHandler(oldHandler);
      await a.start();
      await oldHandler.close();
      await a.player.pause();
      platform.inner = BaseAudioHandler();
      await platform.play();
      expect(a.engine.active, isFalse);
      await b.start();
      platform.inner = nextHandler;
      await platform.pause();
      expect(b.engine.active, isFalse);
      await platform.play();
      expect(b.engine.active, isTrue);
      expect(a.engine.active, isFalse);
      await oldHandler.play();
      expect(a.engine.active, isFalse);
      await nextHandler.close();
      platform.inner = BaseAudioHandler();
      await a.close();
      await b.close();
    },
  );

  test('desktop factories do not initialize mobile plugins', () async {
    expect(await PlatformMobileAudioSession.create(), isNull);
    final rig = Rig();
    addTearDown(rig.close);
    expect(
      await MobileAudioService.initialize(
        player: rig.player,
        session: null,
        notificationChannelName: 'Test playback',
        likeAlbumTitle: 'Like',
      ),
      isNull,
    );
    expect(await PlatformPlaybackNetworkLock.create(), isNull);
  });

  test(
    'failed native initialization detaches controls and releases focus',
    () async {
      final rig = Rig();
      addTearDown(rig.close);
      await rig.start();
      await rig.player.pause();
      late BPlayerAudioHandler handler;
      final failure = StateError('native initialization fixture failure');
      final before = rig.session.deactivations;
      await expectLater(
        MobileAudioService.initializeBinding(
          player: rig.player,
          session: rig.session,
          initializePlatform: (value) async {
            handler = value;
            // A native callback may arrive before initialization reports failure.
            await handler.play();
            expect(rig.engine.active, isTrue);
            throw failure;
          },
        ),
        throwsA(same(failure)),
      );
      expect(rig.engine.active, isFalse);
      expect(rig.session.deactivations, before + 1);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
      expect(handler.mediaItem.value, isNull);
      await handler.play();
      expect(rig.engine.active, isFalse);
      await rig.player.start([secondTrack], 0);
      expect(
        handler.mediaItem.value,
        isNull,
        reason: 'metadata listener detached',
      );
      expect(handler.playbackState.value.playing, isFalse);
    },
  );

  test(
    'focus denial is explicit and prevents initial playback and resume',
    () async {
      final rig = Rig();
      addTearDown(rig.close);
      rig.session.granted = false;
      await rig.start();
      expect(rig.engine.active, isFalse);
      expect(rig.player.errorMessage?.key, MessageKey.mobileAudioFocusDenied);
      rig.session.granted = true;
      await rig.player.play();
      expect(rig.player.errorMessage, isNull);
      expect(rig.engine.active, isTrue);
      await rig.player.pause();
      rig.session.granted = false;
      await expectLater(rig.player.play(), throwsA(isA<AppFailure>()));
      expect(rig.engine.active, isFalse);
      expect(rig.player.errorMessage?.key, MessageKey.mobileAudioFocusDenied);
      rig.session.granted = true;
      await rig.player.play();
      expect(rig.player.errorMessage, isNull);
      expect(rig.engine.active, isTrue);
    },
  );

  test(
    'pause during pre-open persistence prevents a later automatic start',
    () async {
      final engine = FakeEngine();
      final repository = HeldProgress();
      final player = PlayerController(engine, FakeResolver(), repository);
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([track], 0);
      repository.gate = Completer<void>();
      final start = player.start([secondTrack], 0);
      final pause = player.pause();
      repository.gate!.complete();
      await start;
      await pause;
      expect(engine.active, isFalse);
      expect(player.current?.id, secondTrack.id);
    },
  );

  test(
    'seek resumes through controller focus rather than the engine',
    () async {
      final engine = HeldSeekEngine();
      final session = FakeSession();
      final player = PlayerController(
        engine,
        FakeResolver(),
        MemoryLibrary(),
        audioFocus: session,
      );
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
        await session.dispose();
      });
      await player.start([track], 0);
      final seek = player.seek(const Duration(seconds: 20));
      await engine.seekEntered.future;
      final pause = player.pause();
      engine.seekReady.complete();
      await seek;
      await pause;
      expect(engine.playingWhenSeekStarted, isFalse);
      expect(engine.active, isFalse);
      expect(session.activations, 1);
    },
  );

  testWidgets('pause wins against an in-flight focus request', (tester) async {
    final rig = Rig();
    addTearDown(rig.close);
    rig.session.pending = Completer<bool>();
    final start = rig.start();
    await tester.pump();
    expect(rig.session.activations, 1);
    final pause = rig.player.pause();
    rig.session.pending!.complete(true);
    await start;
    await pause;
    expect(rig.engine.active, isFalse);
    expect(rig.player.isPlaying, isFalse);
  });

  testWidgets('session failures stop audio and invalidate reconnect intent', (
    tester,
  ) async {
    final rig = Rig();
    addTearDown(rig.close);
    await rig.start();
    rig.session.controller.addError(StateError('session fixture failure'));
    await tester.pump();
    expect(rig.engine.active, isFalse);
    expect(rig.player.errorMessage?.key, MessageKey.mobileAudioFailed);
    rig.session.connect();
    await tester.pump(const Duration(seconds: 1));
    expect(rig.engine.active, isFalse);
  });

  for (final kind in [MobileInterruption.pause, MobileInterruption.duck]) {
    testWidgets('$kind interruption resumes only the suspended play', (
      tester,
    ) async {
      final rig = Rig();
      addTearDown(rig.close);
      await rig.start();
      rig.session.interrupt(true, kind);
      await tester.pump();
      expect(rig.engine.active, isFalse);
      expect(
        rig.session.deactivations,
        0,
        reason: 'retain focus gain callback',
      );
      rig.session.interrupt(false, kind);
      await tester.pump(const Duration(seconds: 1));
      expect(rig.engine.active, isTrue);
      expect(rig.session.activations, 2);
    });
  }

  testWidgets('iOS unknown begin permits resume only with shouldResume end', (
    tester,
  ) async {
    final rig = Rig();
    addTearDown(rig.close);
    await rig.start();
    rig.session.interrupt(true, MobileInterruption.unknown);
    await tester.pump();
    rig.session.interrupt(false, MobileInterruption.pause);
    await tester.pump(const Duration(seconds: 1));
    expect(rig.engine.active, isTrue);
    rig.session.interrupt(true);
    await tester.pump();
    rig.session.interrupt(false, MobileInterruption.unknown);
    await tester.pump(const Duration(seconds: 1));
    expect(rig.engine.active, isFalse);
  });

  testWidgets('same routed headset resumes after disconnect debounce', (
    tester,
  ) async {
    final rig = Rig();
    addTearDown(rig.close);
    await rig.start();
    rig.session.lose();
    await tester.pump();
    expect(rig.engine.active, isFalse);
    rig.session.connect();
    await tester.pump(const Duration(milliseconds: 200));
    expect(rig.engine.active, isFalse);
    await tester.pump(const Duration(milliseconds: 400));
    expect(rig.engine.active, isTrue);
    expect(rig.session.expectedRoute, {'headphones'});
  });

  testWidgets('duplicate noisy callback preserves known lost-route identity', (
    tester,
  ) async {
    final rig = Rig();
    addTearDown(rig.close);
    await rig.start();
    rig.session.lose();
    await tester.pump();
    rig.session.lose(null);
    rig.session.connect();
    await tester.pump(const Duration(seconds: 1));
    expect(rig.engine.active, isTrue);
  });

  testWidgets('focus or route revalidation denial prevents automatic resume', (
    tester,
  ) async {
    final rig = Rig();
    addTearDown(rig.close);
    await rig.start();
    rig.session.lose();
    await tester.pump();
    rig.session.granted = false;
    rig.session.connect();
    await tester.pump(const Duration(seconds: 1));
    expect(rig.engine.active, isFalse);
    expect(rig.player.errorMessage?.key, MessageKey.mobileAudioFocusDenied);
  });

  testWidgets(
    'duplicate interruption begin never resumes at an ambiguous end',
    (tester) async {
      final rig = Rig();
      addTearDown(rig.close);
      await rig.start();
      rig.session.interrupt(true);
      await tester.pump();
      rig.session.interrupt(true);
      await tester.pump();
      rig.session.interrupt(false);
      await tester.pump(const Duration(seconds: 1));
      expect(rig.engine.active, isFalse);
    },
  );

  test(
    'late completion after a manual pause does not advance or play',
    () async {
      final rig = Rig();
      addTearDown(rig.close);
      await rig.start();
      await rig.player.pause();
      rig.engine.completedController.add(true);
      await Future<void>.delayed(Duration.zero);
      expect(rig.player.current?.id, track.id);
      expect(rig.engine.active, isFalse);
    },
  );

  for (final invalidation in [
    'pause',
    'sleep',
    'error',
    'new device',
    'expired',
  ]) {
    testWidgets('$invalidation invalidates a route resume', (tester) async {
      final rig = Rig();
      addTearDown(rig.close);
      await rig.start();
      rig.session.lose();
      await tester.pump();
      switch (invalidation) {
        case 'pause':
          await rig.player.pause();
        case 'sleep':
          rig.player.sleep(Duration.zero);
          await tester.pump(const Duration(milliseconds: 1));
        case 'error':
          rig.engine.errorController.add('decode failed');
          await tester.pump();
        case 'new device':
          rig.session.connect('different car');
        case 'expired':
          rig.now = rig.now.add(const Duration(minutes: 11));
      }
      rig.session.connect();
      await tester.pump(const Duration(seconds: 1));
      expect(rig.engine.active, isFalse);
    });
  }

  testWidgets('paused before disconnect and arbitrary additions never start', (
    tester,
  ) async {
    final rig = Rig();
    addTearDown(rig.close);
    await rig.start();
    await rig.player.pause();
    rig.session.connect();
    rig.session.lose();
    await tester.pump();
    rig.session.connect();
    await tester.pump(const Duration(seconds: 1));
    expect(rig.engine.active, isFalse);
  });

  testWidgets('Android noisy event cannot infer route from device inventory', (
    tester,
  ) async {
    final rig = Rig();
    addTearDown(rig.close);
    await rig.start();
    rig.session.lose(null);
    await tester.pump();
    rig.session.connect();
    await tester.pump(const Duration(seconds: 1));
    expect(rig.engine.active, isFalse);
    await rig.player.play();
    expect(rig.engine.active, isTrue, reason: 'AVRCP/manual play still works');
  });

  testWidgets('route and interruption must both clear before resume', (
    tester,
  ) async {
    final rig = Rig();
    addTearDown(rig.close);
    await rig.start();
    rig.session.lose();
    await tester.pump();
    rig.session.interrupt(true);
    rig.session.connect();
    await tester.pump(const Duration(seconds: 1));
    expect(rig.engine.active, isFalse);
    rig.session.interrupt(false);
    await tester.pump(const Duration(seconds: 1));
    expect(rig.engine.active, isTrue);
  });

  testWidgets('manual pause during reconnect debounce and focus wait wins', (
    tester,
  ) async {
    final rig = Rig();
    addTearDown(rig.close);
    await rig.start();
    rig.session.lose();
    await tester.pump();
    rig.session.pending = Completer<bool>();
    rig.session.connect();
    await tester.pump(const Duration(seconds: 1));
    final pause = rig.player.pause();
    rig.session.pending!.complete(true);
    await pause;
    await tester.pump();
    expect(rig.engine.active, isFalse);
  });

  testWidgets('route flap cancels the earlier reconnect timer', (tester) async {
    final rig = Rig();
    addTearDown(rig.close);
    await rig.start();
    rig.session.lose();
    await tester.pump();
    rig.session.connect();
    await tester.pump(const Duration(milliseconds: 100));
    rig.session.lose();
    await tester.pump(const Duration(seconds: 1));
    expect(rig.engine.active, isFalse);
    rig.session.connect();
    await tester.pump(const Duration(seconds: 1));
    expect(rig.engine.active, isTrue);
  });

  testWidgets('sleep expiry cancels an in-flight initial focus grant', (
    tester,
  ) async {
    final rig = Rig();
    addTearDown(rig.close);
    rig.session.pending = Completer<bool>();
    final start = rig.start();
    await tester.pump();
    rig.player.sleep(Duration.zero);
    await tester.pump(const Duration(milliseconds: 1));
    rig.session.pending!.complete(true);
    await start;
    await tester.pump();
    expect(rig.engine.active, isFalse);
  });

  test('disposed coordinator cannot resume on stale callbacks', () async {
    final rig = Rig();
    await rig.start();
    rig.session.lose();
    await Future<void>.delayed(Duration.zero);
    rig.session.connect();
    await rig.coordinator.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(rig.engine.active, isFalse);
    await rig.player.shutdown();
    rig.player.dispose();
    await rig.session.dispose();
  });

  testWidgets(
    'system handler controls the controller and publishes stable metadata',
    (tester) async {
      final rig = Rig();
      addTearDown(rig.close);
      final handler = BPlayerAudioHandler(rig.player, clock: () => rig.now);
      addTearDown(handler.close);
      await rig.start();
      expect(handler.mediaItem.value?.id, '/chapter');
      expect(handler.mediaItem.value?.id, isNot(contains('/private')));
      expect(handler.mediaItem.value?.title, track.title);
      expect(handler.playbackState.value.playing, isTrue);
      await handler.onTaskRemoved();
      expect(rig.engine.active, isTrue);
      expect(handler.playbackState.value.playing, isTrue);
      await handler.pause();
      expect(rig.engine.active, isFalse);
      await handler.click();
      expect(rig.engine.active, isTrue);
      await handler.seek(const Duration(seconds: 40));
      expect(rig.engine.sought, const Duration(seconds: 40));
      await handler.fastForward();
      expect(rig.engine.sought, const Duration(seconds: 70));
      await handler.rewind();
      expect(rig.engine.sought, const Duration(seconds: 55));
      await handler.setSpeed(1.5);
      expect(rig.engine.rate, 1.5);
      await handler.skipToNext();
      expect(rig.player.current?.id, secondTrack.id);
      await handler.stop();
      expect(rig.engine.active, isFalse);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
      await handler.play();
      expect(rig.engine.active, isTrue);
    },
  );

  test('system metadata localizes the permanent like album title', () async {
    final rig = Rig();
    addTearDown(rig.close);
    final handler = BPlayerAudioHandler(rig.player, likeAlbumTitle: '喜欢');
    addTearDown(handler.close);
    await rig.player.startAlbum(Album.like.copyWith(tracks: [track]));
    expect(handler.mediaItem.value?.album, '喜欢');
  });

  test('changing language republishes active like album metadata', () async {
    final rig = Rig();
    addTearDown(rig.close);
    final settings = SettingsController();
    addTearDown(settings.dispose);
    final service = await MobileAudioService.initializeBinding(
      player: rig.player,
      session: rig.session,
      likeAlbumTitle: lookupAppLocalizations(settings.locale).likeAlbum,
      initializePlatform: (_) async {},
    );
    addTearDown(service.dispose);
    service.bindLikeAlbumTitle(
      settings,
      () => lookupAppLocalizations(settings.locale).likeAlbum,
    );
    await rig.player.startAlbum(Album.like.copyWith(tracks: [track]));
    final before = service.handler.mediaItem.value;
    expect(before?.album, 'like');
    await settings.setLanguage('zh');
    expect(service.handler.mediaItem.value?.album, '喜欢');
    expect(service.handler.mediaItem.value?.id, before?.id);
    expect(rig.engine.active, isTrue);
    await settings.setLanguage('en');
    expect(service.handler.mediaItem.value?.album, 'like');
  });

  test('stream playback owns Wi-Fi only while active', () async {
    final engine = FakeEngine();
    final player = PlayerController(
      engine,
      StreamingResolver(),
      MemoryLibrary(),
    );
    final networkLock = FakeNetworkLock();
    final handler = BPlayerAudioHandler(player, networkLock: networkLock);
    addTearDown(() async {
      await handler.close();
      await player.shutdown();
      player.dispose();
    });
    await player.start([
      const Track(
        id: 'remote',
        title: 'Remote chapter',
        kind: SourceKind.bilibili,
        source: 'BV1xx411c7mD',
      ),
    ], 0);
    await handler.settleNetworkLock();
    expect(networkLock.states, [true]);
    await handler.onTaskRemoved();
    expect(networkLock.states, [true]);
    await handler.pause();
    await handler.settleNetworkLock();
    expect(networkLock.states, [true, false]);
    await handler.play();
    await handler.settleNetworkLock();
    expect(networkLock.states, [true, false, true]);
    await handler.close();
    expect(networkLock.states, [true, false, true, false]);
  });

  test('local playback never owns the Wi-Fi lock', () async {
    final engine = FakeEngine();
    final player = PlayerController(engine, FakeResolver(), MemoryLibrary());
    final networkLock = FakeNetworkLock();
    final handler = BPlayerAudioHandler(player, networkLock: networkLock);
    addTearDown(() async {
      await handler.close();
      await player.shutdown();
      player.dispose();
    });
    await player.start([track], 0);
    await handler.settleNetworkLock();
    expect(networkLock.states, isEmpty);
  });

  testWidgets(
    'continuous positions are extrapolated, not continuously broadcast',
    (tester) async {
      final rig = Rig();
      addTearDown(rig.close);
      final handler = BPlayerAudioHandler(rig.player, clock: () => rig.now);
      addTearDown(handler.close);
      await rig.start();
      final states = <PlaybackState>[];
      final subscription = handler.playbackState.listen(states.add);
      addTearDown(subscription.cancel);
      await tester.pump();
      final before = states.length;
      for (var i = 1; i <= 100; i++) {
        rig.now = rig.now.add(const Duration(milliseconds: 250));
        rig.engine.positionController.add(Duration(milliseconds: i * 250));
      }
      await tester.pump();
      expect(states.length, before);
      rig.now = rig.now.add(const Duration(seconds: 1));
      rig.engine.positionController.add(const Duration(minutes: 2));
      await tester.pump();
      expect(states.length, before + 1);
    },
  );
}
