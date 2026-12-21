import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/features/discovery/discovery_view.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/library/like_button.dart';
import 'package:bplayer/features/library/library_view.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'like_album_test.dart' show AudioCatalog, audio, second, summary;
import 'support/app_fixture.dart';

void main() {
  testWidgets(
    'heart has a 48px target, keyboard activation and selected state',
    (tester) async {
      final services = fixture(demoLibrary: false);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await services.close();
      });
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: LikeButton(library: services.library, track: audio),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final heart = find.byType(IconButton);
      expect(tester.getSize(heart).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(heart).height, greaterThanOrEqualTo(48));
      expect(tester.widget<IconButton>(heart).isSelected, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(services.library.isLiked(audio), isTrue);
      expect(tester.widget<IconButton>(heart).isSelected, isTrue);
      expect(find.byTooltip('Unlike this audio'), findsOneWidget);
    },
  );

  testWidgets(
    'empty onboarding excludes but still shows the pinned like album',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final services = fixture(demoLibrary: false);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await services.close();
      });
      await services.library.load();
      await tester.pumpWidget(BPlayerApp(services: services));
      await tester.pumpAndSettle();
      expect(find.text('YOUR ALBUMS · 0'), findsNothing);
      expect(
        find.text(
          'Find something to listen to in Discover and add it to your library.',
        ),
        findsOneWidget,
      );
      expect(find.text('like'), findsOneWidget);
    },
  );

  for (final size in [
    const Size(390, 844),
    const Size(360, 800),
    const Size(700, 900),
    const Size(1280, 800),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('heart controls and pinning at $size scale $scale', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final services = fixture(demoLibrary: false);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await services.close();
        });
        await services.library.load();
        final album = await services.library.create(
          'A long album title / 很长的中文专辑标题',
          [audio, second],
        );
        await services.player.startAlbum(album);
        await services.player.pause();
        await tester.pumpWidget(BPlayerApp(services: services));
        await tester.pumpAndSettle();
        final albumHeart = find.byKey(const ValueKey('like-one')).first;
        await tester.ensureVisible(albumHeart);
        await tester.pumpAndSettle();
        await tester.tap(albumHeart);
        await tester.pumpAndSettle();
        expect(services.library.isLiked(audio), isTrue);
        expect(services.player.current?.id, audio.id);
        expect(services.player.albumId, album.id);
        expect(tester.takeException(), isNull);
        services.library.select(null);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(album.title),
          150,
          scrollable: find
              .descendant(
                of: find.byType(LibraryView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        final pinned = tester.getTopLeft(
          find.byKey(ValueKey(services.library.likeAlbum.id)),
        );
        final other = tester.getTopLeft(find.byKey(ValueKey(album.id)));
        if (pinned.dy == other.dy) {
          expect(pinned.dx, lessThan(other.dx));
        } else {
          expect(pinned.dy, lessThan(other.dy));
        }
        services.library.select(services.library.likeAlbum);
        await tester.pumpAndSettle();
        expect(find.byTooltip('Album options'), findsNothing);
        // Both full and mini player observe the same account-local heart state.
        final playerSurface = size.width >= 840
            ? find.byType(PlayerView)
            : find.byType(MiniPlayer);
        final heart = find.descendant(
          of: playerSurface,
          matching: find.byType(LikeButton),
        );
        await tester.ensureVisible(heart);
        await tester.pumpAndSettle();
        await tester.tap(heart);
        await tester.pumpAndSettle();
        expect(services.library.likeAlbum.tracks, isEmpty);
        expect(services.player.current?.id, audio.id);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'multipart search heart opens individual rows; merge stays available',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final services = fixture(demoLibrary: false);
      final discovery = DiscoveryController(
        live: AudioCatalog()..tracks = [audio, second],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        discovery.dispose();
        await services.close();
      });
      await services.library.load();
      await discovery.search('video');
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DiscoveryView(
              discovery: discovery,
              library: services.library,
              player: services.player,
              onImported: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final searchHeart = find.byKey(ValueKey('like-${summary.id}'));
      await tester.ensureVisible(searchHeart);
      await tester.pumpAndSettle();
      await tester.tap(searchHeart);
      await tester.pumpAndSettle();
      expect(services.library.likeAlbum.tracks, isEmpty);
      final chapterHeart = find.byKey(ValueKey('like-${second.id}'));
      await tester.ensureVisible(chapterHeart);
      await tester.pumpAndSettle();
      await tester.tap(chapterHeart);
      await tester.pumpAndSettle();
      expect(services.library.likeAlbum.tracks.single.cid, second.cid);
      expect(find.byTooltip('Merge into existing album'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('repeat search cannot silently unlike a resolved result', (
    tester,
  ) async {
    final services = fixture(demoLibrary: false);
    final discovery = DiscoveryController(live: AudioCatalog());
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      discovery.dispose();
      await services.close();
    });
    await services.library.load();
    await discovery.search('video');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DiscoveryView(
            discovery: discovery,
            library: services.library,
            player: services.player,
            onImported: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('like-${summary.id}')));
    await tester.pumpAndSettle();
    expect(services.library.isLiked(audio), isTrue);
    await discovery.search('video');
    await tester.pumpAndSettle();
    final repeated = find.byKey(ValueKey('like-${summary.id}'));
    expect(tester.widget<IconButton>(repeated).isSelected, isFalse);
    await tester.tap(repeated);
    await tester.pumpAndSettle();
    expect(services.library.isLiked(audio), isTrue);
    expect(services.library.likeAlbum.tracks, [audio]);
  });
}
