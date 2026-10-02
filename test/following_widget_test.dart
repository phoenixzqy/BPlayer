import 'dart:async';

import 'package:bplayer/core/following.dart';
import 'package:bplayer/features/discovery/discovery_hub.dart';
import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:bplayer/shared/widgets/artwork.dart';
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
        tester.widget<NavigationBar>(find.byType(NavigationBar)).destinations,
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
              expect(find.byType(ListTile).evaluate().length, lessThan(30));
              final firstTitle = surface == 'videos'
                  ? fixture.controller.videos.first.title
                  : surface == 'playlists'
                  ? fixture.controller.collections.first.title
                  : fixture.controller.followed.first.name;
              await tester.scrollUntilVisible(
                find.widgetWithText(ListTile, firstTitle),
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
    'filter and page controls are usable and only keep the loaded page',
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
      expect(
        find.text('No names on this page match. Try another filter or page.'),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.text('Load next page'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Load next page'));
      await tester.pumpAndSettle();
      expect(fixture.controller.followingPage, 2);
      expect(fixture.controller.followed, hasLength(3));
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
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Sync following'),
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
      final firstChapter = find.ancestor(
        of: find.text(fixture.base.services.discovery.preview.first.title),
        matching: find.byType(ListTile),
      );
      await tester.scrollUntilVisible(
        firstChapter,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(
        find.descendant(of: firstChapter, matching: find.byType(Checkbox)),
      );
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
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(fixture.controller.selected, isNull);
      expect(find.text('Filter this page by creator name'), findsOneWidget);
    },
  );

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
