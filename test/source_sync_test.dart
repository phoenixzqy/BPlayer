import 'dart:async';
import 'dart:io';
import 'package:bplayer/core/album_source.dart';
import 'package:bplayer/core/artwork.dart';
import 'package:bplayer/core/catalog.dart';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/following.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'support/fakes.dart';

const syncBv = 'BV1234567890';
Track chapter(int cid, {String? title, String author = 'Narrator'}) => Track(
  id: 'bilibili:$syncBv:$cid',
  title: title ?? 'Chapter $cid',
  kind: SourceKind.bilibili,
  source: syncBv,
  cid: cid,
  author: author,
  duration: const Duration(minutes: 5),
);
final source = AlbumSourceIdentity(
  kind: AlbumSourceKind.season,
  id: '12',
  creatorId: '42',
);
AlbumProvenance baseline(List<Track> tracks, {String title = 'Source book'}) =>
    AlbumProvenance(source: source, tracks: tracks, title: title);
Album imported(List<Track> tracks, {List<Track>? local}) => Album(
  id: 'book',
  title: 'Source book',
  tracks: local ?? tracks,
  provenance: baseline(tracks),
);

class SyncCatalog implements Catalog, SourcePreviewCatalog {
  SyncCatalog(this.next);
  SourcePreview next;
  Object? failure;
  Completer<SourcePreview>? pending;
  final requests = <String>[];
  @override
  Future<SourcePreview> previewSource(String source) async {
    requests.add(source);
    if (failure != null) throw failure!;
    return pending?.future ?? next;
  }

  @override
  Future<List<Track>> importSource(String source) async => next.tracks;
  @override
  Future<SearchPage> search(String query, {int page = 1}) async =>
      const SearchPage([]);
}

class CancellableSyncCatalog extends SyncCatalog
    implements CancellableSourcePreviewCatalog {
  CancellableSyncCatalog(super.next);
  CatalogRequest? request;
  @override
  Future<SourcePreview> previewSource(
    String source, {
    CatalogRequest? request,
  }) {
    this.request = request;
    return super.previewSource(source);
  }
}

void main() {
  sqfliteFfiInit();
  final a = chapter(1);
  final b = chapter(2);
  final c = chapter(3);
  final d = chapter(4);
  Matcher failure(MessageKey key) =>
      isA<AppFailure>().having((e) => e.presentation.key, 'message', key);

  test('source identities serialize only canonical stable inputs', () {
    for (final identity in [
      source,
      AlbumSourceIdentity(kind: AlbumSourceKind.video, id: syncBv, page: 2),
      AlbumSourceIdentity(kind: AlbumSourceKind.favorites, id: '15'),
      AlbumSourceIdentity(
        kind: AlbumSourceKind.series,
        id: '5',
        creatorId: '2',
      ),
    ]) {
      expect(
        AlbumSourceIdentity.fromJson(identity.toJson()).canonicalUrl,
        identity.canonicalUrl,
      );
      expect(identity.canonicalUrl, isNot(contains('token')));
    }
    expect(
      () => AlbumSourceIdentity(
        kind: AlbumSourceKind.video,
        id: 'https://cdn.example/audio?token=secret',
      ),
      throwsA(failure(MessageKey.invalidSource)),
    );
    expect(
      () => AlbumSourceIdentity(kind: AlbumSourceKind.series, id: '1'),
      throwsA(failure(MessageKey.invalidSource)),
    );
    expect(
      () => baseline([
        Track(
          id: 'bad',
          title: 'bad',
          kind: SourceKind.bilibili,
          source: 'https://cdn.example/a',
          cid: 1,
        ),
      ]),
      throwsA(failure(MessageKey.sourceSyncIncomplete)),
    );
  });

  test(
    'three-way merge preserves local edits/order/additions, previews all changes',
    () {
      final local = imported([a, b, c]).copyWith(
        title: 'My book',
        tracks: [
          c,
          chapter(1, title: 'My chapter'),
          d,
        ],
      );
      final next = baseline([
        chapter(1, title: 'Updated', author: 'New narrator'),
        c,
        chapter(5),
      ], title: 'Updated source');
      final preview = SourceSyncPreview(local, next);
      expect(preview.additions.map((t) => t.cid), [5]);
      expect(preview.removals.map((t) => t.cid), [2]);
      expect(preview.metadataChanges.map((t) => t.cid), [1]);
      expect(preview.albumMetadataChanged, isTrue);
      final merged = preview.apply();
      expect(merged.title, 'My book');
      expect(merged.tracks.map((t) => t.cid), [3, 1, 4, 5]);
      expect(merged.tracks[1].title, 'My chapter');
      expect(merged.tracks[1].author, 'New narrator');
      expect(merged.provenance!.tracks.map((t) => t.cid), [1, 3, 5]);
      final again = SourceSyncPreview(merged, next).apply();
      expect(albumSnapshot(again), albumSnapshot(merged));
    },
  );

  test(
    'partial import and local removal remain excluded across removal/reappearance',
    () {
      final local = imported([a, b], local: [a]);
      final first = SourceSyncPreview(local, baseline([a, b, c])).apply();
      expect(first.tracks.map((t) => t.cid), [1, 3]);
      final second = SourceSyncPreview(first, baseline([a, c])).apply();
      final third = SourceSyncPreview(second, baseline([a, b, c])).apply();
      expect(third.tracks.map((t) => t.cid), [1, 3]);
      expect(third.provenance!.excluded, contains(sourceTrackIdentity(b)));
    },
  );

  test(
    'missing chapters stay unless explicitly removed and order is opt-in',
    () {
      final local = imported([a, b, c]);
      final preview = SourceSyncPreview(local, baseline([c, a]));
      expect(preview.orderChanged, isTrue);
      expect(preview.apply().tracks.map((t) => t.cid), [1, 2, 3]);
      expect(preview.apply(removeMissing: true).tracks.map((t) => t.cid), [
        1,
        3,
      ]);
      expect(preview.apply(useSourceOrder: true).tracks.map((t) => t.cid), [
        3,
        1,
        2,
      ]);
      expect(
        preview
            .apply(removeMissing: true, useSourceOrder: true)
            .tracks
            .map((t) => t.cid),
        [3, 1],
      );
      expect(SourceSyncPreview(local, baseline([])).apply().tracks, [a, b, c]);
      expect(
        SourceSyncPreview(
          local,
          baseline([]),
        ).apply(removeMissing: true).tracks,
        isEmpty,
      );
    },
  );

  test(
    'unmodified album/track metadata updates; no-provenance albums never guess',
    () {
      final next = SourceSyncPreview(
        imported([a]),
        baseline([chapter(1, title: 'New chapter')], title: 'New book'),
      ).apply();
      expect(next.title, 'New book');
      expect(next.tracks.single.title, 'New chapter');
      expect(
        () => SourceSyncPreview(
          Album(id: 'legacy', title: 'Legacy', tracks: [a]),
          baseline([a]),
        ),
        throwsA(failure(MessageKey.sourceSyncUnavailable)),
      );
    },
  );

  test(
    'default chapter artwork updates without overwriting a custom album cover',
    () {
      final beforeCover = CoverUri.parse(
        'https://i0.hdslb.com/bfs/archive/old.jpg',
      )!;
      final nextCover = CoverUri.parse(
        'https://i0.hdslb.com/bfs/archive/new.jpg',
      )!;
      final custom = CoverUri.parse(
        'https://i0.hdslb.com/bfs/archive/custom.jpg',
      )!;
      final old = Track.fromJson({...a.toJson(), 'cover': '$beforeCover'});
      final next = Track.fromJson({...a.toJson(), 'cover': '$nextCover'});
      final original = imported([old]).copyWith(cover: beforeCover);
      expect(
        SourceSyncPreview(original, baseline([next])).apply().cover,
        nextCover,
      );
      expect(
        SourceSyncPreview(
          original.copyWith(cover: custom),
          baseline([next]),
        ).apply().cover,
        custom,
      );
    },
  );

  test(
    'merged chapter and exclusion budgets fail instead of truncating snapshots',
    () {
      final tracks = List.generate(499, (i) => chapter(i + 1));
      final local = imported(tracks, local: [...tracks, chapter(999)]);
      expect(
        () => SourceSyncPreview(
          local,
          baseline([...tracks, chapter(500)]),
        ).apply(),
        throwsA(failure(MessageKey.chapterLimit)),
      );
      expect(
        () => baseline([a]).excluding(List.generate(5001, (i) => '$i')),
        throwsA(failure(MessageKey.sourceSyncHistoryLimit)),
      );
    },
  );

  group('transactional persistence', () {
    late SqliteLibrary repo;
    setUp(() async {
      repo = await SqliteLibrary.open(
        databaseFactoryFfiNoIsolate,
        inMemoryDatabasePath,
      );
    });
    tearDown(() => repo.close());

    test(
      'playback snapshot hook runs only after confirmed successful commit',
      () async {
        final original = imported([a, b]);
        await repo.saveAlbum(original);
        final controller = LibraryController(repo, FakePicker());
        addTearDown(controller.dispose);
        await controller.load();
        final retained = <String>[];
        controller.onSourceSyncApplied = retained.add;
        final preview = SourceSyncPreview(original, baseline([a, c]));
        expect(retained, isEmpty);
        await repo.saveAlbum(original.copyWith(title: 'Concurrent edit'));
        await expectLater(
          controller.applySourceSync(preview),
          throwsA(failure(MessageKey.sourceSyncConflict)),
        );
        expect(retained, isEmpty);
        final current = (await repo.loadAlbums()).singleWhere(
          (album) => !album.isLike,
        );
        await controller.applySourceSync(
          SourceSyncPreview(current, baseline([a, c])),
          removeMissing: true,
        );
        expect(retained, ['book']);
        expect(
          (await repo.loadAlbums())
              .singleWhere((album) => !album.isLike)
              .tracks
              .map((t) => t.cid),
          [1, 3],
        );
      },
    );

    test(
      'disposing cancels source work and cannot publish a late preview',
      () async {
        final original = imported([a]);
        await repo.saveAlbum(original);
        final catalog = CancellableSyncCatalog(
          SourcePreview([a, b], source: source, isComplete: true),
        );
        catalog.pending = Completer<SourcePreview>();
        final controller = LibraryController(repo, FakePicker(), null, catalog);
        final loading = controller.previewSourceSync(original);
        controller.dispose();
        expect(catalog.request!.isCancelled, isTrue);
        catalog.pending!.complete(catalog.next);
        await expectLater(
          loading,
          throwsA(failure(MessageKey.sourceSyncConflict)),
        );
        expect(
          albumSnapshot(
            (await repo.loadAlbums()).singleWhere((album) => !album.isLike),
          ),
          albumSnapshot(original),
        );
      },
    );

    test(
      'baseline and local snapshot roundtrip together; failed apply is atomic',
      () async {
        final original = imported([a, b], local: [a]);
        await repo.saveAlbum(original);
        final preview = SourceSyncPreview(original, baseline([a, b, c]));
        await repo.database.execute(
          "CREATE TRIGGER reject_sync BEFORE INSERT ON albums WHEN NEW.title = 'Rejected' BEGIN SELECT RAISE(ABORT, 'fixture'); END",
        );
        await expectLater(
          repo.applySourceSync(
            original,
            preview.apply().copyWith(title: 'Rejected'),
          ),
          throwsA(isA<DatabaseException>()),
        );
        expect(
          albumSnapshot(
            (await repo.loadAlbums()).singleWhere((album) => !album.isLike),
          ),
          albumSnapshot(original),
        );
        await repo.applySourceSync(original, preview.apply());
        final saved = (await repo.loadAlbums()).singleWhere(
          (album) => !album.isLike,
        );
        expect(saved.tracks.map((t) => t.cid), [1, 3]);
        expect(saved.provenance!.tracks.map((t) => t.cid), [1, 2, 3]);
        expect(saved.provenance!.source.canonicalUrl, source.canonicalUrl);
        expect(saved.provenance!.excluded, contains(sourceTrackIdentity(b)));
      },
    );

    test(
      'stale and deleted previews conflict, never restore deleted album',
      () async {
        final original = imported([a]);
        await repo.saveAlbum(original);
        final next = SourceSyncPreview(original, baseline([a, b])).apply();
        await repo.saveAlbum(
          original.copyWith(title: 'Edited while preview open'),
        );
        await expectLater(
          repo.applySourceSync(original, next),
          throwsA(failure(MessageKey.sourceSyncConflict)),
        );
        expect(
          (await repo.loadAlbums()).singleWhere((album) => !album.isLike).title,
          'Edited while preview open',
        );
        await repo.deleteAlbum(original.id);
        await expectLater(
          repo.applySourceSync(original, next),
          throwsA(failure(MessageKey.sourceSyncConflict)),
        );
        expect(await repo.loadAlbums(), isEmpty);
      },
    );

    test('sync preserves listening progress for retained chapters', () async {
      final original = imported([a, b]);
      await repo.saveAlbum(original);
      await repo.recordPlayback(
        track: a,
        position: const Duration(seconds: 31),
        playedAt: DateTime.utc(2026),
        albumId: original.id,
        albumTitle: original.title,
      );
      await repo.applySourceSync(
        original,
        SourceSyncPreview(
          original,
          baseline([chapter(1, title: 'New'), c]),
        ).apply(),
      );
      expect((await repo.loadAlbumPosition(original.id, a)).inSeconds, 31);
      expect((await repo.albumHistory(original.id))!.canResume, isTrue);
    });

    test(
      'controller refuses failed, incomplete, stale fetch and never does startup network',
      () async {
        final original = imported([a]);
        await repo.saveAlbum(original);
        final catalog = SyncCatalog(
          SourcePreview(
            [a, b],
            source: source,
            title: 'Source book',
            isComplete: true,
          ),
        );
        final controller = LibraryController(repo, FakePicker(), null, catalog);
        addTearDown(controller.dispose);
        await controller.load();
        expect(catalog.requests, isEmpty);
        catalog.failure = const AppFailure.localized(MessageKey.networkFailed);
        await expectLater(
          controller.previewSourceSync(original),
          throwsA(failure(MessageKey.networkFailed)),
        );
        catalog.failure = null;
        catalog.next = SourcePreview([a, b], source: source);
        await expectLater(
          controller.previewSourceSync(original),
          throwsA(failure(MessageKey.sourceSyncIncomplete)),
        );
        expect(
          albumSnapshot(
            (await repo.loadAlbums()).singleWhere((album) => !album.isLike),
          ),
          albumSnapshot(original),
        );
        catalog.pending = Completer<SourcePreview>();
        final fetching = controller.previewSourceSync(original);
        await repo.deleteAlbum(original.id);
        catalog.pending!.complete(
          SourcePreview([a, b], source: source, isComplete: true),
        );
        await expectLater(
          fetching,
          throwsA(failure(MessageKey.sourceSyncConflict)),
        );
        expect((await repo.loadAlbums()).single.id, Album.likeId);
        expect(controller.syncingSource, isFalse);
      },
    );

    test('local edits keep provenance and removal tombstones', () async {
      final original = imported([a, b]);
      await repo.saveAlbum(original);
      final controller = LibraryController(repo, FakePicker());
      addTearDown(controller.dispose);
      await controller.load();
      await controller.update(original.copyWith(title: 'Local', tracks: [a]));
      final saved = (await repo.loadAlbums()).singleWhere(
        (album) => !album.isLike,
      );
      expect(saved.provenance!.source.canonicalUrl, source.canonicalUrl);
      expect(saved.provenance!.excluded, contains(sourceTrackIdentity(b)));
    });

    test(
      'creator favorites are explicit, bounded and survive account-independent reopen',
      () async {
        expect(await repo.loadFavoriteCreators(), isEmpty);
        for (var i = 1; i <= favoriteCreatorLimit; i++) {
          await repo.saveFavoriteCreator(
            FollowedCreator(id: '$i', name: 'Reader $i'),
          );
        }
        await repo.saveFavoriteCreator(
          const FollowedCreator(id: '1', name: 'Renamed'),
        );
        await expectLater(
          repo.saveFavoriteCreator(
            const FollowedCreator(id: '201', name: 'Extra'),
          ),
          throwsA(failure(MessageKey.favoriteLimit)),
        );
        expect(await repo.loadFavoriteCreators(), hasLength(200));
        expect((await repo.loadFavoriteCreators()).first.name, 'Renamed');
        await repo.removeFavoriteCreator('1');
        await repo.saveFavoriteCreator(
          const FollowedCreator(id: '201', name: 'Extra'),
        );
        expect(await repo.loadFavoriteCreators(), hasLength(200));
      },
    );
  });

  test(
    'v4 upgrades to v5 without inferred provenance or losing data; favorites persist',
    () async {
      final directory = Directory(
        'build/source-sync-migration-${DateTime.now().microsecondsSinceEpoch}',
      );
      await directory.create(recursive: true);
      final path = '${directory.path}/library.sqlite';
      try {
        var repo = await SqliteLibrary.open(databaseFactoryFfiNoIsolate, path);
        await repo.saveAlbum(
          Album(id: 'legacy', title: 'Existing', tracks: [a]),
        );
        await repo.savePosition(a.id, const Duration(seconds: 12));
        await repo.setOfflinePath(a.id, 'owned.wav');
        await repo.addBookmark(
          Bookmark(a.id, const Duration(seconds: 9), 'Keep'),
        );
        await repo.database.execute(
          'ALTER TABLE albums DROP COLUMN provenance',
        );
        await repo.database.execute('DROP TABLE favorite_creators');
        await repo.database.setVersion(4);
        await repo.close();
        repo = await SqliteLibrary.open(databaseFactoryFfiNoIsolate, path);
        expect(await repo.database.getVersion(), 5);
        expect(
          (await repo.loadAlbums())
              .singleWhere((album) => !album.isLike)
              .provenance,
          isNull,
        );
        expect(
          (await repo.loadAlbums()).singleWhere((album) => !album.isLike).title,
          'Existing',
        );
        expect((await repo.loadPosition(a.id)).inSeconds, 12);
        expect(await repo.offlinePath(a.id), 'owned.wav');
        expect((await repo.bookmarks(a.id)).single.label, 'Keep');
        expect(await repo.loadFavoriteCreators(), isEmpty);
        await repo.saveFavoriteCreator(
          FollowedCreator(
            id: '42',
            name: 'Favorite',
            avatar: CoverUri.parse('https://i0.hdslb.com/bfs/face/avatar.jpg'),
          ),
        );
        await repo.close();
        repo = await SqliteLibrary.open(databaseFactoryFfiNoIsolate, path);
        expect((await repo.loadFavoriteCreators()).single.name, 'Favorite');
        expect((await repo.loadFavoriteCreators()).single.avatar, isNotNull);
        await repo.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'discovery retains source title and full baseline for selected subset',
    () async {
      final catalog = SyncCatalog(
        SourcePreview(
          [a, b],
          title: 'Actual album',
          source: source,
          isComplete: true,
        ),
      );
      final discovery = DiscoveryController(live: catalog);
      addTearDown(discovery.dispose);
      await discovery.import('input', title: 'First chapter fallback');
      discovery.toggle(b.id, false);
      expect(discovery.previewTitle, 'Actual album');
      expect(discovery.selectedTracks, [a]);
      expect(discovery.previewProvenance!.tracks, [a, b]);
      catalog.failure = const AppFailure.localized(MessageKey.networkFailed);
      await discovery.import('failed');
      expect(discovery.previewProvenance, isNull);
      expect(discovery.previewTitle, isNull);
    },
  );
}
