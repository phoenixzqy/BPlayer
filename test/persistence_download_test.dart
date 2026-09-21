import 'dart:io';

import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:bplayer/infrastructure/demo/demo_resolver.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:bplayer/infrastructure/storage/local_audio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'SQLite persists stable references, local edits, progress, bookmarks after reopen',
    () async {
      final directory = Directory('.scratch/test-sqlite');
      await directory.create(recursive: true);
      final path = '${directory.absolute.path}/library.sqlite';
      var repo = await SqliteLibrary.open(databaseFactoryFfi, path);
      await repo.saveAlbum(
        const Album(
          id: 'album',
          title: '我的章节 · My chapter',
          tracks: DemoCatalog.decoderTracks,
        ),
      );
      await repo.savePosition('demo:1', const Duration(seconds: 9));
      await repo.saveLastTrack('demo:1');
      await repo.addBookmark(
        const Bookmark('demo:1', Duration(seconds: 4), 'A note'),
      );
      await repo.close();
      repo = await SqliteLibrary.open(databaseFactoryFfi, path);
      expect(
        (await repo.loadAlbums()).single.tracks.first.source,
        'chapter-1.wav',
      );
      expect((await repo.loadPosition('demo:1')).inSeconds, 9);
      expect(await repo.loadLastTrack(), 'demo:1');
      expect((await repo.bookmarks('demo:1')).single.label, 'A note');
      await repo.close();
      await directory.delete(recursive: true);
    },
  );
  test(
    'authorized demo copy is verified and preferred for offline playback',
    () async {
      final root = Directory('.scratch/test-download');
      final repo = MemoryLibrary();
      final resolver = LocalFirstResolver(
        repo,
        FakeResolver(),
        demo: DemoResolver(Directory('${root.path}/demo')),
      );
      final downloader = DownloadController(
        repo,
        resolver,
        Directory('${root.path}/offline'),
      );
      await downloader.restore([]);
      await downloader.save(DemoCatalog.decoderTracks.first);
      expect(downloader.items['demo:1']!.state, DownloadState.ready);
      final path = await repo.offlinePath('demo:1');
      expect(path, isNotNull);
      expect(await File(path!).length(), greaterThan(100000));
      await Directory('${root.path}/demo').delete(recursive: true);
      expect(
        (await resolver.resolve(DemoCatalog.decoderTracks.first)).uri,
        p.normalize(File(path).absolute.path),
      );
      await downloader.remove('demo:1');
      expect(await File(path).exists(), isFalse);
      expect(await repo.offlinePath('demo:1'), isNull);
      downloader.dispose();
      await root.delete(recursive: true);
    },
  );
  test('Bilibili offline storage cannot be enabled without rights', () async {
    final downloader = DownloadController(
      MemoryLibrary(),
      FakeResolver(),
      Directory('.scratch/no-download'),
    );
    const track = Track(
      id: 'b',
      title: 'Restricted',
      kind: SourceKind.bilibili,
      source: 'BV1xx411c7mD',
    );
    await expectLater(downloader.save(track), throwsA(isA<AppFailure>()));
    expect(downloader.items, isEmpty);
    downloader.dispose();
  });
  test(
    'offline copy queues overlap, cancels all and cleans partial files on restart',
    () async {
      final root = Directory('.scratch/test-cancellation');
      final repo = MemoryLibrary();
      final resolver = LocalFirstResolver(
        repo,
        FakeResolver(),
        demo: DemoResolver(Directory('${root.path}/demo')),
      );
      final offline = Directory('${root.path}/offline');
      await offline.create(recursive: true);
      final stale = File('${offline.path}/interrupted.part');
      await stale.writeAsString('unfinished');
      final downloader = DownloadController(repo, resolver, offline);
      await downloader.restore([]);
      expect(await stale.exists(), isFalse);
      final active = downloader.save(DemoCatalog.decoderTracks.first);
      final queued = downloader.save(DemoCatalog.decoderTracks.last);
      expect(downloader.items['demo:2']!.state, DownloadState.queued);
      downloader.cancel();
      await Future.wait([active, queued]);
      expect(downloader.items['demo:1']!.state, DownloadState.cancelled);
      expect(downloader.items['demo:2']!.state, DownloadState.cancelled);
      expect(await repo.offlinePath('demo:1'), isNull);
      expect(await offline.list().toList(), isEmpty);
      await downloader.shutdown();
      downloader.dispose();
      await root.delete(recursive: true);
    },
  );
}
