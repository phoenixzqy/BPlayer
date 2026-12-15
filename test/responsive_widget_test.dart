import 'package:bplayer/shared/widgets/tide_navigation_rail.dart';
import 'package:bplayer/shared/widgets/tide_bottom_navigation.dart';
import 'package:bplayer/shared/widgets/tide_surface.dart';

import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/backup/backup_view.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/downloads/download_view.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:bplayer/features/following/following_view.dart';
import 'package:bplayer/features/library/library_view.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:bplayer/shared/widgets/media_tiles.dart';
import 'package:bplayer/shared/widgets/brand_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fixture.dart';
import 'support/fakes.dart';
import 'support/following_fixture.dart';
import 'support/backup_fixture.dart';

class _PendingResolver extends FakeResolver {
  final pending = Completer<PlaybackSource>();
  @override
  Future<PlaybackSource> resolve(Track track) => pending.future;
}

class _FailingResolver extends FakeResolver {
  @override
  Future<PlaybackSource> resolve(Track track) =>
      Future.error(const AppFailure('Fixture failure'));
}

void main() {
  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('restore warning opens Settings and backup at ${size.width}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final backup = backupFixture(startupRestoreFailed: true);
      final services = fixture(backup: backup);
      await tester.pumpWidget(BPlayerApp(services: services));
      await tester.pumpAndSettle();
      final action = find.descendant(
        of: find.byType(SnackBar),
        matching: find.text('Settings'),
      );
      await tester.tap(action);
      await tester.pumpAndSettle();
      final entry = find.widgetWithText(ListTile, 'Backup and restore');
      expect(entry, findsOneWidget);
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.byType(BackupView), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
  }

  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('download notification opens Offline at ${size.width}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final services = fixture(playbackResolver: _FailingResolver());
      await tester.pumpWidget(BPlayerApp(services: services));
      await tester.pumpAndSettle();
      final saving = services.downloads.save(
        const Track(
          id: 'notification-download',
          title: 'Notification download',
          kind: SourceKind.demo,
          source: 'pending-download.wav',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Download started'), findsOneWidget);
      final action = find.descendant(
        of: find.byType(SnackBar),
        matching: find.text('View offline'),
      );
      await tester.tap(action);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(DownloadView), findsOneWidget);
      await saving;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
  }

  testWidgets('download notification dismisses after five seconds', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final services = fixture(playbackResolver: _FailingResolver());
    await tester.pumpWidget(BPlayerApp(services: services));
    await tester.pumpAndSettle();
    final saving = services.downloads.save(
      const Track(
        id: 'notification-timeout',
        title: 'Notification timeout',
        kind: SourceKind.demo,
        source: 'pending-download.wav',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Download started'), findsOneWidget);
    final notification = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(notification.duration, const Duration(seconds: 5));
    expect(notification.persist, isFalse);

    await tester.pump(const Duration(milliseconds: 4900));
    expect(find.text('Download started'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Download started'), findsNothing);

    await saving;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });

  testWidgets('Library bulk mode queues only selected chapters', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final services = fixture(playbackResolver: _FailingResolver());
    final tracks = List.generate(
      136,
      (index) => Track(
        id: 'bulk-$index',
        title: 'Bulk chapter ${index + 1}',
        kind: SourceKind.demo,
        source: '$index.wav',
      ),
    );
    await services.library.create('Bulk album', tracks);
    await tester.pumpWidget(BPlayerApp(services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bulk album'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bulk operations'));
    await tester.pumpAndSettle();
    expect(find.text('Download album'), findsNothing);
    await tester.tap(find.byType(Checkbox).at(0));
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pump();
    expect(find.text('2 selected chapters'), findsOneWidget);
    await tester.tap(find.byTooltip('Actions for selected chapters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download selected'));
    await tester.pumpAndSettle();
    expect(services.downloads.items.keys, {'bulk-0', 'bulk-1'});
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });

  testWidgets(
    'named navigation preserves selection and playback across resize',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final services = fixture();
      await services.player.start(DemoCatalog.decoderTracks, 0);
      await tester.pumpWidget(BPlayerApp(services: services));
      await tester.pumpAndSettle();
      final bar = tester.widget<TideBottomNavigation>(
        find.byType(TideBottomNavigation),
      );
      expect(bar.selectedIndex, 0);
      expect(bar.destinations.map((destination) => destination.label), [
        'Library',
        'Discover',
        'Offline',
        'History',
        'Settings',
      ]);
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      final rail = tester.widget<TideNavigationRail>(
        find.byType(TideNavigationRail),
      );
      expect(rail.selectedIndex, 4);
      expect(rail.destinations.map((d) => (d.label as Text).data), [
        'Library',
        'Discover',
        'Offline',
        'History',
        'Settings',
      ]);
      expect(find.text('Make yourself at home'), findsOneWidget);
      expect(services.player.isPlaying, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    },
  );

  testWidgets('compact pages fill the body without a frame', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final services = fixture(demoLibrary: false);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    await tester.pumpWidget(BPlayerApp(services: services));
    await tester.pumpAndSettle();

    final body = find.byKey(const ValueKey('main-content'));
    final pageFrame = find
        .descendant(of: body, matching: find.byType(TidePanel))
        .first;
    final footer = find.byType(TideBottomNavigation);
    for (final name in [
      'Library',
      'Discover',
      'Offline',
      'History',
      'Settings',
    ]) {
      final label = find.descendant(of: footer, matching: find.text(name));
      final tile = find
          .ancestor(of: label, matching: find.byType(Material))
          .first;
      final icon = find.descendant(of: tile, matching: find.byType(Icon));
      final tileRect = tester.getRect(tile);
      await tester.tapAt(tileRect.bottomRight - const Offset(8, 8));
      await tester.pumpAndSettle();

      final colors = Theme.of(tester.element(tile)).colorScheme;
      expect(tester.widget<Material>(tile).color, colors.secondaryContainer);
      expect(tileRect.contains(tester.getRect(icon).center), isTrue);
      expect(tileRect.contains(tester.getRect(label).center), isTrue);
      expect(tileRect.height, greaterThanOrEqualTo(48));
      expect(tileRect.width, greaterThanOrEqualTo(48));
      expect(tileRect.top - tester.getTopLeft(footer).dy, 6);
      expect(
        tester
            .getSemantics(label)
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      expect(tester.widget<TidePanel>(pageFrame).framed, isFalse);
      expect(tester.getSize(body).width, 360);
      expect(tester.takeException(), isNull);
    }

    tester.view.physicalSize = const Size(700, 900);
    await tester.pumpAndSettle();
    expect(tester.widget<TidePanel>(pageFrame).framed, isTrue);
    expect(footer, findsNothing);
    expect(
      tester
          .widget<TideNavigationRail>(find.byType(TideNavigationRail))
          .selectedIndex,
      4,
    );
  });

  testWidgets('following keeps bounded rows when resizing at 200% text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final account = FixtureAccount();
    final catalog = FollowingFixtureCatalog();
    final following = FollowingController(
      following: catalog,
      creators: catalog,
      account: account,
    );
    final services = fixture(following: following);
    await following.loadFollowing();
    tester.view.physicalSize = const Size(3440, 1440);
    await tester.pumpWidget(
      BPlayerApp(
        services: services,
        initialDestination: AppDestination.discover,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Following'));
    await tester.pumpAndSettle();
    for (final size in [
      const Size(3440, 1440),
      const Size(390, 844),
      const Size(1280, 800),
      const Size(700, 900),
      const Size(390, 844),
      const Size(360, 800),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      final scrollable = find
          .descendant(
            of: find.byType(FollowingView),
            matching: find.byType(Scrollable),
          )
          .first;
      tester.state<ScrollableState>(scrollable).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Reader 1 · 原创有声读物'),
        120,
        scrollable: scrollable,
      );
      expect(find.text('Reader 1 · 原创有声读物'), findsOneWidget);
      expect(
        tester.getSize(find.byType(FollowingView)).width,
        lessThanOrEqualTo(1000),
      );
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
    account.dispose();
  });
  testWidgets('ultrawide shell centers its bounded workspace', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final services = fixture();
    for (final width in [1920.0, 3440.0]) {
      tester.view.physicalSize = Size(width, 1440);
      await tester.pumpWidget(BPlayerApp(services: services));
      await tester.pumpAndSettle();
      final shell = tester.getRect(find.byType(Scaffold).first);
      expect(shell.width, lessThanOrEqualTo(1500));
      expect(shell.center.dx, closeTo(width / 2, 0.1));
      expect(
        tester.getSize(find.byType(LibraryView)).width,
        lessThanOrEqualTo(1000),
      );
      final rail = tester.getRect(find.byType(TideNavigationRail));
      final player = tester.getRect(find.byType(PlayerView));
      expect(rail.left, greaterThanOrEqualTo(shell.left));
      expect(player.right, lessThanOrEqualTo(shell.right));
      expect(player.width, greaterThanOrEqualTo(440));
      expect(player.width, lessThanOrEqualTo(640));
      expect(player.left - rail.right, 12);
      expect(tester.getRect(find.byType(LibraryView)).left - player.right, 12);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
  testWidgets(
    'interrupted seek gestures cannot pin progress after playback transitions',
    (tester) async {
      final services = fixture();
      await services.library.create('Seek album', DemoCatalog.decoderTracks);
      await services.player.startAlbum(services.library.selected!);
      await tester.pumpWidget(
        BPlayerApp(
          services: services,
          initialDestination: AppDestination.player,
        ),
      );
      await tester.pumpAndSettle();
      for (final changeChapter in [true, false]) {
        tester.widget<Slider>(find.byType(Slider)).onChanged!(18000);
        await tester.pump();
        expect(tester.widget<Slider>(find.byType(Slider)).value, 18000);
        if (changeChapter) {
          await services.player.selectChapter(1);
        } else {
          await services.player.toggle();
          await services.player.toggle();
        }
        (services.player.engine as FakeEngine).positionController.add(
          const Duration(seconds: 5),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<Slider>(find.byType(Slider)).value, 5000);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    },
  );
  testWidgets(
    'album and player transport stay disabled while resolving audio',
    (tester) async {
      final resolver = _PendingResolver();
      final services = fixture(playbackResolver: resolver);
      await services.library.create('Pending album', DemoCatalog.decoderTracks);
      await tester.pumpWidget(BPlayerApp(services: services));
      await tester.pumpAndSettle();
      final opening = services.player.startAlbum(services.library.selected!);
      await tester.pump();
      expect(services.player.loading, isTrue);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Play album'),
            )
            .onPressed,
        isNull,
      );
      final chapterTiles = find.byType(MediaTile);
      expect(chapterTiles, findsWidgets);
      expect(
        tester
            .widgetList<MediaTile>(chapterTiles)
            .every((tile) => tile.onOpen == null),
        isTrue,
      );
      await tester.pumpWidget(
        BPlayerApp(
          key: const ValueKey('pending-player'),
          services: services,
          initialDestination: AppDestination.player,
        ),
      );
      await tester.pump();
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
      resolver.pending.complete(const PlaybackSource('fixture-only.wav'));
      await opening;
      await tester.pumpAndSettle();
      expect(services.player.loading, isFalse);
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNotNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    },
  );
  testWidgets(
    'paused authorized transfers expose accessible Resume and Remove controls',
    (tester) async {
      final services = fixture();
      services.downloads.items['paused'] = DownloadItem(
        DemoCatalog.decoderTracks.first,
        DownloadState.paused,
        bytes: 1024,
        total: 8192,
        resumable: true,
      );
      await tester.pumpWidget(
        BPlayerApp(
          services: services,
          initialDestination: AppDestination.offline,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other downloads'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Resume download'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.downloading_outlined),
            )
            .onPressed,
        isNotNull,
      );
      expect(find.byTooltip('Remove download'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    },
  );
  testWidgets('capture destinations select real app surfaces without network', (
    tester,
  ) async {
    for (final destination in AppDestination.values) {
      final services = fixture();
      await tester.pumpWidget(
        BPlayerApp(
          services: services,
          initialDestination: destination,
          themeMode: ThemeMode.dark,
        ),
      );
      await tester.pumpAndSettle();
      final heading = switch (destination) {
        AppDestination.library => 'New album',
        AppDestination.discover => 'Search or paste a source',
        AppDestination.offline => 'Storage',
        AppDestination.settings => 'Make yourself at home',
        AppDestination.history => 'Listening history',
        AppDestination.player => 'Now playing',
        AppDestination.queue => 'Play queue',
      };
      expect(find.text(heading), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    }
  });
  testWidgets('desktop header centers branding and actions on the same line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final services = fixture();
    await tester.pumpWidget(BPlayerApp(services: services));
    await tester.pumpAndSettle();
    final panel = tester.getRect(
      find.byKey(const ValueKey('desktop-header-panel')),
    );
    final brand = tester.getCenter(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(BrandMark),
      ),
    );
    final action = tester.getCenter(
      find.byKey(const ValueKey('open-queue-toolbar')),
    );
    expect(brand.dy, closeTo(panel.center.dy, .5));
    expect(action.dy, closeTo(panel.center.dy, .5));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
  testWidgets('a 500-chapter album builds only visible rows', (tester) async {
    final services = fixture();
    await services.library.create(
      'Large album',
      List.generate(
        500,
        (i) => Track(
          id: 'demo:large:$i',
          title: 'Chapter $i',
          kind: SourceKind.demo,
          source: 'chapter-1.wav',
          duration: const Duration(seconds: 30),
        ),
      ),
    );
    await tester.pumpWidget(BPlayerApp(services: services));
    await tester.pumpAndSettle();
    expect(find.byType(MediaTile).evaluate().length, lessThan(30));
    expect(find.text('Chapter 499'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
  for (final size in [
    const Size(390, 844),
    const Size(360, 800),
    const Size(700, 900),
    const Size(1280, 800),
    const Size(3440, 1440),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'library, album, player and navigation fit $size at $scale text',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
            tester.platformDispatcher.clearTextScaleFactorTestValue();
          });
          final services = fixture();
          await tester.pumpWidget(BPlayerApp(services: services));
          await tester.pumpAndSettle();
          final brand = find.descendant(
            of: find.byType(AppBar),
            matching: find.byType(BrandMark),
          );
          expect(brand, findsOneWidget);
          expect(tester.widget<BrandMark>(brand).variant, BrandVariant.symbol);
          final appBar = tester.getRect(find.byType(AppBar));
          final leftInset = tester.getRect(brand).left - appBar.left;
          final trailing = size.width >= 1040
              ? find.text('LISTEN, SIMPLY')
              : find.byTooltip('Enter simple car mode');
          expect(
            appBar.right - tester.getRect(trailing).right,
            closeTo(leftInset, 1),
          );
          expect(
            find.byType(
              size.width < 600 ? TideBottomNavigation : TideNavigationRail,
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await services.library.create(
            '我的有声书 · A very long English audiobook title',
            DemoCatalog.decoderTracks,
          );
          await tester.pumpAndSettle();
          expect(find.text('Play album'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await services.player.start(DemoCatalog.decoderTracks, 0);
          await tester.pumpAndSettle();
          if (size.width < 1040) {
            await tester.tap(find.byType(MiniPlayer));
            await tester.pumpAndSettle();
          }
          await tester.scrollUntilVisible(
            find.byTooltip('Next chapter'),
            150,
            scrollable: find
                .descendant(
                  of: find.byType(PlayerView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(find.byTooltip('Next chapter'), findsOneWidget);
          expect(tester.takeException(), isNull);
          if (size.width < 1040) {
            expect(find.byType(TideBottomNavigation), findsNothing);
            expect(find.byType(TideNavigationRail), findsNothing);
            await tester.tap(find.byTooltip('Close player'));
            await tester.pumpAndSettle();
          }
          await tester.tap(find.text('Discover').last);
          await tester.pumpAndSettle();
          expect(find.text('Bilibili live'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Offline').last);
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text('Ready for offline listening'),
            150,
            scrollable: find
                .descendant(
                  of: find.byType(DownloadView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(find.text('Ready for offline listening'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Settings').last);
          await tester.pumpAndSettle();
          expect(find.text('Make yourself at home'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(services.close);
        },
      );
    }
  }
}
