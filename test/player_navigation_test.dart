import 'package:bplayer/shared/widgets/tide_navigation_rail.dart';
import 'package:bplayer/shared/widgets/media_tiles.dart';
import 'package:bplayer/shared/widgets/tide_bottom_navigation.dart';
import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/features/player/player_queue.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:bplayer/features/following/following_view.dart';
import 'package:bplayer/features/discovery/discovery_hub.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fixture.dart';
import 'support/fakes.dart';
import 'support/video_fakes.dart';
import 'support/following_fixture.dart';

void main() {
  testWidgets(
    'compact discovery preview supports audio and video without durable state',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final resolver = FakeModeResolver();
      final services = fixture(
        engine: FakeVideoEngine(),
        videoOutput: FakeVideoOutput(),
        playbackResolver: resolver,
      );
      await services.discovery.search('quiet station');
      await tester.pumpWidget(
        BPlayerApp(
          services: services,
          initialDestination: AppDestination.discover,
        ),
      );
      await tester.pumpAndSettle();
      final audio = find
          .byKey(const ValueKey('preview-audio-demo:narrated:1'))
          .first;
      await tester.scrollUntilVisible(
        audio,
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const PageStorageKey('discovery-search')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(
        find
            .byKey(const ValueKey('preview-audio-demo:narrated:1'))
            .hitTestable()
            .first,
      );
      await tester.pumpAndSettle();
      expect(services.player.previewing, isTrue);
      expect(resolver.requested.last, MediaMode.audio);

      await tester.tap(find.text('01 · The quiet station').hitTestable().first);
      await tester.pumpAndSettle();
      expect(find.text('Back to search results'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('preview-audio-demo:narrated:1')),
        findsWidgets,
      );

      final video = find
          .byKey(const ValueKey('preview-video-demo:narrated:1'))
          .hitTestable()
          .first;
      await tester.tap(video);
      await tester.pumpAndSettle();
      expect(services.player.previewing, isTrue);
      expect(services.player.mediaMode, MediaMode.video);
      expect(resolver.requested.last, MediaMode.video);
      final repository = services.repository as MemoryLibrary;
      expect(repository.progress, isEmpty);
      expect(repository.last, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    },
  );

  testWidgets('compact back restores search after preview and imported album', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final services = fixture();
    services.discovery
      ..results = List.generate(
        20,
        (index) => Track(
          id: 'search-$index',
          title: 'Search result $index',
          kind: SourceKind.demo,
          source: 'search-$index.wav',
        ),
      )
      ..searched = true;
    await tester.pumpWidget(
      BPlayerApp(
        services: services,
        initialDestination: AppDestination.discover,
      ),
    );
    await tester.pumpAndSettle();
    final result = find.text('Search result 19');
    await tester.scrollUntilVisible(
      result,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('discovery-search')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(result);
    await tester.pumpAndSettle();
    final searchScroll = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(const PageStorageKey('discovery-search')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final searchOffset = searchScroll.position.pixels;
    expect(searchOffset, greaterThan(0));

    await tester.tap(find.text('Search result 19').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.text('Back to search results'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'New album'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Imported preview',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Imported preview'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Back to search results'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Search result 19'), findsOneWidget);
    final restoredScroll = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(const PageStorageKey('discovery-search')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(restoredScroll.position.pixels, closeTo(searchOffset, 1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });

  testWidgets('compact back restores search after browsing Following', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final account = FixtureAccount();
    final catalog = FollowingFixtureCatalog();
    final following = FollowingController(
      following: catalog,
      creators: catalog,
      account: account,
    );
    final services = fixture(following: following);
    services.discovery
      ..results = List.generate(
        20,
        (index) => Track(
          id: 'following-return-$index',
          title: 'Following return $index',
          kind: SourceKind.demo,
          source: 'following-return-$index.wav',
        ),
      )
      ..searched = true;
    await following.loadFollowing();
    await tester.pumpWidget(
      BPlayerApp(
        services: services,
        initialDestination: AppDestination.discover,
      ),
    );
    await tester.pumpAndSettle();
    final searchField = find.byType(TextField);
    final searchBounds = tester.getRect(searchField);
    await tester.scrollUntilVisible(
      find.text('Following return 19'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('discovery-search')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(tester.getRect(searchField), searchBounds);
    final before = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const PageStorageKey('discovery-search')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .pixels;

    await tester.tap(find.byKey(const ValueKey('discovery-following-tab')));
    await tester.pumpAndSettle();
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);
    final filter = find.byType(TextFormField);
    final filterBounds = tester.getRect(filter);
    final followingList = find.descendant(
      of: find.byType(FollowingView),
      matching: find.byType(CustomScrollView),
    );
    await tester.drag(followingList, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.getRect(filter), filterBounds);
    expect(
      tester.getRect(followingList).top,
      greaterThanOrEqualTo(filterBounds.bottom),
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Following return 19'), findsOneWidget);
    final after = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const PageStorageKey('discovery-search')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .pixels;
    expect(after, closeTo(before, 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
    account.dispose();
  });

  testWidgets('compact search opens a public creator and restores position', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final account = FixtureAccount(signedIn: false);
    final catalog = FollowingFixtureCatalog();
    final following = FollowingController(
      following: catalog,
      creators: catalog,
      relations: catalog,
      account: account,
    );
    final services = fixture(following: following);
    services.discovery
      ..results = List.generate(
        20,
        (index) => Track(
          id: 'creator-result-$index',
          title: 'Creator result $index',
          kind: SourceKind.bilibili,
          source: 'BV1xx411c7mD',
          author: 'Reader 42',
          creatorId: '42',
        ),
      )
      ..searched = true;
    await tester.pumpWidget(
      BPlayerApp(
        services: services,
        initialDestination: AppDestination.discover,
      ),
    );
    await tester.pumpAndSettle();
    final action = find.byKey(
      const ValueKey('search-creator-creator-result-19'),
    );
    await tester.scrollUntilVisible(
      action,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('discovery-search')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    final before = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const PageStorageKey('discovery-search')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .pixels;

    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(following.selected?.id, '42');
    expect(following.videos, hasLength(30));
    expect(catalog.relationReads, isEmpty);
    expect(find.text('Reader 42'), findsWidgets);
    expect(find.byTooltip('Sign in to follow'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Creator result 19'), findsOneWidget);
    final after = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const PageStorageKey('discovery-search')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .pixels;
    expect(after, closeTo(before, 1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
    account.dispose();
  });

  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('queue return preserves the browsing tab at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final account = FixtureAccount();
      final catalog = FollowingFixtureCatalog();
      final following = FollowingController(
        following: catalog,
        creators: catalog,
        account: account,
      );
      final services = fixture(following: following);
      await following.loadFollowing();
      await services.player.start([
        const Track(
          id: 'chapter',
          title: 'Chapter',
          kind: SourceKind.local,
          source: 'chapter.wav',
        ),
      ], 0);
      await tester.pumpWidget(
        BPlayerApp(
          services: services,
          initialDestination: AppDestination.discover,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('discovery-following-tab')));
      await tester.pumpAndSettle();
      final browsingState = tester.state(find.byType(DiscoveryHub));
      if (size.width < 1040) {
        await tester.tap(find.byType(MiniPlayer));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('open-queue-toolbar')));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      if (size.width < 1040) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      expect(find.byType(FollowingView), findsOneWidget);
      expect(tester.state(find.byType(DiscoveryHub)), same(browsingState));
      expect(services.player.isPlaying, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
      account.dispose();
    });
  }
  testWidgets('resize and queue never duplicate the active video surface', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final output = FakeVideoOutput();
    final engine = FakeVideoEngine();
    final services = fixture(
      engine: engine,
      videoOutput: output,
      playbackResolver: FakeModeResolver(),
    );
    await services.player.start([
      const Track(
        id: 'video',
        title: 'Video',
        kind: SourceKind.local,
        source: 'video.mp4',
        duration: Duration(minutes: 10),
      ),
    ], 0);
    await services.player.setMediaMode(MediaMode.video);
    final opens = engine.sources.length;
    await tester.pumpWidget(
      BPlayerApp(services: services, initialDestination: AppDestination.player),
    );
    await tester.pumpAndSettle();
    for (final size in [
      const Size(1280, 800),
      const Size(700, 900),
      const Size(390, 844),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(output.surfaces, 1);
      expect(output.maxSurfaces, 1);
    }
    await tester.tap(find.byKey(const ValueKey('open-queue-toolbar')));
    await tester.pumpAndSettle();
    expect(output.surfaces, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(output.surfaces, 1);
    expect(output.maxSurfaces, 1);
    expect(engine.sources.length, opens);
    expect(services.player.isPlaying, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
  testWidgets(
    'player and complete queue retain one scroll and back stack through resize',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final services = fixture();
      final tracks = List.generate(
        500,
        (i) => Track(
          id: '$i',
          title: 'Chapter $i',
          kind: SourceKind.local,
          source: '$i.wav',
          duration: const Duration(minutes: 10),
        ),
      );
      await services.player.start(tracks, 250);
      final source = (services.player.engine as FakeEngine).opened;
      await tester.pumpWidget(
        BPlayerApp(
          services: services,
          initialDestination: AppDestination.settings,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MiniPlayer));
      await tester.pumpAndSettle();
      expect(find.byType(TideBottomNavigation), findsNothing);
      expect(find.byType(Scrollable), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('open-player-queue')).hitTestable(),
        200,
      );
      await tester.tap(find.byKey(const ValueKey('open-player-queue')));
      await tester.pumpAndSettle();
      expect(find.byType(PlayerQueue), findsOneWidget);
      expect(find.byType(PlayerView), findsNothing);
      expect(find.byType(Scrollable), findsOneWidget);
      expect(find.byKey(const ValueKey('queue-250')), findsOneWidget);
      expect(find.byType(MediaTile).evaluate().length, lessThan(20));
      for (final size in [
        const Size(1280, 800),
        const Size(700, 900),
        const Size(360, 800),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(find.byType(PlayerQueue), findsOneWidget);
        expect(find.byType(PlayerView), findsNothing);
        expect(find.byType(TideNavigationRail), findsNothing);
        expect(services.player.isPlaying, isTrue);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PlayerView), findsOneWidget);
      expect(find.byType(PlayerQueue), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(services.player.isPlaying, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(services.player.isPlaying, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Make yourself at home'), findsOneWidget);
      expect(find.byType(TideBottomNavigation), findsOneWidget);
      expect((services.player.engine as FakeEngine).opened, same(source));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    },
  );
}
