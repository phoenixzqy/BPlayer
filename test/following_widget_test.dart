import 'dart:async';

import 'package:bplayer/core/following.dart';
import 'package:bplayer/features/discovery/discovery_hub.dart';
import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/shared/widgets/tide_bottom_navigation.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:bplayer/shared/widgets/artwork.dart';
import 'package:bplayer/shared/widgets/media_tiles.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/following_fixture.dart';

void main() {
  testWidgets(
    'Following lives inside Discover without adding a compact navigation target',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = (await tester.runAsync(
        () => createFollowingFixture(surface: 'signed-out'),
      ))!;
      final base = fixture.base.services;
      final services = AppServices(
        library: base.library,
        player: base.player,
        discovery: base.discovery,
        downloads: base.downloads,
        session: base.session,
        repository: base.repository,
        settings: base.settings,
        following: fixture.controller,
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(fixture.close);
      });
      await tester.pumpWidget(
        ArtworkScope(
          provider: fixture.base.artwork,
          child: BPlayerApp(
            services: services,
            initialDestination: AppDestination.discover,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TideBottomNavigation>(find.byType(TideBottomNavigation))
            .destinations,
        hasLength(5),
      );
      await tester.tap(find.text('Following'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Account'));
      await tester.pumpAndSettle();
      expect(find.text('Make yourself at home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final locale in ['en', 'zh']) {
    for (final size in [const Size(390, 844), const Size(1280, 800)]) {
      for (final surface in [
        'following',
        'videos',
        'playlists',
        'error',
        'signed-out',
        'empty',
      ]) {
        testWidgets(
          '$locale following $surface fits $size at 200% with original artwork',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            final fixture = (await tester.runAsync(
              () => createFollowingFixture(
                surface: surface,
                locale: locale,
                textScale: 2,
              ),
            ))!;
            addTearDown(() async {
              await tester.pumpWidget(const SizedBox.shrink());
              await tester.runAsync(fixture.close);
            });
            await tester.pumpWidget(fixture.widget);
            await tester.runAsync(() async {
              await Future<void>.delayed(const Duration(milliseconds: 30));
            });
            await tester.pumpAndSettle();
            expect(find.byType(DiscoveryHub), findsOneWidget);
            expect(tester.takeException(), isNull);
            if (surface != 'signed-out' && surface != 'empty') {
              final media = surface == 'videos' || surface == 'playlists';
              final tileType = media ? MediaTile : ListTile;
              expect(find.byType(tileType).evaluate().length, lessThan(30));
              final firstTitle = surface == 'videos'
                  ? fixture.controller.videos.first.title
                  : surface == 'playlists'
                  ? fixture.controller.collections.first.title
                  : fixture.controller.followed.first.name;
              await tester.scrollUntilVisible(
                find.widgetWithText(tileType, firstTitle),
                300,
                scrollable: find.byType(Scrollable).first,
              );
              await tester.pumpAndSettle();
              expect(find.byType(AlbumArtwork), findsWidgets);
              expect(tester.takeException(), isNull);
            }
          },
        );
      }
    }
  }

  testWidgets(
    'pagination keeps prior pages and filtering finds cached creators',
    (tester) async {
      final fixture = (await tester.runAsync(() => createFollowingFixture()))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(fixture.close);
      });
      await tester.pumpWidget(fixture.widget);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Reader 51');
      await tester.pumpAndSettle();
      expect(find.text('No cached creators match.'), findsOneWidget);

      expect(find.text('Load next page'), findsNothing);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(find.byType(CustomScrollView)),
          scrollDelta: const Offset(0, 100),
        ),
      );
      await tester.pumpAndSettle();
      expect(fixture.controller.followingPage, 2);
      expect(fixture.controller.followed, hasLength(53));
      await tester.scrollUntilVisible(
        find.text('Reader 51 · 原创有声读物'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Reader 51 · 原创有声读物'), findsOneWidget);
      fixture.account.change(false);
      await tester.pumpAndSettle();
      expect(find.text('Reader 51 · 原创有声读物'), findsNothing);
      expect(
        find.text(
          'Sign in to Bilibili under Account to browse the creators you follow.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'refresh loading keeps existing creators and prevents duplicate sync',
    (tester) async {
      final fixture = (await tester.runAsync(() => createFollowingFixture()))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(fixture.close);
      });
      await tester.pumpWidget(fixture.widget);
      await tester.pumpAndSettle();
      final waiting = Completer<FollowingPage>();
      fixture.catalog.delayedFollowing = (_) => waiting.future;
      final refreshing = fixture.controller.loadFollowing();
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(fixture.controller.followed, hasLength(50));
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is IconButton && widget.tooltip == 'Sync following',
              ),
            )
            .onPressed,
        isNull,
      );
      waiting.complete(
        FollowingPage(
          fixture.controller.followed,
          accountId: '900',
          page: 1,
          total: 53,
        ),
      );
      await refreshing;
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
    },
  );

  testWidgets(
    'a followed creator source reuses genuine chapter preview and selection',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => createFollowingFixture(surface: 'playlists'),
      ))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(fixture.close);
      });
      await tester.pumpWidget(fixture.widget);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Original playlist 1-1 · 原创合集'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Original playlist 1-1 · 原创合集'));
      await tester.pumpAndSettle();
      expect(fixture.base.services.discovery.preview, hasLength(3));
      expect(fixture.base.services.discovery.selectedTracks, hasLength(3));
      expect(find.text('View creator'), findsNothing);
      expect(
        find.textContaining('Preview playback is not added'),
        findsNothing,
      );
      final firstChapter = find.ancestor(
        of: find.text(fixture.base.services.discovery.preview.first.title),
        matching: find.byType(MediaTile),
      );
      await tester.scrollUntilVisible(
        firstChapter,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      final checkbox = find.descendant(
        of: firstChapter,
        matching: find.byType(Checkbox),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(checkbox);
      await tester.pumpAndSettle();
      await tester.tap(checkbox);
      await tester.pumpAndSettle();
      expect(fixture.base.services.discovery.selectedTracks, hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'switching modes shows actual videos or playlists, not relabeled video results',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => createFollowingFixture(surface: 'videos'),
      ))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(fixture.close);
      });
      await tester.pumpWidget(fixture.widget);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Playlists'));
      await tester.pumpAndSettle();
      expect(fixture.controller.content, CreatorContent.collections);
      expect(fixture.controller.videos, isEmpty);
      expect(fixture.controller.collections, hasLength(20));
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(fixture.controller.selected, isNull);
      expect(find.text('Find a cached creator'), findsOneWidget);
    },
  );

  for (final playlists in [false, true]) {
    testWidgets(
      'creator scroll appends ${playlists ? 'playlists' : 'videos'}',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final fixture = (await tester.runAsync(
          () => createFollowingFixture(
            surface: playlists ? 'playlists' : 'videos',
          ),
        ))!;
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(fixture.close);
        });
        await tester.pumpWidget(fixture.widget);
        await tester.pumpAndSettle();
        final relation = find.byKey(const ValueKey('unfollow-creator'));
        final star = find.byIcon(Icons.star_border).hitTestable();
        expect(tester.widget(relation), isA<IconButton>());
        expect(tester.getCenter(relation).dy, tester.getCenter(star).dy);
        expect(
          tester.getCenter(star).dx - tester.getCenter(relation).dx,
          lessThan(56),
        );
        expect(find.text('Refresh'), findsNothing);
        expect(find.text('Load next page'), findsNothing);
        expect(find.text('Previous page'), findsNothing);
        final tabs = find.widgetWithText(ChoiceChip, 'Playlists');
        final tabsBounds = tester.getRect(tabs);
        await tester.scrollUntilVisible(
          find.text(
            playlists
                ? 'Original playlist 2-1 · 原创合集'
                : 'Narrated chapter 2-1 · 原创章节',
          ),
          270,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tester.getRect(tabs), tabsBounds);
        expect(fixture.controller.creatorPage, 2);
        expect(fixture.controller.creatorHasMore, isFalse);
        expect(
          playlists
              ? fixture.controller.collections.length
              : fixture.controller.videos.length,
          playlists ? 21 : 31,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('unfollow requires confirmation and updates account relation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = (await tester.runAsync(
      () => createFollowingFixture(surface: 'videos'),
    ))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
    });
    await tester.pumpWidget(fixture.widget);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('unfollow-creator')));
    await tester.pumpAndSettle();
    expect(find.text('Unfollow this creator?'), findsOneWidget);
    expect(fixture.catalog.relationWrites, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Unfollow'));
    await tester.pumpAndSettle();

    expect(fixture.catalog.relationWrites, [
      (fixture.controller.selected!.id, false),
    ]);
    expect(find.byKey(const ValueKey('follow-creator')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
