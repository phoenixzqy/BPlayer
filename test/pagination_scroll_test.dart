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

Future<ScrollPosition> _clickPage(WidgetTester tester, String label) async {
  final scrollable = find.byType(Scrollable).first;
  await tester.scrollUntilVisible(
    find.text(label),
    600,
    scrollable: scrollable,
  );
  await tester.pumpAndSettle();
  final position = tester.state<ScrollableState>(scrollable).position;
  expect(position.pixels, greaterThan(0));
  await tester.tap(find.text(label));
  await tester.pump();
  expect(position.pixels, position.minScrollExtent);
  await tester.pumpAndSettle();
  expect(position.pixels, position.minScrollExtent);
  expect(tester.takeException(), isNull);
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
      testWidgets('$mode next page returns to top at $size', (tester) async {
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
        final position = await _clickPage(tester, 'Load next page');
        expect(
          mode == DiscoveryMode.videos
              ? catalog.searchPages
              : catalog.discoveryCollectionPages,
          [1, 2],
        );
        // Ordinary rebuilds and filtering retain the user's scroll position.
        position.jumpTo(100);
        discovery.setFilter('');
        await tester.pumpAndSettle();
        expect(position.pixels, 100);
      });
    }

    for (final surface in ['following', 'videos', 'collections']) {
      testWidgets('$surface next/previous return to top at $size', (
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
        if (surface == 'following') {
          await controller.loadFollowing();
        } else {
          await controller.openCreator(
            const FollowedCreator(id: '42', name: 'Reader'),
          );
          if (surface == 'collections') {
            await controller.setContent(CreatorContent.collections);
          }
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
        await _clickPage(tester, 'Load next page');
        expect(
          surface == 'following'
              ? controller.followingPage
              : controller.creatorPage,
          2,
        );
        await _clickPage(tester, 'Previous page');
        expect(
          surface == 'following'
              ? controller.followingPage
              : controller.creatorPage,
          1,
        );
      });
    }
  }

  testWidgets('next page resets immediately even when loading fails', (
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
    await tester.scrollUntilVisible(
      find.text('Load next page'),
      600,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(position.pixels, greaterThan(0));
    await tester.tap(find.text('Load next page'));
    await tester.pump();
    expect(discovery.busy, isTrue);
    expect(position.pixels, 0);
    catalog.pending!.complete();
    await tester.pumpAndSettle();
    expect(discovery.errorMessage, isNotNull);
    expect(discovery.results, hasLength(30));
    expect(position.pixels, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}
