import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bplayer/core/downloads.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/fakes.dart';
import 'package:bplayer/features/downloads/download_schedule.dart';

const _tracks = [
  Track(
    id: 'bili:1',
    title: 'One',
    kind: SourceKind.bilibili,
    source: 'BV1xx411c7mD',
    cid: 1,
  ),
  Track(
    id: 'bili:2',
    title: 'Two',
    kind: SourceKind.bilibili,
    source: 'BV1xx411c7mD',
    cid: 2,
  ),
  Track(
    id: 'bili:3',
    title: 'Three',
    kind: SourceKind.bilibili,
    source: 'BV1xx411c7mD',
    cid: 3,
  ),
];

class _AuthorizedResolver implements AuthorizedAudioDownloadResolver {
  final List<String> resolved = [];
  final Set<String> denied = {};

  @override
  bool supportsAudioDownload(Track track) => true;

  @override
  Future<PlaybackSource> resolveAudioDownload(
    Track track, {
    DownloadCancellation? cancellation,
  }) async {
    resolved.add(track.id);
    if (denied.contains(track.id)) {
      throw const AppFailure.localized(MessageKey.bilibiliDownloadNotPermitted);
    }
    return PlaybackSource(
      'https://media.example/${track.id}',
      downloadGrant: RemoteDownloadGrant(
        extension: '.m4a',
        permission: 'test permission',
        representation: track.id,
        bytes: 1,
      ),
    );
  }
}

class _BlockingSecondResolver extends _AuthorizedResolver {
  final secondStarted = Completer<void>();
  final releaseSecond = Completer<void>();

  @override
  Future<PlaybackSource> resolveAudioDownload(
    Track track, {
    DownloadCancellation? cancellation,
  }) async {
    if (track.id == 'bili:2') {
      if (!secondStarted.isCompleted) secondStarted.complete();
      await releaseSecond.future;
    }
    return super.resolveAudioDownload(track, cancellation: cancellation);
  }
}

class _SerialStore implements RemoteDownloadStore {
  _SerialStore({this.managedDirectory});

  final Directory? managedDirectory;
  final List<String> started = [];
  final List<String> removed = [];
  final List<Completer<bool>> gates = [];
  int active = 0;
  int maxActive = 0;

  @override
  Future<RecoveredDownload> download(
    Track track,
    PlaybackSource source,
    DownloadCancellation cancellation,
    void Function(int bytes, int total) onProgress, {
    Future<PlaybackSource> Function()? refreshSource,
  }) async {
    final gate = Completer<bool>();
    gates.add(gate);
    started.add(track.id);
    active++;
    maxActive = active > maxActive ? active : maxActive;
    cancellation.attach(() {
      if (!gate.isCompleted) gate.complete(false);
    });
    final completed = await gate.future;
    cancellation.detach();
    active--;
    final completedPath = managedDirectory == null
        ? '/managed/${track.id}.m4a'
        : p.join(
            managedDirectory!.path,
            '${sha256.convert(utf8.encode(track.id))}.m4a',
          );
    return RecoveredDownload(
      track,
      completed ? 1 : 0,
      1,
      completedPath: completed ? completedPath : null,
    );
  }

  void completeNext() =>
      gates.firstWhere((gate) => !gate.isCompleted).complete(true);

  @override
  Future<List<RecoveredDownload>> recover() async => [];

  @override
  Future<void> acknowledge(String trackId) async {}

  @override
  Future<void> remove(String trackId) async {
    removed.add(trackId);
  }
}

Future<void> _waitFor(bool Function() condition) async {
  for (var attempt = 0; attempt < 100 && !condition(); attempt++) {
    await Future<void>.delayed(Duration.zero);
  }
  expect(condition(), isTrue);
}

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory(
      '.scratch/download-queue-${DateTime.now().microsecondsSinceEpoch}',
    );
  });

  test(
    'album downloads resolve permission and transfer serially in order',
    () async {
      final resolver = _AuthorizedResolver();
      final store = _SerialStore(managedDirectory: directory);
      final controller = DownloadController(
        MemoryLibrary(),
        FakeResolver(),
        directory,
        remoteStore: store,
        schedule: DownloadSchedule(
          minimumGap: Duration.zero,
          bucketDuration: Duration.zero,
        ),
        downloadResolver: resolver,
      );
      addTearDown(controller.dispose);

      final saving = controller.saveAlbum(
        const Album(id: 'album', title: 'Album', tracks: _tracks),
      );
      await _waitFor(() => store.started.length == 1);
      expect(store.started, ['bili:1']);
      expect(controller.batchCompletedCount, 0);
      expect(controller.batchTotalCount, 3);
      expect(controller.batchInProgress, isTrue);
      expect(controller.items['bili:1']!.state, DownloadState.copying);
      expect(controller.items['bili:2']!.state, DownloadState.queued);
      expect(controller.items['bili:3']!.state, DownloadState.queued);

      store.completeNext();
      await _waitFor(() => store.started.length == 2);
      expect(controller.batchCompletedCount, 1);
      store.completeNext();
      await _waitFor(() => store.started.length == 3);
      expect(controller.batchCompletedCount, 2);
      store.completeNext();
      await saving;

      expect(store.started, ['bili:1', 'bili:2', 'bili:3']);
      expect(resolver.resolved, ['bili:1', 'bili:2', 'bili:3']);
      expect(store.maxActive, 1);
      expect(controller.batchCompletedCount, 3);
      expect(controller.batchInProgress, isFalse);
      expect(
        controller.items.values.map((item) => item.state),
        everyElement(DownloadState.ready),
      );
    },
  );

  test(
    'a denied chapter fails closed without stopping later queued work',
    () async {
      final resolver = _AuthorizedResolver()..denied.add('bili:2');
      final store = _SerialStore(managedDirectory: directory);
      final controller = DownloadController(
        MemoryLibrary(),
        FakeResolver(),
        directory,
        remoteStore: store,
        schedule: DownloadSchedule(
          minimumGap: Duration.zero,
          bucketDuration: Duration.zero,
        ),
        downloadResolver: resolver,
      );
      addTearDown(controller.dispose);

      final saving = controller.saveAlbum(
        const Album(id: 'album', title: 'Album', tracks: _tracks),
      );
      await _waitFor(() => store.started.length == 1);
      store.completeNext();
      await _waitFor(() => store.started.length == 2);
      expect(store.started, ['bili:1', 'bili:3']);
      store.completeNext();
      await saving;

      expect(resolver.resolved, ['bili:1', 'bili:2', 'bili:3']);
      expect(controller.items['bili:2']!.state, DownloadState.failed);
      expect(
        controller.items['bili:2']!.errorMessage!.key,
        MessageKey.bilibiliDownloadNotPermitted,
      );
      expect(controller.items['bili:3']!.state, DownloadState.ready);
    },
  );

  test('selected chapters queue in album order and remove together', () async {
    final repository = MemoryLibrary();
    final resolver = _AuthorizedResolver();
    final store = _SerialStore(managedDirectory: directory);
    final controller = DownloadController(
      repository,
      FakeResolver(),
      directory,
      remoteStore: store,
      schedule: DownloadSchedule(
        minimumGap: Duration.zero,
        bucketDuration: Duration.zero,
      ),
      downloadResolver: resolver,
    );
    addTearDown(controller.dispose);

    final saving = controller.saveTracks([_tracks.first, _tracks.last]);
    await _waitFor(() => store.started.length == 1);
    store.completeNext();
    await _waitFor(() => store.started.length == 2);
    store.completeNext();
    await saving;

    expect(store.started, ['bili:1', 'bili:3']);
    await controller.removeAll(['bili:1', 'bili:3']);
    expect(store.removed, ['bili:1', 'bili:3']);
    expect(controller.items, isEmpty);
  });

  test('re-downloading a removed chapter starts a fresh batch', () async {
    final repository = MemoryLibrary();
    final store = _SerialStore(managedDirectory: directory);
    final controller = DownloadController(
      repository,
      FakeResolver(),
      directory,
      remoteStore: store,
      schedule: DownloadSchedule(
        minimumGap: Duration.zero,
        bucketDuration: Duration.zero,
      ),
      downloadResolver: _AuthorizedResolver(),
    );
    addTearDown(controller.dispose);

    final initial = controller.saveTracks(_tracks.take(2));
    await _waitFor(() => store.started.length == 1);
    store.completeNext();
    await _waitFor(() => store.started.length == 2);
    store.completeNext();
    await initial;
    expect(controller.batchCompletedCount, 2);
    expect(controller.batchTotalCount, 2);

    await controller.remove(_tracks.first.id);
    final redownload = controller.save(_tracks.first);
    expect(controller.batchCompletedCount, 0);
    expect(controller.batchTotalCount, 1);

    await _waitFor(() => store.started.length == 3);
    store.completeNext();
    await redownload;
    expect(controller.batchCompletedCount, 1);
    expect(controller.batchTotalCount, 1);
  });

  test('pausing selected jobs leaves unrelated queued work running', () async {
    final store = _SerialStore(managedDirectory: directory);
    final controller = DownloadController(
      MemoryLibrary(),
      FakeResolver(),
      directory,
      remoteStore: store,
      schedule: DownloadSchedule(
        minimumGap: Duration.zero,
        bucketDuration: Duration.zero,
      ),
      downloadResolver: _AuthorizedResolver(),
    );
    addTearDown(controller.dispose);

    final saving = controller.saveAlbum(
      const Album(id: 'album', title: 'Album', tracks: _tracks),
    );
    await _waitFor(() => store.started.length == 1);
    controller.pauseAll(['bili:1', 'bili:2']);
    await _waitFor(() => store.started.length == 2);
    expect(store.started, ['bili:1', 'bili:3']);
    expect(controller.batchCompletedCount, 2);
    expect(controller.batchTotalCount, 3);
    expect(controller.items['bili:1']!.state, DownloadState.paused);
    expect(controller.items['bili:2']!.state, DownloadState.paused);

    final resumed = controller.saveTracks([_tracks.first, _tracks[1]]);
    expect(controller.batchCompletedCount, 0);
    expect(controller.batchTotalCount, 3);
    store.completeNext();
    await saving;

    expect(controller.items['bili:3']!.state, DownloadState.ready);

    await _waitFor(() => store.started.length == 3);
    store.completeNext();
    await _waitFor(() => store.started.length == 4);
    store.completeNext();
    await resumed;

    expect(store.started, ['bili:1', 'bili:3', 'bili:1', 'bili:2']);
    expect(controller.items['bili:1']!.state, DownloadState.ready);
    expect(controller.items['bili:2']!.state, DownloadState.ready);
    expect(controller.batchCompletedCount, 3);
    expect(controller.batchTotalCount, 3);
  });

  test(
    'cancelling an album stops the active transfer and pending queue',
    () async {
      final store = _SerialStore();
      final controller = DownloadController(
        MemoryLibrary(),
        FakeResolver(),
        directory,
        remoteStore: store,
        schedule: DownloadSchedule(
          minimumGap: Duration.zero,
          bucketDuration: Duration.zero,
        ),
        downloadResolver: _AuthorizedResolver(),
      );
      addTearDown(controller.dispose);

      final saving = controller.saveAlbum(
        const Album(id: 'album', title: 'Album', tracks: _tracks),
      );
      await _waitFor(() => store.started.length == 1);
      controller.cancel();
      await saving;

      expect(store.started, ['bili:1']);
      expect(controller.batchCompletedCount, 3);
      expect(controller.batchTotalCount, 3);
      expect(
        controller.items.values.map((item) => item.state),
        everyElement(DownloadState.cancelled),
      );
      expect(controller.busy, isFalse);

      final retrying = controller.saveTracks(_tracks.take(2));
      expect(controller.batchCompletedCount, 1);
      expect(controller.batchTotalCount, 3);
      await _waitFor(() => store.started.length == 2);
      store.completeNext();
      await _waitFor(() => store.started.length == 3);
      store.completeNext();
      await retrying;
      expect(controller.batchCompletedCount, 3);
      expect(controller.batchTotalCount, 3);
    },
  );

  test('publishes completion before resolving the next chapter', () async {
    final resolver = _BlockingSecondResolver();
    final store = _SerialStore(managedDirectory: directory);
    final controller = DownloadController(
      MemoryLibrary(),
      FakeResolver(),
      directory,
      remoteStore: store,
      schedule: DownloadSchedule(
        minimumGap: Duration.zero,
        bucketDuration: Duration.zero,
      ),
      downloadResolver: resolver,
    );
    addTearDown(controller.dispose);
    final publishedCompletedCounts = <int>[];
    controller.addListener(
      () => publishedCompletedCounts.add(controller.batchCompletedCount),
    );

    final saving = controller.saveTracks(_tracks.take(2));
    await _waitFor(() => store.started.length == 1);
    store.completeNext();
    await resolver.secondStarted.future;

    expect(controller.batchCompletedCount, 1);
    expect(publishedCompletedCounts, contains(1));
    expect(store.started, ['bili:1']);

    resolver.releaseSecond.complete();
    await _waitFor(() => store.started.length == 2);
    store.completeNext();
    await saving;
  });

  test(
    'album enqueue is atomic when the offline item limit is exceeded',
    () async {
      final store = _SerialStore();
      final controller = DownloadController(
        MemoryLibrary(),
        FakeResolver(),
        directory,
        remoteStore: store,
        schedule: DownloadSchedule(
          minimumGap: Duration.zero,
          bucketDuration: Duration.zero,
        ),
        downloadResolver: _AuthorizedResolver(),
      );
      addTearDown(controller.dispose);
      for (var index = 0; index < 199; index++) {
        final track = Track(
          id: 'existing:$index',
          title: 'Existing',
          kind: SourceKind.demo,
          source: 'fixture.wav',
        );
        controller.items[track.id] = DownloadItem(track, DownloadState.failed);
      }

      await expectLater(
        controller.saveAlbum(
          const Album(id: 'album', title: 'Album', tracks: _tracks),
        ),
        throwsA(isA<AppFailure>()),
      );
      expect(controller.items, hasLength(199));
      expect(store.started, isEmpty);
    },
  );
}
