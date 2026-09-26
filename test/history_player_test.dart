import 'dart:async';

import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/history.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/history/history_controller.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fakes.dart';
import 'support/history_fixture.dart';

class HistoryResolver extends FakeResolver {
  bool fail = false;
  Completer<PlaybackSource>? pending;
  @override
  Future<PlaybackSource> resolve(Track track) async {
    if (pending != null) return pending!.future;
    if (fail) throw const AppFailure('Unavailable fixture chapter');
    return super.resolve(track);
  }
}

class HistoryEngine extends FakeEngine {
  String? failure;
  int opens = 0;
  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) async {
    opens++;
    if (failure == 'open') throw StateError('Open failed');
    await super.open(source, initialPosition: initialPosition);
    if (failure == 'stream') errorController.add('audio device unavailable');
  }

  @override
  Future<void> play() async {
    if (failure == 'play') throw StateError('Play failed');
    await super.play();
  }
}

Future<void> settlePlayer(
  PlayerController player, {
  Duration interval = Duration.zero,
}) async {
  for (var i = 0; player.loading && i < 100; i++) {
    await Future<void>.delayed(interval);
  }
  expect(player.loading, isFalse);
}

void main() {
  sqfliteFfiInit();
  Future<HistoryFixture> fixture({
    FakeEngine? engine,
    PlaybackResolver? resolver,
  }) async {
    final value = await HistoryFixture.create(
      engine: engine,
      resolver: resolver,
    );
    addTearDown(value.close);
    return value;
  }

  test(
    'seeking a restored paused album saves its position without inventing a play',
    () async {
      final f = await fixture();
      await f.repository.recordPlayback(
        track: historyA,
        albumId: albumOne.id,
        albumTitle: albumOne.title,
        position: const Duration(seconds: 12),
        playedAt: f.now,
      );
      await f.player.restore(await f.repository.loadAlbums());
      await f.player.seek(const Duration(seconds: 60));
      expect(f.player.isPlaying, isFalse);
      expect(f.engine.active, isFalse);
      expect(
        (await f.repository.albumHistory(albumOne.id))!.position,
        const Duration(seconds: 60),
      );
      expect(await f.repository.loadTimeline(), hasLength(1));
      expect(
        (await f.repository.loadTimeline()).single.position,
        const Duration(seconds: 60),
      );
      await f.player.setMode(PlaybackMode.shuffle);
      await f.player.toggle();
      await f.player.next();
      expect(f.player.current!.id, isNot(historyA.id));
      await f.player.previous();
      expect(f.player.current!.id, historyA.id);
    },
  );
  test(
    'deleting the active album stops and clears its queue and history',
    () async {
      final f = await fixture();
      await f.player.startAlbum(albumTwo);
      await f.player.seek(const Duration(seconds: 30));
      await f.player.startAlbum(albumOne);
      await f.player.removeAlbum('one', () => f.repository.deleteAlbum('one'));
      expect(f.player.current, isNull);
      expect(f.player.queue, isEmpty);
      expect(f.player.isPlaying, isFalse);
      expect(f.engine.active, isFalse);
      expect(
        (await f.repository.loadTimeline()).map((entry) => entry.albumId),
        ['two'],
      );
      f.engine.positionController.add(const Duration(seconds: 40));
      await f.player.persist();
      expect((await f.repository.albumHistory('two'))!.position.inSeconds, 30);
      expect(await f.repository.albumHistory('one'), isNull);
    },
  );

  test(
    'album removal waits for an in-flight open and cannot be silently lost',
    () async {
      final resolver = HistoryResolver()..pending = Completer<PlaybackSource>();
      final f = await fixture(resolver: resolver);
      final opening = f.player.startAlbum(albumOne);
      await Future<void>.delayed(Duration.zero);
      final removing = f.player.removeAlbum(
        'one',
        () => f.repository.deleteAlbum('one'),
      );
      resolver.pending!.complete(const PlaybackSource('a.wav'));
      await Future.wait([opening, removing]);
      expect(f.player.current, isNull);
      expect(f.engine.active, isFalse);
      expect(await f.repository.historyAlbum('one'), isNull);
      expect(await f.repository.loadTimeline(), isEmpty);
    },
  );

  test(
    'deleting a different album preserves current playback and its history',
    () async {
      final f = await fixture();
      await f.player.startAlbum(albumTwo);
      await f.player.removeAlbum('one', () => f.repository.deleteAlbum('one'));
      expect(f.player.albumId, 'two');
      expect(f.engine.active, isTrue);
      expect((await f.repository.loadTimeline()).single.albumId, 'two');
    },
  );

  for (final mode in [PlaybackMode.listLoop, PlaybackMode.shuffle]) {
    test('completed zero-metadata local audio restarts in $mode', () async {
      final f = await fixture();
      final tracks = [historyA, historyB].map((track) {
        return Track.fromJson({...track.toJson(), 'duration': 0});
      }).toList();
      final album = Album(
        id: 'unknown-duration',
        title: 'Local',
        tracks: tracks,
      );
      await f.repository.saveAlbum(album);
      await f.player.startAlbum(album, mode: mode);
      for (var i = 0; i < 5; i++) {
        expect(f.engine.sought, Duration.zero, reason: 'cycle $i');
        f.engine.durationController.add(const Duration(seconds: 42));
        f.engine.positionController.add(const Duration(milliseconds: 41800));
        f.engine.completedController.add(true);
        await settlePlayer(f.player);
        expect(f.player.error, isNull);
      }
      expect(f.engine.sought, Duration.zero);
      final completed = (await f.repository.loadTimeline())[1];
      expect(completed.track.duration, const Duration(seconds: 42));
      await f.player.replayTimeline(completed);
      expect(f.engine.sought, Duration.zero);
    });
  }

  test(
    'album resume owns shared-track positions, last chapter and mode',
    () async {
      final f = await fixture();
      await f.repository.savePosition('a', const Duration(seconds: 99));
      await f.player.startAlbum(albumOne, mode: PlaybackMode.listLoop);
      expect(f.engine.sought, Duration.zero);
      await f.player.seek(const Duration(seconds: 12));
      await f.player.startAlbum(albumTwo);
      expect(f.engine.sought, Duration.zero);
      await f.player.seek(const Duration(seconds: 40));
      await f.player.resumeAlbum(albumOne);
      expect(f.engine.sought.inSeconds, 12);
      expect(f.player.mode, PlaybackMode.listLoop);
      await f.player.next();
      await f.player.seek(const Duration(seconds: 17));
      await f.player.resumeAlbum(albumTwo);
      expect(f.player.current!.id, 'a');
      expect(f.engine.sought.inSeconds, 40);
      await f.player.resumeAlbum(albumOne);
      expect(f.player.current!.id, 'b');
      expect(f.engine.sought.inSeconds, 17);
      expect((await f.repository.loadPosition('a')).inSeconds, 99);
      expect((await f.repository.loadTimeline()).length, 6);
    },
  );

  test(
    'rapid album switches preserve the final album and its playback mode',
    () async {
      final resolver = HistoryResolver();
      final f = await fixture(resolver: resolver);
      await f.player.startAlbum(albumOne, mode: PlaybackMode.shuffle);
      await f.repository.saveAlbumMode('two', PlaybackMode.listLoop);
      resolver.pending = Completer<PlaybackSource>();
      final switching = f.player.startAlbum(albumTwo, at: 1);
      while (f.player.albumId != 'two') {
        await Future<void>.delayed(Duration.zero);
      }
      final returning = f.player.startAlbum(albumOne, at: 2);
      resolver.pending!.complete(const PlaybackSource('c.wav'));
      await Future.wait([switching, returning]);
      expect(f.player.albumId, 'one');
      expect(f.player.mode, PlaybackMode.shuffle);
      expect(await f.repository.loadAlbumMode('two'), PlaybackMode.listLoop);
      await f.player.next();
      expect(f.player.isPlaying, isTrue);
      expect(f.player.current!.id, isNot('c'));
    },
  );

  test(
    'queued mode writes remain bound to their albums during a switch',
    () async {
      final resolver = HistoryResolver();
      final f = await fixture(resolver: resolver);
      await f.player.startAlbum(albumOne, mode: PlaybackMode.shuffle);
      resolver.pending = Completer<PlaybackSource>();
      final switching = f.player.startAlbum(albumTwo, at: 1);
      while (f.player.albumId != 'two') {
        await Future<void>.delayed(Duration.zero);
      }
      final firstMode = f.player.setAlbumMode('one', PlaybackMode.listLoop);
      final secondMode = f.player.setAlbumMode('two', PlaybackMode.sequential);
      final returning = f.player.resumeAlbum(albumOne);
      resolver.pending!.complete(const PlaybackSource('c.wav'));
      await Future.wait([switching, firstMode, secondMode, returning]);
      expect(f.player.albumId, 'one');
      expect(f.player.mode, PlaybackMode.listLoop);
      expect(await f.repository.loadAlbumMode('one'), PlaybackMode.listLoop);
      expect(await f.repository.loadAlbumMode('two'), PlaybackMode.sequential);
      await f.player.selectChapter(2);
      f.engine.completedController.add(true);
      await settlePlayer(f.player);
      expect(f.player.current!.id, 'a');
      await f.player.startAlbum(albumTwo, at: 1);
      expect(f.player.mode, PlaybackMode.sequential);
      f.engine.completedController.add(true);
      await settlePlayer(f.player);
      expect(f.player.current!.id, 'c');
      expect(f.player.isPlaying, isFalse);
      await f.player.previous();
      expect(f.player.current!.id, 'a');
    },
  );

  test(
    'history mode change during chapter opening governs actual completion',
    () async {
      final resolver = HistoryResolver();
      final f = await fixture(resolver: resolver);
      await f.player.startAlbum(albumOne, mode: PlaybackMode.shuffle);
      final history = HistoryController(f.repository, f.player);
      addTearDown(history.dispose);
      final entry = (await f.repository.loadAlbumHistory()).single;
      resolver.pending = Completer<PlaybackSource>();
      final chapter = f.player.startAlbum(albumOne, at: 2);
      while (f.player.current?.id != 'c') {
        await Future<void>.delayed(Duration.zero);
      }
      final changing = history.setMode(entry, PlaybackMode.listLoop);
      resolver.pending!.complete(const PlaybackSource('c.wav'));
      await Future.wait([chapter, changing]);
      expect(f.player.mode, PlaybackMode.listLoop);
      expect(await f.repository.loadAlbumMode('one'), PlaybackMode.listLoop);
      f.engine.completedController.add(true);
      await settlePlayer(f.player);
      expect(f.player.current!.id, 'a');
      await f.player.previous();
      expect(f.player.current!.id, 'c');
    },
  );

  test(
    'inactive modes and previews cannot overwrite active album playback',
    () async {
      final f = await fixture();
      await f.player.startAlbum(albumOne, mode: PlaybackMode.shuffle);
      await f.player.setAlbumMode('two', PlaybackMode.listLoop);
      expect(f.player.mode, PlaybackMode.shuffle);
      expect(await f.repository.loadAlbumMode('one'), PlaybackMode.shuffle);
      await f.player.selectChapter(2);
      await f.player.next();
      expect(f.player.current!.id, isNot('c'));
      await f.player.startPreview(historyA);
      await f.player.setMode(PlaybackMode.sequential);
      expect(await f.repository.loadAlbumMode('one'), PlaybackMode.shuffle);
      expect(await f.repository.loadAlbumMode('two'), PlaybackMode.listLoop);
      await f.player.startAlbum(albumTwo, at: 1);
      expect(f.player.mode, PlaybackMode.listLoop);
      await f.player.next();
      expect(f.player.current!.id, 'a');
      await f.player.previous();
      expect(f.player.current!.id, 'c');
      await f.player.startAlbum(albumOne, at: 2);
      expect(f.player.mode, PlaybackMode.shuffle);
    },
  );

  test(
    'queue selection preserves album mode and heard history after reorder',
    () async {
      final f = await fixture();
      await f.player.startAlbum(albumOne, mode: PlaybackMode.shuffle);
      await f.player.seek(const Duration(seconds: 12));
      await f.repository.saveAlbum(
        albumOne.copyWith(tracks: [historyC, historyA, historyB]),
      );
      await f.player.selectChapter(2);
      expect(f.player.current!.id, 'c');
      expect(f.player.index, 0);
      expect(f.player.mode, PlaybackMode.shuffle);
      expect(f.player.albumId, 'one');
      await f.player.previous();
      expect(f.player.current!.id, 'a');
      expect(f.engine.sought.inSeconds, 12);
      expect((await f.repository.loadTimeline()).first.albumId, 'one');
    },
  );

  test(
    'clearing both views separately cannot resurrect the legacy album pointer',
    () async {
      final f = await fixture();
      await f.repository.saveLastTrack('a');
      await f.player.startAlbum(albumOne);
      await f.repository.clearAlbumHistory();
      await f.repository.clearTimeline();
      final restored = PlayerController(
        FakeEngine(),
        FakeResolver(),
        f.repository,
      );
      addTearDown(() async {
        await restored.shutdown();
        restored.dispose();
      });
      await restored.restore(await f.repository.loadAlbums());
      expect(restored.current, isNull);
      expect(await f.repository.loadLastTrack(), isNull);
    },
  );

  test(
    'restored chronological snapshot keeps its own position on actual play',
    () async {
      final f = await fixture();
      await f.repository.recordPlayback(
        track: historyA,
        position: const Duration(seconds: 17),
        playedAt: f.now,
      );
      await f.repository.savePosition('a', const Duration(seconds: 60));
      await f.player.restore(await f.repository.loadAlbums());
      await f.player.toggle();
      expect(f.player.albumId, isNull);
      expect(f.engine.sought.inSeconds, 17);
    },
  );

  test(
    'a completed sequential queue restarts explicitly and empty loop navigation is safe',
    () async {
      final f = await fixture();
      await f.player.setMode(PlaybackMode.listLoop);
      await f.player.previous();
      await f.player.next();
      await f.player.startAlbum(albumOne, at: 2);
      f.engine.positionController.add(historyC.duration);
      f.engine.completedController.add(true);
      await settlePlayer(f.player);
      expect(f.player.isPlaying, isFalse);
      await f.player.toggle();
      expect(f.player.isPlaying, isTrue);
      expect(f.engine.sought, Duration.zero);
      expect((await f.repository.loadTimeline()).length, 2);
    },
  );

  test(
    'restore and progress do not fabricate sessions or activity times',
    () async {
      final f = await fixture();
      await f.player.startAlbum(albumOne);
      await f.player.seek(const Duration(seconds: 12));
      final original = (await f.repository.loadTimeline()).single;
      f.now = f.now.add(const Duration(days: 1));
      await f.player.setMode(PlaybackMode.shuffle);
      f.engine.positionController.add(const Duration(seconds: 20));
      await f.player.persist();
      final engine = FakeEngine();
      final restored = PlayerController(
        engine,
        FakeResolver(),
        f.repository,
        clock: () => f.now,
      );
      addTearDown(() async {
        await restored.shutdown();
        restored.dispose();
      });
      await restored.restore(await f.repository.loadAlbums());
      expect(restored.current!.id, 'a');
      expect(restored.albumId, 'one');
      expect(restored.position.value.inSeconds, 20);
      expect(restored.mode, PlaybackMode.shuffle);
      expect(engine.opened, isNull);
      expect(restored.isPlaying, isFalse);
      expect((await f.repository.loadTimeline()).single.id, original.id);
      expect(
        (await f.repository.albumHistory('one'))!.lastPlayedAt,
        original.playedAt,
      );
      await restored.toggle();
      expect(engine.sought.inSeconds, 20);
      expect((await f.repository.loadTimeline()).length, 2);
      expect((await f.repository.albumHistory('one'))!.lastPlayedAt, f.now);
    },
  );

  test(
    'same timestamp restoration selects newest actual session, not arbitrary album',
    () async {
      final f = await fixture();
      await f.player.startAlbum(albumOne);
      await f.player.start([historyC], 0);
      await f.player.seek(const Duration(seconds: 8));
      final restored = PlayerController(
        FakeEngine(),
        FakeResolver(),
        f.repository,
      );
      addTearDown(() async {
        await restored.shutdown();
        restored.dispose();
      });
      await restored.restore(await f.repository.loadAlbums());
      expect(restored.albumId, isNull);
      expect(restored.current!.id, 'c');
      expect(restored.position.value.inSeconds, 8);
      expect((await f.repository.loadTimeline()).length, 2);
    },
  );

  test(
    'failed and inflight resolution cannot change last successful album resume',
    () async {
      final resolver = HistoryResolver();
      final f = await fixture(resolver: resolver);
      await f.player.startAlbum(albumOne);
      await f.player.seek(const Duration(seconds: 40));
      resolver.pending = Completer<PlaybackSource>();
      final opening = f.player.startAlbum(albumOne, at: 1);
      while (f.player.current!.id != 'b' ||
          f.player.position.value != Duration.zero) {
        await Future<void>.delayed(Duration.zero);
      }
      await f.player.persist();
      expect((await f.repository.albumHistory('one'))!.track.id, 'a');
      resolver.pending!.completeError(
        const AppFailure('Unavailable fixture chapter'),
      );
      await opening;
      await f.player.persist();
      expect((await f.repository.albumHistory('one'))!.position.inSeconds, 40);
      expect((await f.repository.loadTimeline()).length, 1);
      expect(f.player.error, contains('Unavailable'));
      resolver.pending = null;
      resolver.fail = true;
      await f.player.startAlbum(albumTwo);
      expect(await f.repository.albumHistory('two'), isNull);
      expect((await f.repository.loadTimeline()).length, 1);
    },
  );

  for (final failure in ['open', 'play', 'stream']) {
    test(
      '$failure failure creates no playback history and can be retried',
      () async {
        final engine = HistoryEngine()..failure = failure;
        final f = await fixture(engine: engine);
        await f.player.startAlbum(albumOne);
        expect(await f.repository.loadTimeline(), isEmpty);
        expect(await f.repository.loadAlbumHistory(), isEmpty);
        expect(f.player.error, isNotNull);
        expect(await f.repository.loadLastTrack(), isNull);
        engine.failure = null;
        await f.player.toggle();
        expect((await f.repository.loadTimeline()).length, 1);
        expect(engine.opens, 2);
      },
    );
  }

  test(
    'chronological replay is album-independent and preserves both album resumes',
    () async {
      final f = await fixture();
      await f.player.startAlbum(albumOne);
      await f.player.seek(const Duration(seconds: 11));
      final snapshot = (await f.repository.loadTimeline()).single;
      await f.player.startAlbum(albumTwo);
      await f.player.seek(const Duration(seconds: 40));
      await f.player.replayTimeline(snapshot);
      expect(f.player.albumId, isNull);
      expect(f.player.queue.length, 1);
      expect(f.engine.sought.inSeconds, 11);
      await f.player.seek(const Duration(seconds: 70));
      expect(
        (await f.repository.loadAlbumPosition('one', historyA)).inSeconds,
        11,
      );
      expect(
        (await f.repository.loadAlbumPosition('two', historyA)).inSeconds,
        40,
      );
      expect((await f.repository.loadTimeline()).first.albumId, isNull);
      await f.repository.deleteAlbum('one');
      await f.player.replayTimeline(snapshot);
      expect(f.engine.sought.inSeconds, 11);
      expect(f.player.albumId, isNull);
    },
  );

  test('preview playback never records history or resume state', () async {
    final f = await fixture();
    await f.player.startAlbum(albumOne);
    await f.player.seek(const Duration(seconds: 23));
    final before = await f.repository.loadTimeline();

    await f.player.startPreview(historyC);
    expect(f.player.previewing, isTrue);
    expect(f.player.albumId, isNull);
    await f.player.seek(const Duration(seconds: 44));
    await f.player.persist();

    final after = await f.repository.loadTimeline();
    expect(after, hasLength(before.length));
    expect(after.single.id, before.single.id);
    expect(after.single.track.id, before.single.track.id);
    expect(after.single.albumId, before.single.albumId);
    expect(
      (await f.repository.loadAlbumPosition('one', historyA)).inSeconds,
      23,
    );
    expect(await f.repository.loadPosition(historyC.id), Duration.zero);
    expect(await f.repository.loadLastTrack(), isNull);
  });

  test(
    'stale album indices are remapped by identity and missing chapters are rejected',
    () async {
      final f = await fixture();
      await f.repository.saveAlbum(
        albumOne.copyWith(tracks: [historyC, historyA, historyB]),
      );
      await f.player.startAlbum(albumOne, at: 1);
      expect(f.player.current!.id, 'b');
      expect(f.player.index, 2);
      await f.repository.saveAlbum(
        albumOne.copyWith(tracks: [historyA, historyC]),
      );
      await expectLater(
        f.player.resumeAlbum(albumOne),
        throwsA(isA<AppFailure>()),
      );
      await expectLater(
        f.player.startAlbum(albumOne, at: 1),
        throwsA(isA<AppFailure>()),
      );
      expect((await f.repository.albumHistory('one'))!.canResume, isFalse);
      await f.player.next();
      expect(f.player.isPlaying, isFalse);
      expect(f.player.error, contains('no longer'));
      expect((await f.repository.loadTimeline()).length, 1);
    },
  );

  test(
    'deleted albums never resume a shared track in a different album',
    () async {
      final f = await fixture();
      await f.player.startAlbum(albumOne);
      await f.repository.deleteAlbum('one');
      await expectLater(
        f.player.resumeAlbum(albumOne),
        throwsA(isA<AppFailure>()),
      );
      await f.player.toggle();
      await f.player.toggle();
      expect(f.player.isPlaying, isFalse);
      final restored = PlayerController(
        FakeEngine(),
        FakeResolver(),
        f.repository,
      );
      addTearDown(() async {
        await restored.shutdown();
        restored.dispose();
      });
      await restored.restore(await f.repository.loadAlbums());
      expect(restored.current, isNull);
      expect(await f.repository.albumHistory('two'), isNull);
    },
  );

  test(
    'sequential completion stops and list loop wraps using persisted selection',
    () async {
      final f = await fixture();
      await f.player.startAlbum(albumOne, at: 2);
      f.engine.completedController.add(true);
      await settlePlayer(f.player);
      expect(f.player.current!.id, 'c');
      expect(f.player.isPlaying, isFalse);
      expect((await f.repository.loadTimeline()).length, 1);
      await f.player.setMode(PlaybackMode.listLoop);
      await f.player.resumeAlbum(albumOne);
      expect(f.player.mode, PlaybackMode.listLoop);
      f.engine.completedController.add(true);
      await settlePlayer(f.player);
      expect(f.player.current!.id, 'a');
      expect(f.player.isPlaying, isTrue);
      await f.player.previous();
      expect(f.player.current!.id, 'c');
    },
  );

  test(
    'shuffle visits complete bags, avoids boundary repeats and previous follows heard order',
    () async {
      final f = await fixture();
      await f.player.startAlbum(albumOne, mode: PlaybackMode.shuffle);
      final first = [f.player.current!.id];
      for (var i = 0; i < 2; i++) {
        await f.player.next();
        first.add(f.player.current!.id);
      }
      expect(first.toSet(), {'a', 'b', 'c'});
      final second = <String>[];
      for (var i = 0; i < 3; i++) {
        await f.player.next();
        second.add(f.player.current!.id);
      }
      expect(second.toSet(), {'a', 'b', 'c'});
      expect(second.first, isNot(first.last));
      await f.player.previous();
      expect(f.player.current!.id, second[1]);
      await f.player.next();
      expect(f.player.current!.id, second[2]);
      await f.player.seek(const Duration(seconds: 5));
      await f.player.previous();
      expect(f.player.current!.id, second[2]);
      expect(f.player.position.value, Duration.zero);
    },
  );

  test(
    'pause and resume create play activity; cleared active history stays cleared until next play',
    () async {
      final f = await fixture();
      await f.player.startAlbum(albumOne);
      await f.player.toggle();
      expect((await f.repository.loadTimeline()).length, 1);
      f.now = f.now.add(const Duration(hours: 1));
      await f.player.toggle();
      expect((await f.repository.loadTimeline()).length, 2);
      expect((await f.repository.albumHistory('one'))!.lastPlayedAt, f.now);
      await f.repository.clearHistory();
      await f.player.seek(const Duration(seconds: 18));
      await f.player.persist();
      expect(await f.repository.loadAlbumHistory(), isEmpty);
      expect(await f.repository.loadTimeline(), isEmpty);
      await f.player.toggle();
      await f.player.toggle();
      expect((await f.repository.loadTimeline()).single.position.inSeconds, 18);
    },
  );

  test(
    'expired URL refresh does not duplicate a successfully played session',
    () async {
      final engine = HistoryEngine();
      final f = await fixture(engine: engine);
      const remote = Track(
        id: 'remote',
        title: 'Remote',
        kind: SourceKind.bilibili,
        source: 'BV1234567890',
        cid: 4,
      );
      const album = Album(
        id: 'remote-album',
        title: 'Remote',
        tracks: [remote],
      );
      await f.repository.saveAlbum(album);
      await f.player.startAlbum(album);
      await f.player.seek(const Duration(seconds: 9));
      engine.errorController.add('HTTP 403 URL expired');
      await settlePlayer(f.player, interval: const Duration(milliseconds: 50));
      expect(engine.opens, 2);
      expect(engine.sought.inSeconds, 9);
      expect((await f.repository.loadTimeline()).length, 1);
      expect(f.player.error, isNull);
    },
  );
}
