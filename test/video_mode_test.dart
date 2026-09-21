import 'dart:async';
import 'dart:io';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/infrastructure/storage/local_audio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'support/fakes.dart';
import 'support/history_fixture.dart';
import 'support/video_fakes.dart';

class _LaggingVideoEngine extends FakeVideoEngine {
  @override
  Future<void> play() async => active = true;
  @override
  Future<void> pause() async => active = false;
}

void main() {
  sqfliteFfiInit();
  test(
    'mode changes preserve one history session, position, rate and play intent',
    () async {
      final engine = FakeVideoEngine();
      final resolver = FakeModeResolver();
      final f = await HistoryFixture.create(engine: engine, resolver: resolver);
      addTearDown(f.close);
      await f.player.startAlbum(albumOne);
      expect(resolver.requested, [MediaMode.audio]);
      await f.player.seek(const Duration(seconds: 32));
      await f.player.setRate(1.5);
      final session = (await f.repository.loadTimeline()).single.id;
      await f.player.setMediaMode(MediaMode.video);
      expect(f.player.mediaMode, MediaMode.video);
      expect(engine.sought, const Duration(seconds: 32));
      expect(engine.active, isTrue);
      expect(engine.rate, 1.5);
      expect(engine.sources.last.externalAudioUri, isNotNull);
      expect((await f.repository.loadTimeline()).single.id, session);
      expect(f.player.albumId, albumOne.id);
      await f.player.setMediaMode(MediaMode.audio);
      expect(engine.sources.last.externalAudioUri, isNull);
      expect(engine.modes.last, MediaMode.audio);
      expect(engine.active, isTrue);
      expect((await f.repository.loadTimeline()).single.id, session);
    },
  );

  test(
    'switching a loaded paused chapter and near-end position stays paused',
    () async {
      final engine = FakeVideoEngine();
      final resolver = FakeModeResolver();
      final player = PlayerController(engine, resolver, MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([historyA], 0);
      await player.pause();
      await player.seek(const Duration(milliseconds: 119500));
      await player.setMediaMode(MediaMode.video);
      expect(engine.active, isFalse);
      expect(player.isPlaying, isFalse);
      expect(engine.sought, const Duration(milliseconds: 119500));
      await player.setVolume(0.25);
      expect(engine.volume, 0.25);
      await player.toggleMute();
      expect(engine.volume, 0);
      await player.toggleMute();
      expect(engine.volume, 0.25);
    },
  );

  test(
    'manual pause or route loss during mode resolution cancels autoplay',
    () async {
      final engine = FakeVideoEngine();
      final resolver = FakeModeResolver()
        ..videoPending = Completer<PlaybackSource>();
      final player = PlayerController(engine, resolver, MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([historyA], 0);
      final switchMode = player.setMediaMode(MediaMode.video);
      await Future<void>.delayed(Duration.zero);
      expect(player.loading, isTrue);
      final pause = player.pause();
      resolver.videoPending!.complete(const PlaybackSource('fixture-video'));
      await Future.wait([switchMode, pause]);
      expect(player.mediaMode, MediaMode.video);
      expect(engine.active, isFalse);
      expect(player.errorMessage, isNull);
    },
  );

  test(
    'video failure is explicit and audio retry retains the chapter position',
    () async {
      final engine = FakeVideoEngine();
      final resolver = FakeModeResolver()..failVideo = true;
      final player = PlayerController(engine, resolver, MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([historyA], 0);
      await player.seek(const Duration(seconds: 18));
      await player.setMediaMode(MediaMode.video);
      expect(player.errorMessage?.key, MessageKey.videoUnavailable);
      expect(engine.active, isFalse);
      expect(player.current?.id, historyA.id);
      await player.setMediaMode(MediaMode.audio);
      expect(engine.active, isFalse);
      expect(player.errorMessage, isNull);
      expect(engine.sought, const Duration(seconds: 18));
    },
  );

  test(
    'video resolver bypasses saved audio while audio mode uses it',
    () async {
      final directory = await Directory(
        '.scratch/video-resolver-test',
      ).create(recursive: true);
      addTearDown(() => directory.delete(recursive: true));
      final file = await File(
        '${directory.path}/saved.m4a',
      ).writeAsBytes([1, 2, 3]);
      const track = Track(
        id: 'remote',
        title: 'Remote',
        kind: SourceKind.bilibili,
        source: 'BVfixture',
        cid: 1,
      );
      final repository = MemoryLibrary()..offline[track.id] = file.path;
      final remote = FakeModeResolver();
      final resolver = LocalFirstResolver(repository, remote);
      final engine = FakeVideoEngine();
      final player = PlayerController(engine, resolver, repository);
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.startAlbum(
        const Album(
          id: 'library-album',
          title: 'Library album',
          tracks: [track],
        ),
      );
      expect(engine.opened?.uri, contains('saved.m4a'));
      expect(remote.requested, isEmpty);
      await player.setMediaMode(MediaMode.video);
      expect(engine.opened?.uri, 'fixture-video:remote');
      expect(engine.opened?.externalAudioUri, 'fixture-audio:remote');
      expect(remote.requested, [MediaMode.video]);
    },
  );

  test(
    'restored unloaded position preloads video without starting playback',
    () async {
      final engine = FakeVideoEngine();
      final repository = MemoryLibrary()
        ..last = historyA.id
        ..progress[historyA.id] = const Duration(seconds: 12);
      final player = PlayerController(engine, FakeModeResolver(), repository);
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.restore([albumOne]);
      expect(engine.opened, isNull);
      await player.setMediaMode(MediaMode.video);
      expect(engine.sources, hasLength(1));
      expect(engine.sought, const Duration(seconds: 12));
      expect(engine.active, isFalse);
      expect(player.mediaMode, MediaMode.video);
    },
  );

  test(
    'audio request waits out pending video resolution for safe car entry',
    () async {
      final engine = FakeVideoEngine();
      final resolver = FakeModeResolver()
        ..videoPending = Completer<PlaybackSource>();
      final player = PlayerController(engine, resolver, MemoryLibrary());
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([historyA], 0);
      await player.seek(const Duration(seconds: 9));
      final video = player.setMediaMode(MediaMode.video);
      await Future<void>.delayed(Duration.zero);
      final audio = player.setMediaMode(MediaMode.audio);
      resolver.videoPending!.complete(
        const PlaybackSource(
          'fixture-video',
          externalAudioUri: 'fixture-audio',
        ),
      );
      await Future.wait([video, audio]);
      expect(player.mediaMode, MediaMode.audio);
      expect(engine.modes.last, MediaMode.audio);
      expect(engine.sources.last.externalAudioUri, isNull);
      expect(engine.sought, const Duration(seconds: 9));
      expect(engine.active, isTrue);
    },
  );

  test(
    'mode changes use accepted play intent before native events arrive',
    () async {
      final engine = _LaggingVideoEngine();
      final player = PlayerController(
        engine,
        FakeModeResolver(),
        MemoryLibrary(),
      );
      addTearDown(() async {
        await player.shutdown();
        player.dispose();
      });
      await player.start([historyA], 0);
      expect(player.isPlaying, isFalse);
      expect(engine.active, isTrue);
      await player.setMediaMode(MediaMode.video);
      expect(engine.active, isTrue);
      await player.pause();
      await player.setMediaMode(MediaMode.audio);
      expect(engine.active, isFalse);
    },
  );
}
