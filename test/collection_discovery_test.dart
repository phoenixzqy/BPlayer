// Sanitized community collection.md response shapes reviewed 2026-09-20.
import 'dart:async';
import 'dart:io';

import 'package:bplayer/core/artwork.dart';
import 'package:bplayer/core/catalog.dart';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/discovery/discovery_view.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/library/library_view.dart';
import 'package:bplayer/shared/widgets/media_tiles.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_catalog.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_creator_catalog.dart';
import 'package:bplayer/infrastructure/bilibili/wbi_signer.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'bilibili_contract_test.dart'
    show FixtureAdapter, response, videoData, bv, navData;
import 'support/fakes.dart';

final cover = CoverUri.parse('https://i0.hdslb.com/bfs/archive/cover.jpg')!;

Map<String, Object> collectionData({int total = 21}) => {
  'items_lists': {
    'page': {'page_num': 1, 'page_size': 20, 'total': total},
    'seasons_list': [
      {
        'meta': {
          'season_id': 11,
          'mid': 42,
          'name': 'Book collection',
          'total': 4,
          'cover': '//i0.hdslb.com/bfs/archive/cover.jpg',
        },
      },
    ],
    'series_list': [
      {
        'meta': {
          'series_id': 12,
          'mid': 42,
          'name': 'Book series',
          'total': 3,
          'cover': 'http://i1.hdslb.com/bfs/archive/series.jpg',
        },
      },
    ],
  },
};

class DiscoveryFixture
    implements Catalog, CollectionCatalog, SourcePreviewCatalog {
  final pages = <int>[];
  bool fail = false;
  Completer<CollectionPage>? pending;
  @override
  Future<CollectionPage> collections(String creator, {int page = 1}) async {
    pages.add(page);
    if (fail) throw const AppFailure.localized(MessageKey.riskRejected);
    if (pending != null) return pending!.future;
    return CollectionPage(
      List.generate(
        20,
        (i) => CatalogCollection(
          id: '${(page - 1) * 20 + i}',
          creatorId: '42',
          title: '${page == 1 ? 'First' : 'Next'} $i 很长的有声读物合集',
          kind: CollectionKind.season,
          videoCount: 10,
          cover: cover,
        ),
      ),
      hasMore: page == 1,
    );
  }

  @override
  Future<SearchPage> search(String query, {int page = 1}) async => SearchPage([
    Track(
      id: 'video',
      title: query,
      kind: SourceKind.bilibili,
      source: bv,
      cover: cover,
      author: 'Popular reader',
      duration: const Duration(minutes: 62, seconds: 3),
      popularity: const SourcePopularity(
        plays: 1234567,
        favorites: 4321,
        danmaku: 321,
        comments: 45,
      ),
    ),
  ]);
  @override
  Future<List<Track>> importSource(String source) async =>
      (await search(source)).tracks;
  @override
  Future<SourcePreview> previewSource(String source) async => SourcePreview(
    await importSource(source),
    title: 'Collection title',
    cover: cover,
  );
}

class RelatedDiscoveryFixture extends DiscoveryFixture
    implements RelatedCollectionCatalog {
  final inspected = <String>[];
  int? failAt;
  @override
  Future<SearchPage> search(String query, {int page = 1}) async => SearchPage(
    List.generate(
      12,
      (i) => Track(
        id: '$i',
        title: '$query $i',
        kind: SourceKind.bilibili,
        source: 'BV${i.toString().padLeft(10, '0')}',
      ),
    ),
  );
  @override
  Future<CatalogCollection?> relatedCollection(Track video) async {
    inspected.add(video.id);
    final i = int.parse(video.id);
    if (i == failAt) throw const AppFailure.localized(MessageKey.riskRejected);
    if (i % 3 == 0) return null;
    return CatalogCollection(
      id: '${i ~/ 3}',
      creatorId: '42',
      title: 'Actual linked collection ${i ~/ 3}',
      kind: CollectionKind.season,
      videoCount: 10,
      cover: cover,
    );
  }
}

class PagedVideoFixture extends DiscoveryFixture {
  PagedVideoFixture({this.firstPageLength = 20});

  final int firstPageLength;
  final videoPages = <int>[];
  final secondPage = Completer<SearchPage>();

  @override
  Future<SearchPage> search(String query, {int page = 1}) async {
    videoPages.add(page);
    if (page == 2) return secondPage.future;
    return SearchPage(
      List.generate(
        firstPageLength,
        (index) => Track(
          id: 'video-$index',
          title: 'Video result $index',
          kind: SourceKind.demo,
          source: 'fixture-$index',
        ),
      ),
      hasMore: true,
    );
  }
}

void main() {
  test('recommended videos page independently from hot searches', () async {
    final adapter = FixtureAdapter((request) {
      if (request.uri.path.endsWith('/square')) {
        return response({
          'trending': {
            'list': [
              {'keyword': 'Music'},
              {'keyword': 'Music'},
            ],
          },
        });
      }
      final page = int.parse(request.uri.queryParameters['fresh_idx']!);
      expect(request.uri.queryParameters['fresh_idx_1h'], '$page');
      return response({
        'item': [
          {'goto': 'ad'},
          {
            'goto': 'av',
            'bvid': page == 1 ? bv : 'BV1xx411c7mE',
            'title': 'Music $page',
            'owner': {'mid': 42, 'name': 'Reader'},
            'duration': 74,
            'stat': {'view': 30, 'danmaku': 4},
          },
        ],
      });
    });
    final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
    final controller = DiscoveryController(
      live: BilibiliCatalog(api, WbiSigner(api)),
    );
    addTearDown(controller.dispose);
    await controller.activate();
    await controller.activate();
    expect(controller.keywords, isEmpty);
    expect(adapter.requests, hasLength(1));
    await controller.loadKeywords();
    expect(controller.keywords, ['Music']);
    expect(controller.results.single.duration, const Duration(seconds: 74));
    expect(controller.results.single.popularity?.plays, 30);
    expect(controller.results.single.creatorId, '42');
    expect(controller.hasMore, isTrue);
    await controller.search('', more: true);
    expect(controller.results.map((item) => item.title), [
      'Music 1',
      'Music 2',
    ]);
    expect(adapter.requests, hasLength(3));
  });
  for (final sparse in [false, true]) {
    testWidgets('scroll appends video results once, sparse: $sparse', (
      tester,
    ) async {
      tester.view.physicalSize = sparse
          ? const Size(1280, 800)
          : const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final catalog = PagedVideoFixture(firstPageLength: sparse ? 0 : 20);
      final controller = DiscoveryController(live: catalog);
      final library = LibraryController(MemoryLibrary());
      addTearDown(controller.dispose);
      addTearDown(library.dispose);
      await controller.search('book');
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DiscoveryView(
              discovery: controller,
              library: library,
              onImported: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final viewport = find.byKey(const PageStorageKey('discovery-search'));
      expect(catalog.videoPages, [1]);
      if (sparse) {
        final wheel = PointerScrollEvent(
          position: tester.getCenter(viewport),
          scrollDelta: const Offset(0, 100),
        );
        await tester.sendEventToBinding(wheel);
        await tester.sendEventToBinding(wheel);
      } else {
        await tester.scrollUntilVisible(
          find.text('Video result 19'),
          200,
          scrollable: find.descendant(
            of: viewport,
            matching: find.byType(Scrollable),
          ),
        );
      }
      await tester.pump();
      expect(catalog.videoPages, [1, 2]);
      expect(find.text('Load next page'), findsNothing);
      catalog.secondPage.complete(
        const SearchPage([
          Track(
            id: 'page-two',
            title: 'Page two video',
            kind: SourceKind.demo,
            source: 'page-two',
          ),
        ]),
      );
      await tester.pumpAndSettle();
      expect(controller.results, hasLength(sparse ? 1 : 21));
      expect(controller.results.last.title, 'Page two video');
      if (!sparse) expect(controller.results.first.title, 'Video result 0');
      expect(controller.hasMore, isFalse);
      expect(catalog.videoPages, [1, 2]);
    });
  }

  test(
    'documented ugc_season is a linked collection, absent is not fabricated',
    () async {
      final payloads = [
        {
          ...videoData,
          'ugc_season': {
            'id': 2974525,
            'mid': '1557073149',
            'title': '有声小说合集',
            'cover': cover.toString(),
            'ep_count': 18,
            'sections': [],
            'is_pay_season': false,
          },
        },
        videoData,
        {
          ...videoData,
          'ugc_season': {'id': 'bad', 'mid': 42, 'title': 'Bad'},
        },
      ];
      final adapter = FixtureAdapter((_) => response(payloads.removeAt(0)));
      final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
      final catalog = BilibiliCatalog(api, WbiSigner(api));
      const video = Track(
        id: 'video',
        title: 'Video',
        kind: SourceKind.bilibili,
        source: bv,
      );
      final linked = (await catalog.relatedCollection(video))!;
      expect(linked.title, '有声小说合集');
      expect(
        linked.source,
        'https://space.bilibili.com/1557073149/lists/2974525?type=season',
      );
      expect(linked.cover, cover);
      expect(linked.videoCount, 18);
      expect(await catalog.relatedCollection(video), isNull);
      await expectLater(
        catalog.relatedCollection(video),
        throwsA(isA<AppFailure>()),
      );
      expect(adapter.requests, hasLength(3));
      expect(
        adapter.requests.every(
          (request) =>
              request.uri.path == '/x/web-interface/view' &&
              request.uri.queryParameters['bvid'] == bv,
        ),
        isTrue,
      );
    },
  );

  test(
    'keyword tabs cache independent pagination and resolve actual collections',
    () async {
      final catalog = RelatedDiscoveryFixture();
      var now = DateTime.utc(2026);
      final controller = DiscoveryController(live: catalog, now: () => now);
      addTearDown(controller.dispose);
      await controller.search('有声小说');
      expect(catalog.inspected, isEmpty);
      await controller.selectResults(DiscoveryMode.collections);
      expect(catalog.inspected, ['0', '1', '2', '3', '4']);
      expect(controller.collectionResults, hasLength(2));
      await controller.selectResults(DiscoveryMode.videos);
      expect(controller.results, hasLength(12));
      await controller.selectResults(DiscoveryMode.collections);
      expect(catalog.inspected, hasLength(5));
      catalog.failAt = 5;
      await controller.search(controller.query, more: true);
      expect(controller.collectionResults, hasLength(2));
      expect(controller.errorMessage!.key, MessageKey.riskRejected);
      catalog.failAt = null;
      await controller.search(controller.query, more: true);
      expect(controller.collectionResults, hasLength(3));
      await controller.search(controller.query, more: true);
      expect(controller.collectionResults, hasLength(4));
      expect(controller.hasMore, isFalse);
      now = now.add(const Duration(minutes: 5));
      await controller.search(controller.query);
      expect(controller.collectionResults, hasLength(2));
      expect(catalog.inspected, hasLength(18));
      await controller.submit('other');
      expect(controller.collectionResults, isEmpty);
      expect(controller.mode, DiscoveryMode.videos);
    },
  );

  testWidgets('linked collection scope and action fit compact 200% text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = DiscoveryController(live: RelatedDiscoveryFixture());
    final library = LibraryController(MemoryLibrary());
    addTearDown(controller.dispose);
    addTearDown(library.dispose);
    await controller.search('有声小说');
    await controller.selectResults(DiscoveryMode.collections);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: DiscoveryView(
            discovery: controller,
            library: library,
            onImported: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('This is not a global playlist search.'),
      findsNothing,
    );
    await tester.scrollUntilVisible(
      find.text('Actual linked collection 0'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Actual linked collection 0'), findsOneWidget);
    expect(find.text('Find collections linked to videos'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search popularity wraps in the compact 200% text layout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = DiscoveryController(live: DiscoveryFixture());
    final library = LibraryController(MemoryLibrary());
    addTearDown(controller.dispose);
    addTearDown(library.dispose);
    await controller.search('Popular book');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: DiscoveryView(
            discovery: controller,
            library: library,
            onImported: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Popular reader'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Popular reader'), findsOneWidget);
    expect(find.text('62:03'), findsOneWidget);
    for (final metric in ['plays', 'favorites', 'danmaku', 'comments']) {
      expect(find.byTooltip(RegExp(metric)), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'production library offers album creation without local import or demo',
    (tester) async {
      final repository = MemoryLibrary();
      final library = LibraryController(repository);
      final player = PlayerController(FakeEngine(), FakeResolver(), repository);
      final downloads = DownloadController(
        repository,
        FakeResolver(),
        Directory('.scratch/library-demo-off-unused'),
      );
      addTearDown(library.dispose);
      addTearDown(player.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: LibraryView(
              library: library,
              player: player,
              downloads: downloads,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Open demo album'), findsNothing);
      expect(find.text('Try the original audio demo'), findsNothing);
      expect(find.text('Import audio or video'), findsNothing);
      expect(find.textContaining('Your library. Your pace.'), findsNothing);
      expect(find.textContaining('YOUR ALBUMS'), findsNothing);
      expect(find.text('Discover'), findsNothing);
      expect(find.text('New album'), findsOneWidget);
    },
  );

  test(
    'creator API parses both lists and uses count-based pagination',
    () async {
      final adapter = FixtureAdapter((_) => response(collectionData()));
      final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
      final catalog = BilibiliCreatorCatalog(api, WbiSigner(api));
      final first = await catalog.creatorCollections(
        'https://space.bilibili.com/42',
      );
      expect(first.collections.map((item) => item.kind), CollectionKind.values);
      expect(
        first.collections.first.source,
        'https://space.bilibili.com/42/lists/11?type=season',
      );
      expect(first.collections.first.cover, cover);
      expect(first.collections.last.cover!.uri.scheme, 'https');
      expect(first.hasMore, isTrue);
      expect(
        (await catalog.creatorCollections('42', page: 2)).hasMore,
        isFalse,
      );
      expect(adapter.requests.first.path, contains('/seasons_series_list'));
      expect(adapter.requests.first.uri.queryParameters, {
        'mid': '42',
        'page_num': '1',
        'page_size': '20',
      });
      for (final input in [
        'reader',
        '-1',
        'https://evil.invalid/42',
        'https://user@space.bilibili.com/42',
        'https://space.bilibili.com:8443/42',
      ]) {
        await expectLater(
          catalog.creatorCollections(input),
          throwsA(isA<AppFailure>()),
        );
      }
      expect(adapter.requests.length, 2);
    },
  );

  test(
    'malformed response and risk control remain explicit failures',
    () async {
      for (final adapter in [
        FixtureAdapter((_) => response({'items_lists': {}})),
        FixtureAdapter((_) => response({}, code: -352)),
      ]) {
        final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
        await expectLater(
          BilibiliCreatorCatalog(api, WbiSigner(api)).creatorCollections('42'),
          throwsA(isA<AppFailure>()),
        );
      }
    },
  );

  test('search stays video-only and imports preserve real covers', () async {
    final adapter = FixtureAdapter(
      (request) => switch (request.uri.path) {
        '/x/web-interface/nav' => response(navData, code: -101),
        '/x/web-interface/wbi/search/type' => response({
          'result': [
            {'bvid': bv, 'title': 'Book', 'pic': cover.toString()},
          ],
          'numPages': 1,
        }),
        '/x/polymer/web-space/seasons_archives_list' => response({
          'meta': {'name': 'Collection name', 'cover': cover.toString()},
          'archives': [
            {'bvid': bv, 'title': 'Book'},
          ],
        }),
        '/x/web-interface/view' => response({
          ...videoData,
          'pic': cover.toString(),
        }),
        _ => throw StateError('Unexpected endpoint'),
      },
    );
    final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
    final catalog = BilibiliCatalog(api, WbiSigner(api));
    expect((await catalog.search('book')).tracks.single.cover, cover);
    expect(adapter.requests[1].uri.queryParameters['search_type'], 'video');
    final preview = await catalog.previewSource(
      'https://space.bilibili.com/42/lists/11?type=season',
    );
    expect(preview.title, 'Collection name');
    expect(preview.cover, cover);
    expect(preview.tracks.map((track) => track.cover), [cover, cover]);
  });

  test(
    'live default, explicit demo, modes, filters and retry pagination',
    () async {
      final catalog = DiscoveryFixture();
      final controller = DiscoveryController(live: catalog);
      addTearDown(controller.dispose);
      expect(controller.useDemo, isFalse);
      expect(controller.canUseDemo, isFalse);
      controller.provider(true);
      expect(controller.useDemo, isFalse);
      await controller.search('video');
      expect(controller.results, hasLength(1));
      controller.setMode(DiscoveryMode.collections);
      expect(controller.results, isEmpty);
      await controller.search('42');
      expect(controller.collectionResults, hasLength(20));
      expect(controller.hasMore, isTrue);
      catalog.fail = true;
      await controller.search('42', more: true);
      expect(controller.errorMessage!.key, MessageKey.riskRejected);
      catalog.fail = false;
      await controller.search('42', more: true);
      expect(catalog.pages, [1, 2, 2]);
      expect(controller.collectionResults, hasLength(40));
      expect(controller.hasMore, isFalse);
      await controller.import('source');
      expect(controller.previewCover, cover);
      expect(controller.selectedTracks, hasLength(1));
      controller.setMode(DiscoveryMode.videos);
      expect(controller.previewCover, isNull);
      expect(controller.collectionResults, isEmpty);
      final demos = DiscoveryController(live: catalog, demo: catalog);
      addTearDown(demos.dispose);
      demos.provider(true);
      expect(demos.useDemo, isTrue);
    },
  );

  test(
    'disposing during metadata request does not notify dead listeners',
    () async {
      final catalog = DiscoveryFixture()..pending = Completer<CollectionPage>();
      final controller = DiscoveryController(live: catalog)
        ..setMode(DiscoveryMode.collections);
      final request = controller.search('42');
      controller.dispose();
      catalog.pending!.complete(const CollectionPage([]));
      await request;
    },
  );

  testWidgets(
    'explicit chapter selection imports a collection cover snapshot',
    (tester) async {
      final controller = DiscoveryController(live: DiscoveryFixture());
      final repository = MemoryLibrary();
      final library = LibraryController(repository);
      addTearDown(controller.dispose);
      addTearDown(library.dispose);
      await controller.import('source');
      controller.toggle('video', false);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DiscoveryView(
              discovery: controller,
              library: library,
              onImported: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'New album'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('New album'));
      await tester.tap(find.text('New album'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(repository.albums.values.single.cover, cover);
      expect(repository.albums.values.single.tracks, hasLength(1));
      expect(repository.albums.values.single.title, 'Collection title');
      await tester.pump(const Duration(seconds: 1));
    },
  );

  for (final size in [
    const Size(390, 844),
    const Size(1280, 800),
    const Size(360, 800),
    const Size(700, 900),
  ]) {
    testWidgets('collection input and lazy results fit $size at 200%', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final catalog = DiscoveryFixture();
      final controller = DiscoveryController(live: catalog)
        ..setMode(DiscoveryMode.collections);
      final library = LibraryController(MemoryLibrary());
      addTearDown(controller.dispose);
      addTearDown(library.dispose);
      await controller.search('42');
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: DiscoveryView(
              discovery: controller,
              library: library,
              onImported: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Creator UID or profile URL'), findsNothing);
      expect(find.text('DEMO'), findsNothing);
      expect(find.byType(MediaTile).evaluate().length, lessThan(20));
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('First 0 很长的有声读物合集'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final search = find.byType(TextField);
      final tabs = find.byType(SegmentedButton<DiscoveryMode>);
      final list = find.byKey(const PageStorageKey('discovery-search'));
      final searchBounds = tester.getRect(search);
      final tabBounds = tester.getRect(tabs);
      await tester.drag(list, const Offset(0, -480));
      await tester.pumpAndSettle();
      expect(tester.getRect(search), searchBounds);
      expect(tester.getRect(tabs), tabBounds);
      expect(tester.getRect(list).top, greaterThanOrEqualTo(tabBounds.bottom));
      expect(find.text('First 0 很长的有声读物合集').hitTestable(), findsNothing);
      expect(find.byType(MediaTile), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('Next 0 很长的有声读物合集'),
        270,
        scrollable: find.descendant(
          of: list,
          matching: find.byType(Scrollable),
        ),
      );
      expect(catalog.pages, [1, 2]);
      expect(controller.collectionResults, hasLength(40));
      expect(tester.getRect(search), searchBounds);
      expect(tester.getRect(tabs), tabBounds);
    });
  }
}
