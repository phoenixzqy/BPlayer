import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/core/artwork.dart';
import 'package:bplayer/core/catalog.dart';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:bplayer/features/settings/settings_controller.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:bplayer/shared/widgets/artwork.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../test/support/fakes.dart';
import 'native_capture.dart';

/// Explicitly selected visual fixture, never imported by a production entrypoint.
///
/// Native Flutter pixels, but synthetic catalog/player state and locally drawn
/// original artwork. Not evidence of live Bilibili image fetching or audio.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final fixture = await createArtworkFixture(
    surface:
        Platform.environment['BPLAYER_FIXTURE_SURFACE'] ??
        const String.fromEnvironment(
          'BPLAYER_FIXTURE_SURFACE',
          defaultValue: 'collections',
        ),
    locale:
        Platform.environment['BPLAYER_FIXTURE_LOCALE'] ??
        const String.fromEnvironment(
          'BPLAYER_FIXTURE_LOCALE',
          defaultValue: 'en',
        ),
    dark: const bool.fromEnvironment('BPLAYER_FIXTURE_DARK'),
  );
  if (const bool.fromEnvironment('BPLAYER_FIXTURE_LIKES')) {
    await fixture.services.library.toggleLike(fixture.services.player.current!);
  }
  runApp(NativeCapture(child: fixture.widget));
}

class ArtworkFixture {
  const ArtworkFixture(
    this.services,
    this.artwork,
    this.destination,
    this.dark,
  );
  final AppServices services;
  final ArtworkProvider artwork;
  final AppDestination destination;
  final bool dark;

  Widget get widget => ArtworkScope(
    provider: artwork,
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Banner(
        message: 'ART FIXTURE',
        location: BannerLocation.topEnd,
        color: const Color(0xff754121),
        child: BPlayerApp(
          services: services,
          initialDestination: destination,
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        ),
      ),
    ),
  );
}

Future<ArtworkFixture> createArtworkFixture({
  String surface = 'collections',
  String locale = 'en',
  bool dark = false,
}) async {
  final covers = List.generate(
    3,
    (index) => CoverUri.parse(
      'https://i0.hdslb.com/bfs/archive/bplayer-original-fixture-$index.png',
    )!,
  );
  final images = <CoverUri, Uint8List>{};
  for (var index = 0; index < covers.length; index++) {
    images[covers[index]] = await _drawOriginalCover(index);
  }
  final artwork = _FixtureArtwork(images);
  final tracks = surface == 'queue'
      ? [
          for (var index = 0; index < 58; index++)
            Track(
              id: 'queue-$index',
              title: 'Chapter ${index + 1} · The quiet station',
              kind: SourceKind.demo,
              source: 'chapter-1.wav',
              duration: const Duration(minutes: 65),
              cover: covers[index % covers.length],
            ),
        ]
      : [
          for (var index = 0; index < DemoCatalog.tracks.length; index++)
            Track(
              id: DemoCatalog.tracks[index].id,
              title: DemoCatalog.tracks[index].title,
              kind: DemoCatalog.tracks[index].kind,
              source: DemoCatalog.tracks[index].source,
              duration: DemoCatalog.tracks[index].duration,
              author: DemoCatalog.tracks[index].author,
              cover: covers[index % covers.length],
              popularity: surface == 'videos' || surface == 'related'
                  ? SourcePopularity(
                      plays: 1280000 - index * 217000,
                      favorites: 42600 - index * 7300,
                      danmaku: 8600 - index * 1200,
                      comments: 3100 - index * 500,
                    )
                  : null,
            ),
        ];
  final catalog = _FixtureCatalog(tracks, covers);
  final repository = MemoryLibrary();
  final albums = [
    Album(
      id: 'fixture-station',
      title: 'The quiet station · ART FIXTURE',
      tracks: tracks,
      cover: covers[0],
    ),
    Album(
      id: 'fixture-evening',
      title: 'Evening stories · ART FIXTURE',
      tracks: tracks.reversed.toList(),
      cover: covers[1],
    ),
    Album(
      id: 'fixture-morning',
      title: 'Morning chapters · ART FIXTURE',
      tracks: tracks,
      cover: covers[2],
    ),
  ];
  for (final album in albums) {
    await repository.saveAlbum(album);
  }
  final current = surface == 'queue' ? tracks[29] : tracks.first;
  await repository.saveLastTrack(current.id);
  await repository.savePosition(
    current.id,
    surface == 'queue'
        ? const Duration(minutes: 48)
        : const Duration(seconds: 8),
  );
  final library = LibraryController(repository, FakePicker());
  await library.load();
  if (surface == 'album') library.select(albums.first);
  final resolver = FakeResolver();
  final player = PlayerController(FakeEngine(), resolver, repository);
  if (surface != 'branding') await player.restore(albums);
  if (surface == 'queue') {
    await player.startAlbum(albums.first, at: 29);
    await player.toggle();
  }
  final discovery = DiscoveryController(live: catalog);
  if (surface == 'collections') {
    discovery.setMode(DiscoveryMode.collections);
    await discovery.search('42');
  } else if (surface == 'videos' || surface == 'related') {
    await discovery.search('original narration');
    if (surface == 'related') {
      await discovery.selectResults(DiscoveryMode.collections);
    }
  } else if (surface == 'import') {
    await discovery.import(catalog.items.first.source);
  }
  final settings = SettingsController();
  await settings.setLanguage(locale);
  final http = Dio();
  http.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        handler.reject(
          DioException(
            requestOptions: options,
            type: DioExceptionType.cancel,
            message: 'Visual fixture has no network',
          ),
        );
      },
    ),
  );
  final services = AppServices(
    library: library,
    player: player,
    discovery: discovery,
    downloads: DownloadController(
      repository,
      resolver,
      Directory('.scratch/artwork-fixture-unused'),
    ),
    session: SessionController(
      BilibiliSession(BilibiliApi(http), MemoryVault()),
    ),
    repository: repository,
    settings: settings,
    http: http,
  );
  final destination = switch (surface) {
    'collections' ||
    'videos' ||
    'related' ||
    'import' => AppDestination.discover,
    'player' => AppDestination.player,
    'queue' => AppDestination.queue,
    'branding' => AppDestination.settings,
    _ => AppDestination.library,
  };
  return ArtworkFixture(services, artwork, destination, dark);
}

class _FixtureCatalog
    implements
        Catalog,
        CollectionCatalog,
        RelatedCollectionCatalog,
        SourcePreviewCatalog {
  _FixtureCatalog(this.tracks, List<CoverUri> covers)
    : items = [
        CatalogCollection(
          id: '11',
          creatorId: '42',
          title: 'The quiet station · ART FIXTURE',
          kind: CollectionKind.season,
          videoCount: 3,
          cover: covers[0],
        ),
        CatalogCollection(
          id: '12',
          creatorId: '42',
          title: 'Evening stories · ART FIXTURE',
          kind: CollectionKind.series,
          videoCount: 3,
          cover: covers[1],
        ),
        CatalogCollection(
          id: '13',
          creatorId: '42',
          title: 'Morning chapters · ART FIXTURE',
          kind: CollectionKind.season,
          videoCount: 3,
          cover: covers[2],
        ),
      ];
  final List<Track> tracks;
  final List<CatalogCollection> items;
  @override
  Future<SearchPage> search(String query, {int page = 1}) async =>
      SearchPage(page == 1 ? tracks : []);
  @override
  Future<CollectionPage> collections(String creator, {int page = 1}) async =>
      CollectionPage(page == 1 ? items : []);
  @override
  Future<CatalogCollection?> relatedCollection(Track video) async =>
      items[tracks.indexWhere((track) => track.id == video.id) % items.length];
  @override
  Future<List<Track>> importSource(String source) async => tracks;
  @override
  Future<SourcePreview> previewSource(String source) async {
    final collection = items.where((item) => item.source == source).firstOrNull;
    return SourcePreview(
      tracks,
      title: collection?.title ?? 'Original narration · ART FIXTURE',
      cover: collection?.cover ?? tracks.first.cover,
    );
  }
}

class _FixtureArtwork implements ArtworkProvider {
  const _FixtureArtwork(this.images);
  final Map<CoverUri, Uint8List> images;
  @override
  ImageProvider image(CoverUri cover, {required int pixels}) =>
      ResizeImage.resizeIfNeeded(pixels, pixels, MemoryImage(images[cover]!));
}

Future<Uint8List> _drawOriginalCover(int variant) async {
  const size = 512.0;
  const backgrounds = [Color(0xff254e49), Color(0xff514268), Color(0xff936444)];
  const accents = [Color(0xffc6dcca), Color(0xffe2ccea), Color(0xfff4ddb5)];
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, size, size),
    Paint()..color = backgrounds[variant],
  );
  canvas.drawCircle(
    Offset(370 - variant * 45, 135 + variant * 24),
    125,
    Paint()..color = accents[variant].withValues(alpha: .32),
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(70, 75, 215, 300),
      const Radius.circular(16),
    ),
    Paint()..color = accents[variant],
  );
  canvas.drawLine(
    const Offset(100, 75),
    const Offset(100, 375),
    Paint()
      ..color = backgrounds[variant].withValues(alpha: .3)
      ..strokeWidth = 7,
  );
  for (var line = 0; line < 4; line++) {
    canvas.drawLine(
      Offset(125, 132 + line * 29),
      Offset(245 - line * 15, 132 + line * 29),
      Paint()
        ..color = backgrounds[variant]
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round,
    );
  }
  for (var bar = 0; bar < 13; bar++) {
    final height = 20.0 + ((bar * 17 + variant * 13) % 53);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(72 + bar * 29, 435 - height / 2, 12, height),
        const Radius.circular(6),
      ),
      Paint()..color = accents[variant],
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.toInt(), size.toInt());
  try {
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  } finally {
    image.dispose();
    picture.dispose();
  }
}
