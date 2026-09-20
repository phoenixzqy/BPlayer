import 'dart:async';
import 'package:bplayer/core/history.dart';
import 'package:bplayer/core/messages.dart';
import 'package:bplayer/features/history/history_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'support/history_fixture.dart';

class ControlledHistory implements HistoryRepository {
  ControlledHistory(this.delegate);
  final HistoryRepository delegate;
  int albumReads = 0;
  int timelineReads = 0;
  Completer<void>? gate;
  final entered = Completer<void>();
  bool fail = false;
  @override
  Future<List<AlbumHistoryEntry>> loadAlbumHistory({int limit = 200}) async {
    albumReads++;
    if (fail) throw StateError('Fixture read failure');
    final value = await delegate.loadAlbumHistory(limit: limit);
    final wait = gate;
    gate = null;
    if (wait != null) {
      if (!entered.isCompleted) entered.complete();
      await wait.future;
    }
    return value;
  }

  @override
  Future<List<PlaybackHistoryEntry>> loadTimeline({
    int limit = 100,
    int offset = 0,
  }) {
    timelineReads++;
    return delegate.loadTimeline(limit: limit, offset: offset);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected fixture call ${invocation.memberName}');
}

Future<void> settleHistory(HistoryController controller) async {
  for (var i = 0; controller.loading && i < 100; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  expect(controller.loading, isFalse);
}

void main() {
  sqfliteFfiInit();
  late HistoryFixture f;
  late HistoryController controller;
  var disposed = false;
  setUp(() async {
    f = await HistoryFixture.create();
    controller = HistoryController(f.repository, f.player);
    disposed = false;
  });
  tearDown(() async {
    if (!disposed) controller.dispose();
    await f.close();
  });

  test(
    'history refreshes for successful plays but not progress ticks',
    () async {
      await controller.load();
      await f.player.startAlbum(albumOne);
      await settleHistory(controller);
      expect(controller.albums.single.albumId, 'one');
      expect(controller.timeline.length, 1);
      var changes = 0;
      controller.addListener(() => changes++);
      for (var i = 1; i < 10; i++) {
        f.engine.positionController.add(Duration(seconds: i));
      }
      await f.player.persist();
      expect(changes, 0);
      await controller.load();
      expect(controller.albums.single.position.inSeconds, 9);
      expect(controller.timeline.length, 1);
    },
  );

  test(
    'chronological pagination is bounded and refreshes to the newest page',
    () async {
      for (var i = 0; i < 205; i++) {
        await f.repository.recordPlayback(
          track: historyA,
          position: Duration(seconds: i),
          playedAt: f.now,
        );
      }
      await controller.load();
      expect(controller.timeline.length, 100);
      expect(controller.hasMore, isTrue);
      await controller.loadMore();
      expect(controller.timeline.length, 200);
      await controller.loadMore();
      expect(controller.timeline.length, 205);
      expect(controller.hasMore, isFalse);
      await f.player.startAlbum(albumTwo);
      await settleHistory(controller);
      expect(controller.timeline.length, 100);
      expect(controller.timeline.first.albumId, 'two');
    },
  );

  test(
    'actions preserve clear scopes and persist active and inactive modes',
    () async {
      await f.player.startAlbum(albumOne);
      await settleHistory(controller);
      final one = controller.albums.single;
      await controller.setMode(one, PlaybackMode.shuffle);
      await settleHistory(controller);
      expect(f.player.mode, PlaybackMode.shuffle);
      await f.player.startAlbum(albumTwo);
      await settleHistory(controller);
      await controller.setMode(one, PlaybackMode.listLoop);
      expect(await f.repository.loadAlbumMode('one'), PlaybackMode.listLoop);
      expect(f.player.mode, PlaybackMode.sequential);
      await controller.resumeAlbum(one);
      await settleHistory(controller);
      expect(f.player.albumId, 'one');
      expect(f.player.mode, PlaybackMode.listLoop);
      final entry = controller.timeline.first;
      await controller.removeTimeline(entry.id);
      expect(await f.repository.albumHistory('one'), isNotNull);
      await controller.removeAlbum('one');
      await f.player.seek(const Duration(seconds: 12));
      expect(await f.repository.albumHistory('one'), isNull);
      await controller.replay(entry);
      await settleHistory(controller);
      expect(f.player.albumId, isNull);
      await controller.clearAlbums();
      expect(controller.albums, isEmpty);
      expect(controller.timeline, isNotEmpty);
      await controller.clearTimeline();
      expect(controller.timeline, isEmpty);
      expect(await f.repository.loadAlbumMode('one'), PlaybackMode.listLoop);
      await controller.clearAll();
      expect((await f.repository.loadAlbums()).length, 2);
    },
  );

  test(
    'coalesced loads discard stale first response through one bounded reload',
    () async {
      controller.dispose();
      final spy = ControlledHistory(f.repository)..gate = Completer<void>();
      final release = spy.gate!;
      controller = HistoryController(spy, f.player);
      final pending = controller.load();
      await spy.entered.future;
      await f.repository.recordPlayback(
        track: historyA,
        position: Duration.zero,
        playedAt: f.now,
        albumId: 'one',
      );
      await controller.load();
      release.complete();
      await pending;
      expect(spy.albumReads, 2);
      expect(controller.albums.single.albumId, 'one');
      expect(controller.timeline.length, 1);
    },
  );

  test(
    'load failures surface typed messages and a retry clears the error',
    () async {
      controller.dispose();
      final spy = ControlledHistory(f.repository)..fail = true;
      controller = HistoryController(spy, f.player);
      await controller.load();
      expect(controller.errorMessage!.key, MessageKey.historyLoadFailed);
      expect(controller.loading, isFalse);
      spy.fail = false;
      await controller.load();
      expect(controller.error, isNull);
      expect(controller.errorMessage, isNull);
    },
  );

  test('pending repository reads never notify after disposal', () async {
    controller.dispose();
    final spy = ControlledHistory(f.repository)..gate = Completer<void>();
    final release = spy.gate!;
    controller = HistoryController(spy, f.player);
    var changes = 0;
    controller.addListener(() => changes++);
    final pending = controller.load();
    await spy.entered.future;
    controller.dispose();
    disposed = true;
    release.complete();
    await pending;
    expect(changes, 1);
    expect(spy.timelineReads, 0);
    expect(controller.albums, isEmpty);
  });
}
