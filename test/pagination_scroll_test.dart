import 'dart:async';

import 'package:bplayer/core/catalog.dart';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/following.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/discovery/discovery_view.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:bplayer/features/following/following_view.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/following_fixture.dart';

class _Catalog extends FollowingFixtureCatalog
    implements Catalog, CollectionCatalog {
  _Catalog() : super(total: 150);
  Completer<void>? pending;
  bool fail = false;
  final searchPages = <int>[];
  final discoveryCollectionPages = <int>[];

  List<Track> tracks(int page) => List.generate(
    30,
    (i) => Track(
      id: '$page-$i',
      title: 'Chapter $page-$i',
      kind: SourceKind.bilibili,
      source: 'BV1xx411c7mD',
    ),
  );

  @override
  Future<SearchPage> search(String query, {int page = 1}) async {
    searchPages.add(page);
    await pending?.future;
    if (fail) throw const AppFailure.localized(MessageKey.providerUnavailable);
    return SearchPage(tracks(page), hasMore: true);
  }

  @override
  Future<List<Track>> importSource(String source) async => tracks(1);

  @override
  Future<CollectionPage> collections(String creator, {int page = 1}) async {
    discoveryCollectionPages.add(page);
    return creatorCollections(creator, page: page);
  }

  @override
  Future<CreatorVideoPage> creatorVideos(
    String creatorId, {
    int page = 1,
    CatalogRequest? request,
  }) async {
    videoPages.add((creatorId, page));
    return CreatorVideoPage(tracks(page), page: page, total: 90);
  }

  @override
  Future<CollectionPage> creatorCollections(
    String creatorId, {
    int page = 1,
    CatalogRequest? request,
  }) async {
    collectionPages.add((creatorId, page));
    return CollectionPage(
      List.generate(
        20,
        (i) => CatalogCollection(
          id: '$page-$i',
          creatorId: creatorId,
          title: 'Collection $page-$i',
          kind: CollectionKind.season,
          videoCount: 3,
        ),
      ),
      hasMore: true,
    );
  }
}

Future<void> _pump(WidgetTester tester, Widget child, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );
  await tester.pumpAndSettle();
}

ScrollPosition _approachEnd(WidgetTester tester) {
  final scrollable = find.descendant(
    of: find.byType(CustomScrollView),
    matching: find.byType(Scrollable),
  );
  final position = tester.state<ScrollableState>(scrollable).position;
  position.jumpTo(position.maxScrollExtent - 40);
  expect(position.pixels, greaterThan(0));
  return position;
}

void main() {
  for (final size in [
    const Size(390, 844),
    const Size(360, 800),
    const Size(700, 900),
    const Size(1280, 800),
  ]) {
    for (final mode in DiscoveryMode.values) {
      testWidgets('$mode appends a page without jumping at $size', (
        tester,
      ) async {
        final catalog = _Catalog();
        final discovery = DiscoveryController(live: catalog)..setMode(mode);
        final library = LibraryController(MemoryLibrary(), FakePicker());
        addTearDown(discovery.dispose);
        addTearDown(library.dispose);
        await discovery.search('reader');
        await _pump(
          tester,
          DiscoveryView(
            discovery: discovery,
            library: library,
            onImported: () {},
          ),
          size,
        );
        final position = _approachEnd(tester);
        final offset = position.pixels;
        await tester.pumpAndSettle();
        expect(position.pixels, offset);
        expect(
          mode == DiscoveryMode.videos
              ? catalog.searchPages
              : catalog.discoveryCollectionPages,
          [1, 2],
        );
        position.jumpTo(100);
        await tester.pumpAndSettle();
        expect(position.pixels, 100);
      });
    }

    for (final surface in ['videos', 'collections']) {
      testWidgets('creator $surface appends without jumping at $size', (
        tester,
      ) async {
        final catalog = _Catalog();
        final account = FixtureAccount();
        final controller = FollowingController(
          following: catalog,
          creators: catalog,
          account: account,
        );
        addTearDown(controller.dispose);
        addTearDown(account.dispose);
        await controller.openCreator(
          const FollowedCreator(id: '42', name: 'Reader'),
        );
        if (surface == 'collections') {
          await controller.setContent(CreatorContent.collections);
        }
        await _pump(
          tester,
          FollowingView(
            controller: controller,
            onAccount: () {},
            onVideo: (_) {},
            onCollection: (_) {},
          ),
          size,
        );
        final position = _approachEnd(tester);
        final offset = position.pixels;
        await tester.pumpAndSettle();
        expect(position.pixels, offset);
        expect(controller.creatorPage, 2);
        expect(
          surface == 'videos' ? catalog.videoPages : catalog.collectionPages,
          [('42', 1), ('42', 2)],
        );
      });
    }
  }

  testWidgets('approaching the end of Following appends the next page', (
    tester,
  ) async {
    final catalog = _Catalog();
    final account = FixtureAccount();
    final controller = FollowingController(
      following: catalog,
      creators: catalog,
      account: account,
    );
    addTearDown(account.dispose);
    addTearDown(controller.dispose);
    await controller.loadFollowing();
    await _pump(
      tester,
      FollowingView(
        controller: controller,
        onAccount: () {},
        onVideo: (_) {},
        onCollection: (_) {},
      ),
      const Size(390, 844),
    );
    final position = _approachEnd(tester);
    await tester.pumpAndSettle();
    expect(controller.followingPage, 2);
    expect(controller.followed, hasLength(100));
    expect(position.pixels, greaterThan(0));
  });

  testWidgets('failed page preserves position and requires an explicit retry', (
    tester,
  ) async {
    final catalog = _Catalog();
    final discovery = DiscoveryController(live: catalog);
    final library = LibraryController(MemoryLibrary(), FakePicker());
    addTearDown(discovery.dispose);
    addTearDown(library.dispose);
    await discovery.search('reader');
    await _pump(
      tester,
      DiscoveryView(discovery: discovery, library: library, onImported: () {}),
      const Size(390, 844),
    );
    catalog.pending = Completer<void>();
    catalog.fail = true;
    final position = _approachEnd(tester);
    final offset = position.pixels;
    await tester.pump();
    expect(discovery.busy, isTrue);
    expect(position.pixels, offset);
    catalog.pending!.complete();
    await tester.pumpAndSettle();
    expect(discovery.errorMessage, isNotNull);
    expect(discovery.results, hasLength(30));
    expect(position.pixels, offset);
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(catalog.searchPages, [1, 2]);
    catalog.fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(catalog.searchPages, [1, 2, 2]);
    expect(discovery.results, hasLength(60));
    expect(position.pixels, greaterThan(0));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}
