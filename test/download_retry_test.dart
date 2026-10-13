import 'dart:io';
import 'package:bplayer/core/downloads.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/downloads/download_schedule.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/fakes.dart';

const _tracks = [
  Track(
    id: 'a',
    title: 'A',
    kind: SourceKind.bilibili,
    source: 'BV1xx411c7mD',
    cid: 1,
  ),
  Track(
    id: 'b',
    title: 'B',
    kind: SourceKind.bilibili,
    source: 'BV1xx411c7mD',
    cid: 2,
  ),
];

class _Resolver implements AuthorizedAudioDownloadResolver {
  final resolved = <String>[];
  @override
  bool supportsAudioDownload(Track track) => true;
  @override
  Future<PlaybackSource> resolveAudioDownload(
    Track track, {
    DownloadCancellation? cancellation,
  }) async {
    resolved.add(track.id);
    return const PlaybackSource(
      'https://fixture.invalid/audio',
      downloadGrant: RemoteDownloadGrant(
        extension: '.m4a',
        permission: 'fixture',
      ),
    );
  }
}

class _Store implements RemoteDownloadStore {
  int attempts = 0;
  int failures = 2;
  MessageKey key = MessageKey.networkFailed;
  @override
  Future<RecoveredDownload> download(
    Track track,
    PlaybackSource source,
    DownloadCancellation cancellation,
    void Function(int, int) onProgress, {
    Future<PlaybackSource> Function()? refreshSource,
  }) async {
    attempts++;
    if (attempts <= failures) {
      throw DownloadTransferFailure.localized(
        AppMessage(key),
        bytes: 100,
        total: 200,
        resumable: true,
        httpStatus: key == MessageKey.riskControl ? 429 : 503,
      );
    }
    onProgress(200, 200);
    return RecoveredDownload(
      track,
      200,
      200,
      completedPath: '/fixture/${track.id}.m4a',
    );
  }

  @override
  Future<List<RecoveredDownload>> recover() async => [];
  @override
  Future<void> acknowledge(String trackId) async {}
  @override
  Future<void> remove(String trackId) async {}
}

class _ImmediateSchedule extends DownloadSchedule {
  _ImmediateSchedule()
    : super(minimumGap: Duration.zero, bucketDuration: Duration.zero);
  final waits = <Duration>[];
  @override
  Duration beforeStart() => Duration.zero;
  @override
  Future<bool> wait(Duration delay, DownloadCancellation cancellation) async {
    waits.add(delay);
    return !cancellation.cancelled;
  }
}

void main() {
  test(
    'transient failure automatically reauthorizes and resumes saved bytes',
    () async {
      final store = _Store();
      final resolver = _Resolver();
      final schedule = _ImmediateSchedule();
      final controller = DownloadController(
        MemoryLibrary(),
        FakeResolver(),
        Directory('/unused'),
        remoteStore: store,
        downloadResolver: resolver,
        schedule: schedule,
      );
      addTearDown(controller.dispose);
      final prefixes = <int>[];
      controller.addListener(() {
        final item = controller.items['a'];
        if (item?.state == DownloadState.waiting) prefixes.add(item!.bytes);
      });
      await controller.save(_tracks.first);
      expect(store.attempts, 3);
      expect(resolver.resolved, ['a', 'a', 'a']);
      expect(prefixes, everyElement(100));
      expect(schedule.waits, hasLength(2));
      expect(controller.items['a']!.state, DownloadState.ready);
    },
  );

  test(
    'persistent rate control holds unrequested chapters after two cooldowns',
    () async {
      final store = _Store()
        ..failures = 100
        ..key = MessageKey.riskControl;
      final resolver = _Resolver();
      final schedule = _ImmediateSchedule();
      final controller = DownloadController(
        MemoryLibrary(),
        FakeResolver(),
        Directory('/unused'),
        remoteStore: store,
        downloadResolver: resolver,
        schedule: schedule,
      );
      addTearDown(controller.dispose);
      await controller.saveTracks(_tracks);
      expect(store.attempts, 3);
      expect(resolver.resolved, ['a', 'a', 'a']);
      expect(controller.items['a']!.bytes, 100);
      expect(controller.items['a']!.resumable, isTrue);
      expect(controller.items['b']!.state, DownloadState.paused);
      expect(
        controller.items['b']!.errorMessage!.key,
        MessageKey.downloadQueueHeld,
      );
      expect(schedule.cooldownUntil, isNotNull);
      expect(controller.busy, isFalse);
    },
  );

  test(
    'expired authentication holds the remaining queue without retrying',
    () async {
      final store = _Store()
        ..failures = 100
        ..key = MessageKey.loginRequired;
      final resolver = _Resolver();
      final controller = DownloadController(
        MemoryLibrary(),
        FakeResolver(),
        Directory('/unused'),
        remoteStore: store,
        downloadResolver: resolver,
        schedule: _ImmediateSchedule(),
      );
      addTearDown(controller.dispose);
      await controller.saveTracks(_tracks);
      expect(store.attempts, 1);
      expect(resolver.resolved, ['a']);
      expect(controller.items['b']!.state, DownloadState.paused);
    },
  );

  test(
    'pausing during retry preserves progress and drains the queue',
    () async {
      final controller = DownloadController(
        MemoryLibrary(),
        FakeResolver(),
        Directory('/unused'),
        remoteStore: _Store(),
        downloadResolver: _Resolver(),
        schedule: DownloadSchedule(minimumGap: Duration.zero),
      );
      final started = controller.save(_tracks.first);
      for (
        var i = 0;
        i < 30 && controller.items['a']?.state != DownloadState.waiting;
        i++
      ) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(controller.items['a']!.state, DownloadState.waiting);
      controller.pauseAll(['a']);
      await started;
      expect(controller.items['a']!.state, DownloadState.paused);
      expect(controller.items['a']!.bytes, 100);
      expect(controller.items['a']!.resumable, isTrue);
      await controller.shutdown();
      controller.dispose();
    },
  );
}
