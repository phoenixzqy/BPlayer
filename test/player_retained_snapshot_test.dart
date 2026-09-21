import 'package:bplayer/core/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fakes.dart';
import 'support/history_fixture.dart';

class CountingEngine extends FakeEngine {
  int pauses = 0;
  int plays = 0;
  int opens = 0;
  @override
  Future<void> pause() async {
    pauses++;
    await super.pause();
  }

  @override
  Future<void> play() async {
    plays++;
    await super.play();
  }

  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) async {
    opens++;
    await super.open(source, initialPosition: initialPosition);
  }
}

void main() {
  sqfliteFfiInit();
  const refreshed = Album(
    id: 'one',
    title: 'Refreshed title',
    tracks: [historyC],
  );

  test('source sync retains active queue without touching audio', () async {
    final engine = CountingEngine();
    final f = await HistoryFixture.create(engine: engine);
    addTearDown(f.close);
    await f.player.startAlbum(albumOne);
    final calls = (engine.opens, engine.plays, engine.pauses);
    final revision = f.player.playbackRevision;
    await f.repository.saveAlbum(refreshed);
    f.player.retainAlbumSnapshot('one');
    expect((engine.opens, engine.plays, engine.pauses), calls);
    expect(f.player.playbackRevision, revision);
    expect(f.player.retainingAlbumSnapshot, isTrue);
    expect(f.player.album?.title, albumOne.title);
    expect(f.player.current?.id, historyA.id);
    expect(engine.active, isTrue);

    await f.player.next();
    expect(f.player.current?.id, historyB.id);
    await f.player.previous();
    expect(f.player.current?.id, historyA.id);
    await f.player.selectChapter(2);
    expect(f.player.current?.id, historyC.id);
    expect(f.player.queue.map((track) => track.id), ['a', 'b', 'c']);
    expect(f.player.album?.title, albumOne.title);
    await f.player.toggle();
    await f.player.toggle();
    expect(engine.active, isTrue);
    expect(f.player.retainingAlbumSnapshot, isTrue);
    expect(f.player.errorMessage, isNull);
  });

  test('explicit replay adopts refreshed data and clears retention', () async {
    final f = await HistoryFixture.create();
    addTearDown(f.close);
    await f.player.startAlbum(albumOne);
    await f.repository.saveAlbum(refreshed);
    f.player.retainAlbumSnapshot('one');
    await f.player.startAlbum(refreshed);
    expect(f.player.retainingAlbumSnapshot, isFalse);
    expect(f.player.album?.title, refreshed.title);
    expect(f.player.queue.map((track) => track.id), ['c']);
    f.player.retainAlbumSnapshot('one');
    await f.player.start([historyB], 0);
    expect(f.player.retainingAlbumSnapshot, isFalse);
    expect(f.player.album, isNull);
    expect(f.player.current?.id, historyB.id);
  });

  test('another album sync cannot freeze this queue', () async {
    final f = await HistoryFixture.create();
    addTearDown(f.close);
    await f.player.startAlbum(albumOne);
    f.player.retainAlbumSnapshot('two');
    expect(f.player.retainingAlbumSnapshot, isFalse);
  });

  test(
    'removed retained chapters update timeline without recreating album resume',
    () async {
      final f = await HistoryFixture.create();
      addTearDown(f.close);
      await f.player.startAlbum(albumOne);
      await f.repository.applySourceSync(albumOne, refreshed);
      f.player.retainAlbumSnapshot('one');
      expect((await f.repository.albumHistory('one'))!.canResume, isFalse);
      await f.player.next();
      expect(f.player.current?.id, historyB.id);
      await f.player.seek(const Duration(seconds: 42));
      await f.player.persist();
      expect(f.engine.active, isTrue);
      expect(f.player.errorMessage, isNull);
      final resume = (await f.repository.albumHistory('one'))!;
      expect(resume.canResume, isFalse);
      expect(resume.track.id, historyA.id);
      expect(
        await f.repository.loadAlbumPosition('one', historyB),
        Duration.zero,
      );
      final played = (await f.repository.loadTimeline()).first;
      expect(played.track.id, historyB.id);
      expect(played.position, const Duration(seconds: 42));
    },
  );

  test('explicit deletion still stops and clears a retained album', () async {
    final f = await HistoryFixture.create();
    addTearDown(f.close);
    await f.player.startAlbum(albumOne);
    f.player.retainAlbumSnapshot('one');
    await f.player.removeAlbum('one', () => f.repository.deleteAlbum('one'));
    expect(f.engine.active, isFalse);
    expect(f.player.queue, isEmpty);
    expect(f.player.retainingAlbumSnapshot, isFalse);
  });

  test(
    'an empty synced album does not invalidate the paused snapshot',
    () async {
      final f = await HistoryFixture.create();
      addTearDown(f.close);
      await f.player.startAlbum(albumOne);
      await f.player.pause();
      await f.repository.saveAlbum(const Album(id: 'one', title: 'Empty'));
      f.player.retainAlbumSnapshot('one');
      await f.player.selectChapter(1);
      expect(f.player.current?.id, historyB.id);
      expect(f.engine.active, isTrue);
      expect(f.player.errorMessage, isNull);
      expect(f.player.retainingAlbumSnapshot, isTrue);
    },
  );
}
