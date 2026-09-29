import 'dart:async';
import 'dart:io';

import 'package:bplayer/core/catalog.dart';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_backup.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fakes.dart';

const audio = Track(
  id: 'one',
  title: 'One audio',
  kind: SourceKind.bilibili,
  source: 'BV1234567890',
  cid: 1,
);
const second = Track(
  id: 'two',
  title: 'Second audio',
  kind: SourceKind.bilibili,
  source: 'BV1234567890',
  cid: 2,
  page: 2,
);
const summary = Track(
  id: 'summary',
  title: 'Video',
  kind: SourceKind.bilibili,
  source: 'BV1234567890',
  page: null,
);

class ControlledLibrary extends MemoryLibrary {
  Completer<void>? saving;
  bool fail = false;
  @override
  Future<void> saveAlbum(Album album) async {
    await saving?.future;
    if (fail) throw const AppFailure.localized(MessageKey.operationFailed);
    await super.saveAlbum(album);
  }
}

class AudioCatalog implements Catalog, SourcePreviewCatalog {
  List<Track> tracks = [audio];
  int calls = 0;
  Completer<void>? waiting;
  @override
  Future<SourcePreview> previewSource(String source) async {
    calls++;
    await waiting?.future;
    return SourcePreview(tracks);
  }

  @override
  Future<List<Track>> importSource(String source) async =>
      (await previewSource(source)).tracks;
  @override
  Future<SearchPage> search(String query, {int page = 1}) async =>
      const SearchPage([summary]);
}

void main() {
  test(
    'opening demo never mistakes liked chapters for its regular album',
    () async {
      final library = LibraryController(
        MemoryLibrary(),
        FakePicker(),
        DemoCatalog(),
      );
      addTearDown(library.dispose);
      await library.load();
      await library.toggleLike(DemoCatalog.tracks.first);
      await library.openDemo();
      expect(library.selected!.isLike, isFalse);
      expect(library.albums.first.isLike, isTrue);
    },
  );

  test(
    'permanent album is created, pinned and protected, even when empty',
    () async {
      final repo = MemoryLibrary();
      final library = LibraryController(repo, FakePicker());
      addTearDown(library.dispose);
      await library.load();
      expect(library.albums.single.id, Album.likeId);
      expect(repo.albums[Album.likeId]?.title, 'like');
      await library.create('like');
      expect(library.albums.first.isLike, isTrue);
      expect(library.albums.last.isLike, isFalse);
      await expectLater(
        library.remove(library.likeAlbum),
        throwsA(isA<AppFailure>()),
      );
      await expectLater(
        library.update(library.likeAlbum.copyWith(title: 'Renamed')),
        throwsA(isA<AppFailure>()),
      );
      await library.toggleLike(audio);
      await library.toggleLike(audio);
      await library.load();
      expect(library.albums.first.tracks, isEmpty);
    },
  );

  test('hearts and bulk merge deduplicate exact audio identities', () async {
    final library = LibraryController(MemoryLibrary(), FakePicker());
    addTearDown(library.dispose);
    await library.load();
    await library.toggleLike(audio);
    const alias = Track(
      id: 'different-import-id',
      title: 'Other title',
      kind: SourceKind.bilibili,
      source: 'BV1234567890',
      cid: 1,
    );
    await library.merge(library.likeAlbum, [alias, second]);
    expect(library.likeAlbum.tracks.map((track) => track.id), ['one', 'two']);
    expect(library.isLiked(alias), isTrue);
    await library.toggleLike(alias);
    expect(library.likeAlbum.tracks.single, second);
    expect(library.isLiked(audio), isFalse);
    expect(library.selected, isNull);
  });

  test(
    'failed and overlapping writes never publish a lost or false like',
    () async {
      final repo = ControlledLibrary();
      final library = LibraryController(repo, FakePicker());
      addTearDown(library.dispose);
      await library.load();
      repo.saving = Completer<void>();
      final saving = library.toggleLike(audio);
      expect(library.changingLike, isTrue);
      expect(library.isLiked(audio), isFalse);
      await expectLater(library.toggleLike(second), throwsA(isA<AppFailure>()));
      await expectLater(
        library.merge(library.likeAlbum, [second]),
        throwsA(isA<AppFailure>()),
      );
      repo.saving!.complete();
      await saving;
      expect(library.likeAlbum.tracks, [audio]);
      repo.fail = true;
      await expectLater(library.toggleLike(audio), throwsA(isA<AppFailure>()));
      expect(library.isLiked(audio), isTrue);
      expect(library.changingLike, isFalse);
    },
  );

  test('500 audio and 200 regular album limits leave room for like', () async {
    final library = LibraryController(MemoryLibrary(), FakePicker());
    addTearDown(library.dispose);
    await library.load();
    final tracks = List.generate(
      500,
      (index) => Track(
        id: '$index',
        title: 'Audio $index',
        kind: SourceKind.local,
        source: 'owned-$index.m4a',
      ),
    );
    await library.merge(library.likeAlbum, tracks);
    await expectLater(library.toggleLike(audio), throwsA(isA<AppFailure>()));
    expect(library.likeAlbum.tracks, hasLength(500));
    for (var i = 0; i < 200; i++) {
      await library.create('Album $i');
    }
    expect(library.albums, hasLength(201));
    await expectLater(library.create('Overflow'), throwsA(isA<AppFailure>()));
  });

  test(
    'search resolves only on demand and never bulk likes multipart videos',
    () async {
      final catalog = AudioCatalog();
      final discovery = DiscoveryController(live: catalog);
      addTearDown(discovery.dispose);
      await discovery.search('video');
      expect(catalog.calls, 0);
      expect(await discovery.audioToLike(summary), audio);
      expect(discovery.results.single.cid, 1);
      expect(discovery.preview, isEmpty);
      catalog.tracks = [audio, second];
      expect(await discovery.audioToLike(summary), isNull);
      expect(discovery.preview, [audio, second]);
      expect(catalog.calls, 2);
    },
  );

  test(
    'player summary likes a sole chapter but requires multipart selection',
    () async {
      expect(summary.page, isNull);
      final catalog = AudioCatalog();
      final repo = MemoryLibrary();
      final library = LibraryController(repo, FakePicker(), null, catalog);
      await library.load();
      await library.toggleLike(summary);
      expect(library.likeAlbum.tracks, [audio]);
      expect(library.isLiked(summary), isTrue);
      await library.toggleLike(summary);
      expect(catalog.calls, 1, reason: 'Unlike uses the saved stable identity');
      catalog.tracks = [audio, second];
      await library.load();
      await expectLater(
        library.toggleLike(summary),
        throwsA(isA<AppFailure>()),
      );
      expect(library.likeAlbum.tracks, isEmpty);
      const numberedSummary = Track(
        id: 'numbered-summary',
        title: 'Video page two',
        kind: SourceKind.bilibili,
        source: 'BV1234567890',
        page: 2,
      );
      await library.toggleLike(numberedSummary);
      expect(library.likeAlbum.tracks, [second]);
      await library.toggleLike(numberedSummary);
      catalog.waiting = Completer<void>();
      final pending = library.toggleLike(summary);
      library.dispose();
      catalog.waiting!.complete();
      await expectLater(pending, throwsA(isA<AppFailure>()));
      expect(repo.albums[Album.likeId]!.tracks, isEmpty);
    },
  );

  test(
    'unnumbered summary never aliases one liked multipart chapter',
    () async {
      final catalog = AudioCatalog()..tracks = [audio, second];
      final library = LibraryController(
        MemoryLibrary(),
        FakePicker(),
        null,
        catalog,
      );
      addTearDown(library.dispose);
      await library.load();
      await library.toggleLike(audio);
      expect(library.isLiked(summary), isFalse);
      await expectLater(
        library.toggleLike(summary),
        throwsA(isA<AppFailure>()),
      );
      expect(library.likeAlbum.tracks, [audio]);
      expect(library.isLiked(summary), isFalse);
    },
  );

  test(
    'unnumbered summary reveals then reverses an existing unique like',
    () async {
      final catalog = AudioCatalog();
      final library = LibraryController(
        MemoryLibrary(),
        FakePicker(),
        null,
        catalog,
      );
      addTearDown(library.dispose);
      await library.load();
      await library.toggleLike(audio);
      expect(library.isLiked(summary), isFalse);
      await library.toggleLike(summary);
      expect(library.likeAlbum.tracks, [audio]);
      expect(library.isLiked(summary), isTrue);
      await library.toggleLike(summary);
      expect(library.likeAlbum.tracks, isEmpty);
      expect(library.isLiked(summary), isFalse);
    },
  );

  test(
    'SQLite and backup preserve pinned likes with 200 regular albums',
    () async {
      sqfliteFfiInit();
      final directory = await Directory.systemTemp.createTemp('bplayer-like-');
      final repo = await SqliteLibrary.open(
        databaseFactoryFfi,
        '${directory.path}/library.sqlite',
      );
      final library = LibraryController(repo, FakePicker());
      addTearDown(() async {
        library.dispose();
        await repo.close();
        await directory.delete(recursive: true);
      });
      final backup = SqliteBackupStore(repo.database, directory);
      await repo.saveAlbum(const Album(id: 'regular-0', title: 'Older album'));
      final olderArchive = await backup.create();
      await library.load();
      await library.toggleLike(audio);
      for (var i = 0; i < 200; i++) {
        await repo.saveAlbum(Album(id: 'regular-$i', title: 'Album $i'));
      }
      final loaded = await repo.loadAlbums();
      expect(loaded, hasLength(201));
      expect(loaded.first.id, Album.likeId);
      await expectLater(
        repo.deleteAlbum(Album.likeId),
        throwsA(isA<AppFailure>()),
      );
      await expectLater(
        repo.saveAlbum(Album.like.copyWith(title: 'Rename')),
        throwsA(isA<AppFailure>()),
      );
      final artifact = await backup.create();
      await library.toggleLike(audio);
      await backup.stageRestore(artifact.bytes);
      await backup.applyPendingRestore();
      await library.load();
      expect(library.isLiked(audio), isTrue);
      expect(library.albums, hasLength(201));
      await backup.stageRestore(olderArchive.bytes);
      await backup.applyPendingRestore();
      await library.load();
      expect(library.albums, hasLength(2));
      expect(library.albums.first.id, Album.likeId);
      expect(library.likeAlbum.tracks, isEmpty);
      final other = LibraryController(MemoryLibrary(), FakePicker());
      await other.load();
      expect(other.likeAlbum.tracks, isEmpty);
      other.dispose();
    },
  );
}
