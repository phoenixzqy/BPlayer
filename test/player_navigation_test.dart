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
import 'responsive_widget_test.dart' show fixture;
import 'support/fakes.dart';
import 'support/video_fakes.dart';
import 'support/following_fixture.dart';

void main() {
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
      await tester.tap(find.widgetWithText(ChoiceChip, 'Following'));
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
      expect(find.byType(NavigationBar), findsNothing);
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
      expect(find.byType(ListTile).evaluate().length, lessThan(20));
      for (final size in [
        const Size(1280, 800),
        const Size(700, 900),
        const Size(360, 800),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(find.byType(PlayerQueue), findsOneWidget);
        expect(find.byType(PlayerView), findsNothing);
        expect(find.byType(NavigationRail), findsNothing);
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
      expect(find.byType(NavigationBar), findsOneWidget);
      expect((services.player.engine as FakeEngine).opened, same(source));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    },
  );
}
