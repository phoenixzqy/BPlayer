import 'dart:io';
import 'package:bplayer/core/album_source.dart';
import 'package:bplayer/core/catalog.dart';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/following.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/discovery/discovery_view.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:bplayer/features/following/following_view.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/library/library_view.dart';
import 'package:bplayer/features/library/source_sync_dialog.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:bplayer/shared/widgets/artwork.dart';
import 'package:flutter/material.dart';
import '../test/support/fakes.dart';
import '../test/support/following_fixture.dart';
import 'artwork_fixture.dart';
import 'native_capture.dart';

/// Native, deterministic feature evidence. No account, network or user database.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final locale = Platform.environment['BPLAYER_FIXTURE_LOCALE'] ?? 'en';
  final surface =
      Platform.environment['BPLAYER_FIXTURE_SURFACE'] ??
      const String.fromEnvironment(
        'BPLAYER_FIXTURE_SURFACE',
        defaultValue: 'sync',
      );
  if (!{'sync', 'favorites', 'import'}.contains(surface)) {
    throw ArgumentError.value(surface, 'BPLAYER_FIXTURE_SURFACE');
  }
  final base = await createArtworkFixture(surface: 'library', locale: locale);
  final artworkAlbums = base.services.library.albums
      .where((album) => !album.isLike)
      .toList();
  final source = AlbumSourceIdentity(
    kind: AlbumSourceKind.season,
    id: '12',
    creatorId: '42',
  );
  Track track(int cid, String title) => Track(
    id: 'bilibili:BV1234567890:$cid',
    source: 'BV1234567890',
    title: title,
    kind: SourceKind.bilibili,
    cid: cid,
    author: 'Synthetic narrator · 示例朗读者',
    duration: const Duration(minutes: 12),
    cover: artworkAlbums[cid % 3].cover,
  );
  final first = track(1, 'Opening chapter · 开篇');
  final missing = track(2, 'A chapter missing upstream · 来源中已缺失的章节');
  final last = track(3, 'The final chapter · 最后的章节');
  final album = Album(
    id: 'source-fixture',
    title: 'My local audiobook · 我的专辑',
    tracks: [first, missing, last],
    cover: first.cover,
    provenance: AlbumProvenance(
      source: source,
      title: 'Original source book',
      tracks: [first, missing, last],
      cover: first.cover,
    ),
  );
  final snapshot = SourcePreview(
    [last, track(1, 'Updated opening · 更新的开篇'), track(4, 'New chapter · 新章节')],
    title: 'Updated source book · 更新的来源专辑',
    cover: last.cover,
    source: source,
    isComplete: true,
  );
  final repo = _Repository();
  await repo.saveAlbum(album);
  final catalog = _Catalog(snapshot);
  final library = LibraryController(repo, FakePicker(), null, catalog);
  await library.load();
  library.select(album);
  final discovery = DiscoveryController(live: catalog);
  if (surface == 'import') await discovery.import(source.canonicalUrl);
  final account = FixtureAccount();
  final creatorCatalog = FollowingFixtureCatalog(
    covers: artworkAlbums.map((a) => a.cover!).toList(),
  );
  final following = FollowingController(
    following: creatorCatalog,
    creators: creatorCatalog,
    account: account,
    favorites: repo,
  );
  await following.loadFollowing();
  await following.toggleFavorite(following.followed.first);
  await following.toggleFavorite(following.followed[2]);
  await following.loadFollowing(page: 2);
  await following.toggleFavorite(following.followed.first);
  await following.showFavorites(true);
  var opened = false;
  runApp(
    NativeCapture(
      child: ArtworkScope(
        provider: base.artwork,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: Locale(locale),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xff386854),
            ),
          ),
          home: Builder(
            builder: (context) {
              if (surface == 'sync' && !opened) {
                opened = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (context.mounted) {
                    previewAlbumSource(
                      context,
                      library,
                      SourceSyncPreview(album, snapshot.provenance!),
                    );
                  }
                });
              }
              return Scaffold(
                appBar: AppBar(
                  title: const Text(
                    'LOCAL SOURCE FIXTURE · SYNTHETIC',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                body: surface == 'favorites'
                    ? FollowingView(
                        controller: following,
                        onAccount: () {},
                        onVideo: (_) {},
                        onCollection: (_) {},
                      )
                    : surface == 'import'
                    ? DiscoveryView(
                        discovery: discovery,
                        library: library,
                        onImported: () {},
                      )
                    : LibraryView(
                        library: library,
                        player: base.services.player,
                        downloads: base.services.downloads,
                        onDiscover: () {},
                      ),
              );
            },
          ),
        ),
      ),
    ),
  );
}

class _Catalog implements Catalog, SourcePreviewCatalog {
  const _Catalog(this.snapshot);
  final SourcePreview snapshot;
  @override
  Future<SourcePreview> previewSource(String source) async => snapshot;
  @override
  Future<List<Track>> importSource(String source) async => snapshot.tracks;
  @override
  Future<SearchPage> search(String query, {int page = 1}) async =>
      SearchPage(snapshot.tracks);
}

class _Repository extends MemoryLibrary
    implements SourceSyncRepository, FavoriteCreatorRepository {
  final favorites = <String, FollowedCreator>{};
  @override
  Future<void> applySourceSync(Album expected, Album replacement) async {
    if (albums[expected.id] == null ||
        albumSnapshot(albums[expected.id]!) != albumSnapshot(expected)) {
      throw const AppFailure.localized(MessageKey.sourceSyncConflict);
    }
    await saveAlbum(replacement);
  }

  @override
  Future<List<FollowedCreator>> loadFavoriteCreators() async =>
      favorites.values.toList();
  @override
  Future<void> saveFavoriteCreator(FollowedCreator creator) async {
    favorites[creator.id] = creator;
  }

  @override
  Future<void> removeFavoriteCreator(String id) async {
    favorites.remove(id);
  }
}
