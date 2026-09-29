import 'dart:async';

import 'package:bplayer/core/album_source.dart';
import 'package:bplayer/core/artwork.dart';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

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

class RecordingAlbumArtworkStore implements AlbumArtworkStore {
  final Map<String, CoverUri?> albums = {};
  var synchronizations = 0;
  var removals = 0;

  @override
  Future<void> synchronizeAlbums(Map<String, CoverUri?> covers) async {
    synchronizations++;
    albums
      ..clear()
      ..addAll(covers);
  }

  @override
  Future<void> upsertAlbum(String albumId, CoverUri? cover) async {
    albums[albumId] = cover;
  }

  @override
  Future<void> removeAlbum(String albumId) async {
    removals++;
    albums.remove(albumId);
  }
}

class FailingAlbumArtworkStore implements AlbumArtworkStore {
  @override
  Future<void> synchronizeAlbums(Map<String, CoverUri?> covers) async {
    throw StateError('synchronize failed');
  }

  @override
  Future<void> upsertAlbum(String albumId, CoverUri? cover) async {
    throw StateError('upsert failed');
  }

  @override
  Future<void> removeAlbum(String albumId) async {
    throw StateError('remove failed');
  }
}

class QueuedDisposalArtworkStore implements AlbumArtworkStore {
  final started = Completer<void>();
  final release = Completer<void>();
  Future<void> _operations = Future.value();
  var _disposed = false;

  Future<void> block() {
    final result = _operations.then((_) async {
      started.complete();
      await release.future;
    });
    _operations = result;
    return result;
  }

  void shutdown() {
    _disposed = true;
    release.complete();
  }

  Future<void> _queue() {
    final result = _operations.then((_) {
      if (_disposed) throw const ArtworkStoreDisposed();
    });
    _operations = result.catchError((Object _, StackTrace _) {});
    return result;
  }

  @override
  Future<void> synchronizeAlbums(Map<String, CoverUri?> covers) => _queue();

  @override
  Future<void> upsertAlbum(String albumId, CoverUri? cover) => _queue();

  @override
  Future<void> removeAlbum(String albumId) => _queue();
}

class SyncMemoryLibrary extends MemoryLibrary implements SourceSyncRepository {
  @override
  Future<void> applySourceSync(Album expected, Album replacement) async {
    if (albums[expected.id] != expected) throw StateError('stale album');
    albums[replacement.id] = replacement;
  }
}

class FailingLoadLibrary extends MemoryLibrary {
  @override
  Future<List<Album>> loadAlbums() => throw StateError('load failed');
}

class FailingDeleteLibrary extends MemoryLibrary {
  @override
  Future<void> deleteAlbum(String id) => throw StateError('delete failed');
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
    'HTTP error 403 Forbidden: URL expired',
    'tcp: connection reset by peer',
  ]) {
    testWidgets(
      'a refreshable CDN failure resolves with backoff for $failure',
      (tester) async {
        final resolver = CountingResolver();
        final engine = FakeEngine();
        final player = PlayerController(engine, resolver, MemoryLibrary());
        addTearDown(() async {
          await player.shutdown();
          player.dispose();
        });
        await player.start(const [
          Track(
            id: 'b',
            title: 'Live',
            kind: SourceKind.bilibili,
            source: 'BV1xx411c7mD',
          ),
        ], 0);
        engine.positionController.add(const Duration(seconds: 42));
        for (final seconds in [2, 4, 8]) {
          engine.errorController.add(failure);
          await tester.pump();
          await tester.pump(Duration(seconds: seconds));
          expect(engine.sought, const Duration(seconds: 42));
          expect(player.error, isNull);
        }
        expect(resolver.calls, 4);
        engine.errorController.add(failure);
        await tester.pump();
        expect(resolver.calls, 4);
        expect(player.error, isNotNull);
      },
    );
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
      final edited = library.albums.singleWhere((a) => !a.isLike);
      expect(edited.title, 'Edited');
      expect(edited.tracks.first.id, 'demo:2');
      expect(DemoCatalog.decoderTracks.first.id, 'demo:1');
      library.dispose();
    },
  );
  test(
    'album artwork lifecycle follows complete persisted library changes',
    () async {
      final repo = MemoryLibrary();
      final artwork = RecordingAlbumArtworkStore();
      final library = LibraryController(
        repo,
        FakePicker(),
        null,
        null,
        artwork,
      );
      final firstCover = CoverUri.parse(
        'https://i0.hdslb.com/bfs/archive/first.jpg',
      )!;
      final secondCover = CoverUri.parse(
        'https://i0.hdslb.com/bfs/archive/second.jpg',
      )!;
      final album = await library.create('Mine', [
        Track(
          id: 'one',
          title: 'One',
          kind: SourceKind.bilibili,
          source: 'BV1xx411c7mD',
          cover: firstCover,
        ),
      ]);
      expect(artwork.albums[album.id], firstCover);

      final changed = album.copyWith(
        tracks: [
          Track(
            id: 'two',
            title: 'Two',
            kind: SourceKind.bilibili,
            source: 'BV1xx411c7mD',
            cover: secondCover,
          ),
        ],
      );
      await library.update(changed);
      expect(artwork.albums[album.id], secondCover);
      await library.remove(changed);
      expect(artwork.albums, isEmpty);
      expect(artwork.removals, 1);
      library.dispose();
    },
  );
  test(
    'failed library reads and deletes do not sweep or remove artwork',
    () async {
      final artwork = RecordingAlbumArtworkStore();
      final failedLoad = LibraryController(
        FailingLoadLibrary(),
        FakePicker(),
        null,
        null,
        artwork,
      );
      await expectLater(failedLoad.load(), throwsStateError);
      expect(artwork.synchronizations, 0);
      failedLoad.dispose();

      final repo = FailingDeleteLibrary();
      final cover = CoverUri.parse(
        'https://i0.hdslb.com/bfs/archive/retained.jpg',
      )!;
      final album = Album(id: 'album', title: 'Album', cover: cover);
      await repo.saveAlbum(album);
      artwork.albums[album.id] = cover;
      final failedDelete = LibraryController(
        repo,
        FakePicker(),
        null,
        null,
        artwork,
      );
      await failedDelete.load();
      await expectLater(failedDelete.remove(album), throwsStateError);
      expect((await repo.loadAlbums()).singleWhere((a) => !a.isLike), album);
      expect(artwork.albums[album.id], cover);
      expect(artwork.removals, 0);
      failedDelete.dispose();
    },
  );
  test(
    'artwork failures are diagnostic-only after authoritative library success',
    () async {
      final reported = <FlutterErrorDetails>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = originalOnError);
      final repo = SyncMemoryLibrary();
      final initialCover = CoverUri.parse(
        'https://i0.hdslb.com/bfs/archive/initial.jpg',
      )!;
      final nextCover = CoverUri.parse(
        'https://i0.hdslb.com/bfs/archive/next.jpg',
      )!;
      const sourceTrack = Track(
        id: 'bilibili:BV1234567890:1',
        title: 'One',
        kind: SourceKind.bilibili,
        source: 'BV1234567890',
        cid: 1,
      );
      final source = AlbumSourceIdentity(
        kind: AlbumSourceKind.season,
        id: '12',
        creatorId: '42',
      );
      final library = LibraryController(
        repo,
        FakePicker(),
        null,
        null,
        FailingAlbumArtworkStore(),
      );

      final created = await library.create(
        'Mine',
        const [sourceTrack],
        initialCover,
        AlbumProvenance(
          source: source,
          tracks: const [sourceTrack],
          cover: initialCover,
        ),
      );
      expect(repo.albums[created.id], created);
      final updated = created.copyWith(title: 'Edited');
      await library.update(updated);
      expect(repo.albums[created.id]!.title, 'Edited');
      final upstream = AlbumProvenance(
        source: source,
        tracks: const [sourceTrack],
        cover: nextCover,
      );
      await library.applySourceSync(
        SourceSyncPreview(
          library.albums.singleWhere((a) => !a.isLike),
          upstream,
        ),
      );
      expect(repo.albums[created.id]!.artwork, nextCover);
      final synchronized = repo.albums[created.id]!;
      await library.remove(synchronized);
      expect(repo.albums, isEmpty);
      expect(library.albums, [Album.like]);

      await Future<void>.delayed(Duration.zero);
      expect(reported, hasLength(4));
      expect(
        reported.map((details) => details.context.toString()),
        containsAll([
          'registering created album artwork',
          'updating edited album artwork',
          'updating source-synchronized album artwork',
          'removing deleted album artwork',
        ]),
      );
      library.dispose();
    },
  );
  test(
    'library load publishes SQLite albums before cache reconciliation fails',
    () async {
      final reported = <FlutterErrorDetails>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = originalOnError);
      final repo = MemoryLibrary();
      const album = Album(id: 'album', title: 'Loaded');
      await repo.saveAlbum(album);
      final library = LibraryController(
        repo,
        FakePicker(),
        null,
        null,
        FailingAlbumArtworkStore(),
      );
      var notifications = 0;
      library.addListener(() => notifications++);

      await library.load();

      expect(library.albums, [Album.like, album]);
      expect(notifications, 1);
      await Future<void>.delayed(Duration.zero);
      expect(reported, hasLength(1));
      expect(
        reported.single.context.toString(),
        'reconciling loaded album artwork',
      );
      library.dispose();
    },
  );
  test(
    'queued artwork maintenance cancelled by shutdown is not diagnostic',
    () async {
      final reported = <FlutterErrorDetails>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = originalOnError);
      final artwork = QueuedDisposalArtworkStore();
      final blocking = artwork.block();
      await artwork.started.future;
      final library = LibraryController(
        MemoryLibrary(),
        FakePicker(),
        null,
        null,
        artwork,
      );

      await library.load();
      artwork.shutdown();
      await blocking;
      await Future<void>.delayed(Duration.zero);

      expect(reported, isEmpty);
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
