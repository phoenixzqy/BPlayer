import 'package:bplayer/core/album_source.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'source_sync_test.dart' show baseline, chapter, imported;
import 'support/fakes.dart';

class SnapshotEngine extends FakeEngine {
  final operations = <String>[];
  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) {
    operations.add('open');
    return super.open(source, initialPosition: initialPosition);
  }

  @override
  Future<void> play() {
    operations.add('play');
    return super.play();
  }

  @override
  Future<void> pause() {
    operations.add('pause');
    return super.pause();
  }
}

void main() {
  sqfliteFfiInit();
  test(
    'confirmed sync retains active queue without engine work until explicit replay',
    () async {
      final repository = await SqliteLibrary.open(
        databaseFactoryFfiNoIsolate,
        inMemoryDatabasePath,
      );
      final engine = SnapshotEngine();
      final player = PlayerController(engine, FakeResolver(), repository);
      final library = LibraryController(repository, FakePicker());
      library.onSourceSyncApplied = player.retainAlbumSnapshot;
      addTearDown(() async {
        library.dispose();
        await player.shutdown();
        player.dispose();
        await repository.close();
      });
      final original = imported([chapter(1), chapter(2), chapter(3)]);
      await repository.saveAlbum(original);
      await library.load();
      await player.startAlbum(original, at: 1);
      engine.operations.clear();
      final preview = SourceSyncPreview(
        original,
        baseline([chapter(3), chapter(1, title: 'Upstream edit'), chapter(4)]),
      );
      await library.applySourceSync(
        preview,
        removeMissing: true,
        useSourceOrder: true,
      );
      expect(engine.operations, isEmpty);
      expect(player.isPlaying, isTrue);
      expect(player.retainingAlbumSnapshot, isTrue);
      expect(player.current!.cid, 2);
      expect(player.queue.map((t) => t.cid), [1, 2, 3]);
      expect(
        library.albums.singleWhere((a) => !a.isLike).tracks.map((t) => t.cid),
        [3, 1, 4],
      );

      await player.next();
      expect(player.current!.cid, 3);
      expect(player.queue.map((t) => t.cid), [1, 2, 3]);
      await player.selectChapter(1);
      expect(player.current!.cid, 2);
      expect(player.isPlaying, isTrue);
      expect(player.errorMessage, isNull);
      await player.persist();
      final saved = (await repository.loadAlbums()).singleWhere(
        (album) => !album.isLike,
      );
      expect(saved.tracks.map((t) => t.cid), [3, 1, 4]);

      await player.startAlbum(saved);
      expect(player.retainingAlbumSnapshot, isFalse);
      expect(player.queue.map((t) => t.cid), [3, 1, 4]);
      expect(player.queue[1].title, 'Upstream edit');
      expect(player.current!.cid, 3);
      expect(player.isPlaying, isTrue);
    },
  );
}
