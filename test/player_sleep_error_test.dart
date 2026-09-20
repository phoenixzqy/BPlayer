import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/fakes.dart';

class SleepEngine extends FakeEngine {
  bool failPause = false;
  @override
  Future<void> pause() async {
    if (failPause) throw StateError('Fixture pause failure');
    await super.pause();
  }
}

class SleepRepository extends MemoryLibrary {
  bool failSave = false;
  @override
  Future<void> savePosition(String trackId, Duration position) async {
    if (failSave) throw StateError('Fixture persistence failure');
    await super.savePosition(trackId, position);
  }
}

void main() {
  const track = Track(
    id: 'sleep',
    title: 'Sleep',
    kind: SourceKind.local,
    source: 'owned.wav',
  );
  for (final pauseFailure in [true, false]) {
    test(
      'sleep expiry surfaces typed ${pauseFailure ? 'pause' : 'persistence'} failures',
      () async {
        final engine = SleepEngine();
        final repository = SleepRepository();
        final player = PlayerController(engine, FakeResolver(), repository);
        addTearDown(() async {
          repository.failSave = false;
          await player.shutdown();
          player.dispose();
        });
        await player.start([track], 0);
        engine.failPause = pauseFailure;
        repository.failSave = !pauseFailure;
        player.sleep(Duration.zero);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(
          player.errorMessage?.key,
          pauseFailure
              ? MessageKey.playbackFailed
              : MessageKey.progressSaveFailed,
        );
        expect(player.sleepUntil, isNull);
      },
    );
  }

  test(
    'bookmark labels remain user/localization owned with an empty fallback',
    () async {
      final repository = MemoryLibrary();
      final player = PlayerController(FakeEngine(), FakeResolver(), repository);
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([track], 0);
      await player.bookmark();
      await player.bookmark(label: '书签');
      expect(repository.marks.map((bookmark) => bookmark.label), ['', '书签']);
    },
  );
}
