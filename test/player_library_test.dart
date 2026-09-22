import 'package:flutter_test/flutter_test.dart';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'support/fakes.dart';

class CountingResolver implements PlaybackResolver {
  int calls = 0;
  @override
  Future<PlaybackSource> resolve(Track track) async {
    calls++;
    return PlaybackSource('https://media.example/audio-$calls');
  }
}

class DurationEngine extends FakeEngine {
  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) async {
    await super.open(source, initialPosition: initialPosition);
    durationController.add(const Duration(seconds: 90));
  }
}

void main() {
  test(
    'local duration discovered by decoder is not overwritten by empty metadata',
    () async {
      final engine = DurationEngine();
      final player = PlayerController(engine, FakeResolver(), MemoryLibrary());
      await player.start(const [
        Track(
          id: 'local',
          title: 'My file',
          kind: SourceKind.local,
          source: 'owned.wav',
        ),
      ], 0);
      expect(player.duration.value.inSeconds, 90);
      await player.seek(const Duration(seconds: 40));
      expect(engine.sought.inSeconds, 40);
      await player.shutdown();
      player.dispose();
    },
  );
  test('reports whether the opened audio is streamed or offline', () async {
    final streamed = PlayerController(
      FakeEngine(),
      CountingResolver(),
      MemoryLibrary(),
    );
    await streamed.start(const [
      Track(
        id: 'streamed',
        title: 'Streamed',
        kind: SourceKind.bilibili,
        source: 'BV1xx411c7mD',
      ),
    ], 0);
    expect(streamed.playbackLocation, PlaybackLocation.streaming);
    await streamed.shutdown();
    streamed.dispose();

    final offline = PlayerController(
      FakeEngine(),
      FakeResolver(),
      MemoryLibrary(),
    );
    await offline.start(const [
      Track(
        id: 'offline',
        title: 'Offline',
        kind: SourceKind.local,
        source: 'saved.m4a',
      ),
    ], 0);
    expect(offline.playbackLocation, PlaybackLocation.offline);
    await offline.shutdown();
    offline.dispose();
  });
  for (final failure in [
    'HTTP error 403 Forbidden',
    'tcp: connection reset by peer',
  ]) {
    test('a refreshable CDN failure resolves once for $failure', () async {
      final resolver = CountingResolver();
      final engine = FakeEngine();
      final player = PlayerController(engine, resolver, MemoryLibrary());
      await player.start(const [
        Track(
          id: 'b',
          title: 'Live',
          kind: SourceKind.bilibili,
          source: 'BV1xx411c7mD',
        ),
      ], 0);
      engine.positionController.add(const Duration(seconds: 42));
      engine.errorController.add(failure);
      await Future<void>.delayed(Duration.zero);
      expect(resolver.calls, 2);
      expect(engine.sought, const Duration(seconds: 42));
      expect(player.error, isNull);
      engine.errorController.add(failure);
      await Future<void>.delayed(Duration.zero);
      expect(resolver.calls, 2);
      expect(player.error, isNotNull);
      await player.shutdown();
      player.dispose();
    });
  }
  test(
    'album edits are local snapshots and merging preserves order without duplicates',
    () async {
      final repo = MemoryLibrary();
      final library = LibraryController(repo, FakePicker(), DemoCatalog());
      final album = await library.create('Mine', [
        DemoCatalog.decoderTracks.first,
      ]);
      await library.merge(album, DemoCatalog.decoderTracks);
      expect(library.selected!.tracks.length, 2);
      await library.update(
        library.selected!.copyWith(
          title: 'Edited',
          tracks: library.selected!.tracks.reversed.toList(),
        ),
      );
      await library.load();
      expect(library.albums.single.title, 'Edited');
      expect(library.albums.single.tracks.first.id, 'demo:2');
      expect(DemoCatalog.decoderTracks.first.id, 'demo:1');
      library.dispose();
    },
  );
  test(
    'native contract opens, resumes, seeks, changes rate and advances queue',
    () async {
      final repo = MemoryLibrary();
      final engine = FakeEngine();
      final player = PlayerController(engine, FakeResolver(), repo);
      await repo.savePosition('demo:1', const Duration(seconds: 7));
      await player.start(DemoCatalog.decoderTracks, 0);
      expect(engine.opened!.uri, 'chapter-1.wav');
      expect(engine.sought, const Duration(seconds: 7));
      expect(engine.active, isTrue);
      await player.setRate(1.5);
      expect(engine.rate, 1.5);
      await player.seek(const Duration(seconds: 10));
      expect(repo.progress['demo:1'], const Duration(seconds: 10));
      await player.bookmark();
      expect(repo.marks.single.position, const Duration(seconds: 10));
      await player.next();
      expect(player.current!.id, 'demo:2');
      await player.toggle();
      expect(engine.active, isFalse);
      await player.shutdown();
      player.dispose();
    },
  );
  test(
    'player restore does not autoplay and idle does not start a timer',
    () async {
      final repo = MemoryLibrary();
      final library = LibraryController(repo, FakePicker(), DemoCatalog());
      await library.create('Demo', DemoCatalog.decoderTracks);
      await repo.saveLastTrack('demo:2');
      await repo.savePosition('demo:2', const Duration(seconds: 12));
      final engine = FakeEngine();
      final player = PlayerController(engine, FakeResolver(), repo);
      await player.restore(library.albums);
      expect(player.current!.id, 'demo:2');
      expect(player.position.value.inSeconds, 12);
      expect(engine.opened, isNull);
      expect(engine.active, isFalse);
      await player.toggle();
      expect(engine.sought.inSeconds, 12);
      await player.shutdown();
      player.dispose();
      library.dispose();
    },
  );
}
