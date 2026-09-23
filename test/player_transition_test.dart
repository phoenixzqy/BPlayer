import 'dart:async';

import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

const a = Track(
  id: 'a',
  title: 'A',
  kind: SourceKind.local,
  source: 'a.wav',
  duration: Duration(minutes: 2),
);
const b = Track(
  id: 'b',
  title: 'B',
  kind: SourceKind.local,
  source: 'b.wav',
  duration: Duration(minutes: 2),
);
const c = Track(
  id: 'c',
  title: 'C',
  kind: SourceKind.local,
  source: 'c.wav',
  duration: Duration(minutes: 2),
);

class HeldRepository extends MemoryLibrary {
  Completer<void>? gate;
  final entered = Completer<void>();
  @override
  Future<void> savePosition(String trackId, Duration position) async {
    if (gate != null) {
      if (!entered.isCompleted) entered.complete();
      await gate!.future;
    }
    await super.savePosition(trackId, position);
  }

  void release() {
    final pending = gate;
    gate = null;
    if (pending != null && !pending.isCompleted) pending.complete();
  }
}

class ControlledResolver implements PlaybackResolver {
  final calls = <String>[];
  Completer<PlaybackSource>? pendingB;
  final enteredB = Completer<void>();
  bool failB = false;
  @override
  Future<PlaybackSource> resolve(Track track) async {
    calls.add(track.id);
    if (track.id == b.id) {
      if (!enteredB.isCompleted) enteredB.complete();
      if (pendingB != null) return pendingB!.future;
      if (failB) throw const AppFailure('B is unavailable');
    }
    return PlaybackSource(track.source);
  }
}

class OpenErrorEngine extends FakeEngine {
  bool fail = true;
  int opens = 0;
  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) async {
    opens++;
    await super.open(source, initialPosition: initialPosition);
    if (fail) {
      errorController.add('audio device unavailable');
      throw const AppFailure.localized(MessageKey.playbackFailed);
    }
  }
}

class CompletionEngine extends FakeEngine {
  bool finishDuringRateChange = false;
  @override
  Future<void> setRate(double rate) async {
    await super.setRate(rate);
    if (finishDuringRateChange) completedController.add(true);
  }
}

class SeekFailureEngine extends FakeEngine {
  String? seekError;
  @override
  Future<void> seek(Duration position) async {
    if (seekError != null) {
      final message = seekError!;
      seekError = null;
      errorController.add(message);
      throw StateError(message);
    }
    await super.seek(position);
  }
}

class LoadingEngine extends FakeEngine {
  final entered = Completer<void>();
  final ready = Completer<void>();
  int seekCalls = 0;

  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) async {
    await super.open(source, initialPosition: initialPosition);
    entered.complete();
    await ready.future;
  }

  @override
  Future<void> seek(Duration position) async {
    seekCalls++;
    await super.seek(position);
  }
}

class ShutdownRaceEngine extends FakeEngine {
  final openedSources = <String>[];
  final stopped = Completer<void>();
  bool disposed = false;
  final events = <String>[];

  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) async {
    events.add(disposed ? 'open-after-dispose' : 'open');
    openedSources.add(source.uri);
    await super.open(source, initialPosition: initialPosition);
  }

  @override
  Future<void> seek(Duration position) async {
    events.add(disposed ? 'seek-after-dispose' : 'seek');
    await super.seek(position);
  }

  @override
  Future<void> stop() async {
    if (!stopped.isCompleted) stopped.complete();
    await super.stop();
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    events.add('dispose');
    await super.dispose();
  }
}

class HeldSeekEngine extends ShutdownRaceEngine {
  final entered = Completer<void>();
  final release = Completer<void>();

  @override
  Future<void> seek(Duration position) async {
    if (!entered.isCompleted) {
      entered.complete();
      await release.future;
    }
    await super.seek(position);
  }
}

void main() {
  test(
    'shutdown cancels a stuck resolution and never reopens disposed audio',
    () async {
      final engine = ShutdownRaceEngine();
      final resolver = ControlledResolver()
        ..pendingB = Completer<PlaybackSource>();
      final player = PlayerController(engine, resolver, MemoryLibrary());
      final starting = player.start([b], 0);
      await resolver.enteredB.future;
      await player.shutdown();
      expect(engine.stopped.isCompleted, isTrue);
      expect(engine.disposed, isTrue);
      resolver.pendingB!.complete(PlaybackSource(b.source));
      await starting;
      expect(
        engine.openedSources,
        isEmpty,
        reason: 'A cancelled request never reaches the engine',
      );
      expect(engine.events.where((e) => e.endsWith('after-dispose')), isEmpty);
      player.dispose();
    },
  );

  test(
    'shutdown during a held seek drains before disposing the engine',
    () async {
      final engine = HeldSeekEngine();
      final player = PlayerController(engine, FakeResolver(), MemoryLibrary());
      await player.start([a], 0);
      final seeking = player.seek(const Duration(seconds: 30));
      await engine.entered.future;
      final closing = player.shutdown();
      var closed = false;
      unawaited(closing.then((_) => closed = true));
      await Future<void>.delayed(Duration.zero);
      expect(closed, isFalse, reason: 'Shutdown waits for the native seek');
      expect(engine.disposed, isFalse);
      engine.release.complete();
      await seeking;
      await closing;
      expect(engine.disposed, isTrue);
      expect(engine.events.where((e) => e.endsWith('after-dispose')), isEmpty);
      expect(identical(player.shutdown(), player.shutdown()), isTrue);
      await player.shutdown();
      player.dispose();
    },
  );

  test(
    'a terminal native error cannot leave audible playback behind a frozen UI',
    () async {
      final engine = FakeEngine();
      final player = PlayerController(engine, FakeResolver(), MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([a], 0);
      engine.positionController.add(const Duration(seconds: 22));
      engine.errorController.add('Decoder failed');
      await Future<void>.delayed(Duration.zero);
      expect(player.error, isNotNull);
      expect(engine.active, isFalse);
      expect(player.isPlaying, isFalse);
      await player.toggle();
      engine.positionController.add(const Duration(seconds: 23));
      expect(player.error, isNull);
      expect(player.isPlaying, isTrue);
      expect(player.position.value, const Duration(seconds: 23));
    },
  );

  test(
    'a failed playing seek stops audio and retry keeps the requested target',
    () async {
      final engine = SeekFailureEngine();
      final player = PlayerController(engine, FakeResolver(), MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([a], 0);
      engine.seekError = 'Decoder failed';
      await player.seek(const Duration(seconds: 80));
      expect(engine.active, isFalse);
      expect(player.isPlaying, isFalse);
      expect(player.position.value, const Duration(seconds: 80));
      await player.toggle();
      expect(engine.sought, const Duration(seconds: 80));
      expect(player.isPlaying, isTrue);
    },
  );

  test('an expiry retry during a paused seek must remain paused', () async {
    const track = Track(
      id: 'live-paused',
      title: 'Public fixture',
      kind: SourceKind.bilibili,
      source: 'BV1xx411c7mD',
      duration: Duration(hours: 1),
    );
    final engine = SeekFailureEngine();
    final player = PlayerController(engine, FakeResolver(), MemoryLibrary());
    addTearDown(() async {
      await player.shutdown();
      player.dispose();
    });
    await player.start([track], 0);
    await player.toggle();
    engine.seekError = 'HTTP 403 expired';
    await player.seek(const Duration(minutes: 48));
    expect(player.error, isNull);
    expect(player.position.value, const Duration(minutes: 48));
    expect(engine.active, isFalse);
    expect(player.isPlaying, isFalse);
  });

  test(
    'seeking a restored chapter preloads at the requested position without autoplay',
    () async {
      final engine = FakeEngine();
      final repository = MemoryLibrary();
      await repository.saveAlbum(
        const Album(id: 'album', title: 'Album', tracks: [a]),
      );
      await repository.saveLastTrack(a.id);
      await repository.savePosition(a.id, const Duration(seconds: 12));
      final player = PlayerController(engine, FakeResolver(), repository);
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.restore(await repository.loadAlbums());
      await player.seek(const Duration(seconds: 70));
      expect(engine.sought, const Duration(seconds: 70));
      expect(player.position.value, const Duration(seconds: 70));
      expect(engine.active, isFalse);
      await player.toggle();
      expect(engine.active, isTrue);
    },
  );
  test(
    'resume is part of load and buffering is independent of readiness',
    () async {
      final engine = LoadingEngine();
      final repository = MemoryLibrary()
        ..progress[a.id] = const Duration(seconds: 40);
      final player = PlayerController(engine, FakeResolver(), repository);
      addTearDown(() async {
        if (!engine.ready.isCompleted) engine.ready.complete();
        await player.shutdown();
        player.dispose();
      });
      final opening = player.start([a], 0);
      await engine.entered.future;
      expect(engine.sought, const Duration(seconds: 40));
      expect(player.loading, isTrue);
      expect(engine.active, isFalse);
      engine.bufferingController.add(true);
      expect(player.buffering, isTrue);
      engine.ready.complete();
      await opening;
      expect(player.loading, isFalse);
      expect(player.buffering, isTrue);
      expect(engine.active, isTrue);
      expect(engine.seekCalls, 0);
      engine.bufferingController.add(false);
      expect(player.buffering, isFalse);
    },
  );

  for (final failure in ['HTTP 403 expired', 'Decoder failed']) {
    test('failed streaming seek retains target through $failure', () async {
      const track = Track(
        id: 'long',
        title: 'Long audio',
        kind: SourceKind.bilibili,
        source: 'BV1xx411c7mD',
        duration: Duration(hours: 1),
      );
      final repository = MemoryLibrary();
      final engine = SeekFailureEngine();
      final player = PlayerController(engine, FakeResolver(), repository);
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([track], 0);
      engine.seekError = failure;
      await player.seek(const Duration(minutes: 30));
      if (failure == 'Decoder failed') {
        expect(player.error, isNotNull);
        await player.toggle();
      }
      expect(engine.sought, const Duration(minutes: 30));
      expect(player.position.value, const Duration(minutes: 30));
      expect(repository.progress[track.id], const Duration(minutes: 30));
      expect(player.error, isNull);
    });
  }

  test(
    'a failed B resolution cannot overwrite B resume with A position',
    () async {
      final repository = MemoryLibrary()
        ..progress[b.id] = const Duration(seconds: 7);
      final resolver = ControlledResolver();
      final engine = FakeEngine();
      final player = PlayerController(engine, resolver, repository);
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([a, b], 0);
      await player.seek(const Duration(seconds: 40));
      resolver.failB = true;
      await player.start([a, b], 1);
      engine.positionController.add(const Duration(seconds: 45));
      await player.persist();
      expect(repository.progress[a.id], const Duration(seconds: 40));
      expect(repository.progress[b.id], const Duration(seconds: 7));
      expect(player.position.value, const Duration(seconds: 7));
      expect(player.error, contains('unavailable'));
    },
  );

  test('B owns its saved position while resolution is in flight', () async {
    final repository = MemoryLibrary()
      ..progress[b.id] = const Duration(seconds: 7);
    final resolver = ControlledResolver()
      ..pendingB = Completer<PlaybackSource>();
    final player = PlayerController(FakeEngine(), resolver, repository);
    Future<void>? opening;
    addTearDown(() async {
      if (!resolver.pendingB!.isCompleted) {
        resolver.pendingB!.completeError(const AppFailure('Unavailable'));
      }
      await opening;
      await player.shutdown();
      player.dispose();
    });
    await player.start([a, b], 0);
    await player.seek(const Duration(seconds: 40));
    opening = player.start([a, b], 1);
    await resolver.enteredB.future;
    await player.persist();
    expect(player.current!.id, b.id);
    expect(player.position.value, const Duration(seconds: 7));
    expect(repository.progress[b.id], const Duration(seconds: 7));
  });

  test(
    'shutdown during B resolution persists B ownership and cannot reopen disposed audio',
    () async {
      final repository = MemoryLibrary()
        ..progress[b.id] = const Duration(seconds: 7);
      final resolver = ControlledResolver()
        ..pendingB = Completer<PlaybackSource>();
      final engine = FakeEngine();
      final player = PlayerController(engine, resolver, repository);
      await player.start([a, b], 0);
      await player.seek(const Duration(seconds: 40));
      final opening = player.start([a, b], 1);
      await resolver.enteredB.future;
      await player.shutdown();
      expect(repository.progress[b.id], const Duration(seconds: 7));
      resolver.pendingB!.complete(const PlaybackSource('b.wav'));
      await opening;
      expect(engine.opened!.uri, 'a.wav');
      player.dispose();
    },
  );

  test(
    'completion during a guarded rate change still advances the queue once',
    () async {
      final engine = CompletionEngine();
      final player = PlayerController(engine, FakeResolver(), MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([a, b], 0);
      engine.finishDuringRateChange = true;
      await player.setRate(1.5);
      await Future<void>.delayed(Duration.zero);
      expect(player.current!.id, b.id);
    },
  );

  test(
    'two Next calls with deferred persistence cannot step past the queue end',
    () async {
      final repository = HeldRepository();
      final player = PlayerController(FakeEngine(), FakeResolver(), repository);
      addTearDown(() async {
        repository.release();
        await player.shutdown();
        player.dispose();
      });
      await player.start([a, b], 0);
      repository.gate = Completer<void>();
      final first = player.next();
      await repository.entered.future;
      final second = player.next();
      repository.release();
      await Future.wait([first, second]);
      expect(player.index, 1);
      expect(player.current!.id, b.id);
    },
  );

  test(
    'start and Previous share the transition lock before persistence awaits',
    () async {
      final repository = HeldRepository();
      final player = PlayerController(FakeEngine(), FakeResolver(), repository);
      addTearDown(() async {
        repository.release();
        await player.shutdown();
        player.dispose();
      });
      await player.start([a, b], 1);
      repository.gate = Completer<void>();
      final replacement = player.start([c], 0);
      await repository.entered.future;
      final previous = player.previous();
      repository.release();
      await Future.wait([replacement, previous]);
      expect(player.index, 0);
      expect(player.queue.single.id, c.id);
      expect(player.current!.id, c.id);
    },
  );

  test(
    'an expiry event cannot launch a competing retry during a Next transition',
    () async {
      const liveA = Track(
        id: 'a',
        title: 'A',
        kind: SourceKind.bilibili,
        source: 'BV1xx411c7mD',
      );
      const liveB = Track(
        id: 'b',
        title: 'B',
        kind: SourceKind.bilibili,
        source: 'BV1xx411c7mD',
        cid: 2,
      );
      final repository = HeldRepository();
      final resolver = ControlledResolver();
      final engine = FakeEngine();
      final player = PlayerController(engine, resolver, repository);
      addTearDown(() async {
        repository.release();
        await player.shutdown();
        player.dispose();
      });
      await player.start([liveA, liveB], 0);
      repository.gate = Completer<void>();
      final moving = player.next();
      await repository.entered.future;
      engine.errorController.add('HTTP 403 expired');
      repository.release();
      await moving;
      await Future<void>.delayed(Duration.zero);
      expect(player.current!.id, liveB.id);
      expect(resolver.calls, ['a', 'b']);
    },
  );

  test(
    'an error emitted during open prevents play and the next toggle reopens',
    () async {
      final engine = OpenErrorEngine();
      final player = PlayerController(engine, FakeResolver(), MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([a], 0);
      expect(player.error, contains('audio output device'));
      expect(engine.active, isFalse);
      engine.fail = false;
      await player.toggle();
      expect(engine.opens, 2);
      expect(engine.active, isTrue);
      expect(player.error, isNull);
    },
  );
}
