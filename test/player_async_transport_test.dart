import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

/// Native command replies can precede the corresponding playing-state events.
class DeferredPlayingEngine extends FakeEngine {
  final List<bool> _pendingPlaying = [];

  @override
  Future<void> play() async {
    active = true;
    _pendingPlaying.add(true);
  }

  @override
  Future<void> pause() async {
    active = false;
    _pendingPlaying.add(false);
  }

  void deliverPlayingEvents() {
    final events = List<bool>.of(_pendingPlaying);
    _pendingPlaying.clear();
    for (final event in events) {
      playingController.add(event);
    }
  }
}

void main() {
  const track = Track(
    id: 'async-native',
    title: 'Asynchronous native playback fixture',
    kind: SourceKind.local,
    source: 'fixture.wav',
    duration: Duration(hours: 1),
  );

  test(
    'busy toggle cannot cancel a seek when native playing events lag',
    () async {
      final engine = DeferredPlayingEngine();
      final player = PlayerController(engine, FakeResolver(), MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([track], 0);
      engine.deliverPlayingEvents();
      expect(player.isPlaying, isTrue);
      const target = Duration(minutes: 30);
      final seeking = player.seek(target);
      expect(player.loading, isTrue);
      // The native pause command has started, but its event has not arrived.
      expect(player.isPlaying, isTrue);
      await Future.wait([seeking, player.toggle(), player.seek(Duration.zero)]);
      engine.deliverPlayingEvents();
      expect(engine.sought, target);
      expect(engine.active, isTrue);
      expect(player.isPlaying, isTrue);
      expect(player.errorMessage, isNull);
      engine.positionController.add(target + const Duration(seconds: 1));
      expect(player.position.value, target + const Duration(seconds: 1));
    },
  );

  test(
    'explicit pause still cancels seek resume with delayed native events',
    () async {
      final engine = DeferredPlayingEngine();
      final player = PlayerController(engine, FakeResolver(), MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([track], 0);
      engine.deliverPlayingEvents();
      final seeking = player.seek(const Duration(minutes: 30));
      final pause = player.pause();
      await Future.wait([seeking, pause]);
      engine.deliverPlayingEvents();
      expect(engine.active, isFalse);
      expect(player.isPlaying, isFalse);
    },
  );

  test(
    'seek immediately after play preserves intent before its native event',
    () async {
      final engine = DeferredPlayingEngine();
      final player = PlayerController(engine, FakeResolver(), MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([track], 0);
      expect(engine.active, isTrue);
      expect(
        player.isPlaying,
        isFalse,
        reason: 'native playing event is delayed',
      );
      await player.seek(const Duration(minutes: 20));
      engine.deliverPlayingEvents();
      expect(engine.active, isTrue);
      expect(player.isPlaying, isTrue);
    },
  );
}
