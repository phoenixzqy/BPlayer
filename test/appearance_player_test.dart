import 'package:bplayer/shared/widgets/tide_navigation_rail.dart';
import 'package:bplayer/shared/widgets/tide_bottom_navigation.dart';
import 'package:bplayer/shared/widgets/media_tiles.dart';

import 'dart:async';

import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/artwork.dart';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/preferences.dart';
import 'package:bplayer/features/player/car_player_view.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/features/session/session_view.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:bplayer/shared/widgets/artwork.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fixture.dart';
import 'support/fakes.dart';
import 'support/video_fakes.dart';

class _PendingResolver extends FakeResolver {
  final pending = Completer<PlaybackSource>();
  @override
  Future<PlaybackSource> resolve(Track track) => pending.future;
}

class _StageArtwork implements ArtworkProvider {
  @override
  ImageProvider image(CoverUri cover, {required int pixels}) => ResizeImage(
    const AssetImage('assets/appearance/still-current.webp'),
    width: pixels,
  );
}

void main() {
  for (final size in [
    const Size(390, 844),
    const Size(350, 590),
    const Size(1280, 800),
  ]) {
    testWidgets('source art fills the audio stage at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final services = fixture();
      final cover = CoverUri.parse(
        'https://i0.hdslb.com/bfs/archive/stage.webp',
      );
      await services.player.start([
        Track(
          id: 'stage',
          title: 'Cover fixture',
          kind: SourceKind.demo,
          source: 'chapter-1.wav',
          cover: cover,
        ),
      ], 0);
      Widget app({bool highContrast = false}) => ArtworkScope(
        provider: _StageArtwork(),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: MediaQuery(
            data: MediaQueryData(size: size, highContrast: highContrast),
            child: Scaffold(body: PlayerView(player: services.player)),
          ),
        ),
      );
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      final stage = find.byKey(const ValueKey('immersive-source-cover'));
      expect(stage, findsOneWidget);
      await tester.runAsync(
        () => precacheImage(
          tester.widget<Image>(stage).image,
          tester.element(stage),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(stage).height, greaterThan(120));
      expect(tester.getSize(stage).width, closeTo(size.width - 28, 1));
      expect(tester.widget<Image>(stage).fit, BoxFit.contain);
      expect(
        tester.getTopLeft(find.text('Cover fixture')).dy,
        greaterThan(tester.getBottomLeft(stage).dy),
      );
      expect(find.byType(AlbumArtwork), findsNothing);
      if (size.width < 600) {
        await tester.tap(find.byKey(const ValueKey('cover-playback')));
        await tester.pumpAndSettle();
        expect(services.player.isPlaying, isFalse);
      }
      await tester.pumpWidget(app(highContrast: true));
      await tester.pumpAndSettle();
      expect(stage, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
  }
  testWidgets('car entry cancels a pending video selection', (tester) async {
    final resolver = FakeModeResolver();
    final output = FakeVideoOutput();
    final services = fixture(
      engine: FakeVideoEngine(),
      playbackResolver: resolver,
      videoOutput: output,
    );
    await services.player.start(DemoCatalog.decoderTracks, 0);
    resolver.videoPending = Completer<PlaybackSource>();
    final switching = services.player.setMediaMode(MediaMode.video);
    await tester.pumpWidget(
      BPlayerApp(services: services, initialDestination: AppDestination.player),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Enter simple car mode'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(CarPlayerView), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    resolver.videoPending!.complete(
      const PlaybackSource('fixture-video', externalAudioUri: 'fixture-audio'),
    );
    await switching;
    await tester.pumpAndSettle();
    expect(find.byType(CarPlayerView), findsOneWidget);
    expect(services.player.mediaMode, MediaMode.audio);
    expect(output.surfaces, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
  for (final playing in [true, false]) {
    testWidgets('car entry changes video to audio with playing=$playing', (
      tester,
    ) async {
      final output = FakeVideoOutput();
      final services = fixture(
        engine: FakeVideoEngine(),
        playbackResolver: FakeModeResolver(),
        videoOutput: output,
      );
      await services.player.start(DemoCatalog.decoderTracks, 0);
      await services.player.seek(const Duration(seconds: 10));
      if (!playing) await services.player.pause();
      await services.player.setMediaMode(MediaMode.video);
      await tester.pumpWidget(
        BPlayerApp(
          services: services,
          initialDestination: AppDestination.player,
        ),
      );
      await tester.pumpAndSettle();
      expect(output.surfaces, 1);
      await tester.tap(find.byTooltip('Enter simple car mode'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(CarPlayerView), findsOneWidget);
      expect(services.player.mediaMode, MediaMode.audio);
      expect(services.player.isPlaying, playing);
      expect(services.player.position.value, const Duration(seconds: 10));
      expect(output.surfaces, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
  }
  testWidgets('compact cover toggles without expanding mini player', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final services = fixture();
    await services.player.start(DemoCatalog.decoderTracks, 0);
    await tester.pumpWidget(BPlayerApp(services: services));
    await tester.pumpAndSettle();
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Pause — album cover'), findsOneWidget);
    final miniArt = find.descendant(
      of: find.byType(MiniPlayer),
      matching: find.byType(AlbumArtwork),
    );
    expect(tester.getSize(miniArt), const Size.square(56));
    expect(
      tester.getRect(miniArt).left -
          tester.getRect(find.byType(MiniPlayer)).left,
      closeTo(6, 1),
    );
    await tester.tap(find.byKey(const ValueKey('cover-playback')));
    await tester.pumpAndSettle();
    expect(services.player.isPlaying, isFalse);
    expect(find.byType(PlayerView), findsNothing);
    expect(find.bySemanticsLabel('Play — album cover'), findsOneWidget);
    await tester.tap(find.byType(MiniPlayer));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cover-playback')));
    await tester.pumpAndSettle();
    expect(services.player.isPlaying, isTrue);
    handle.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });

  testWidgets('busy cover and car controls are disabled', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final resolver = _PendingResolver();
    final services = fixture(playbackResolver: resolver);
    final opening = services.player.start(DemoCatalog.decoderTracks, 0);
    await tester.pumpWidget(
      BPlayerApp(services: services, initialDestination: AppDestination.player),
    );
    await tester.pump();
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.byType(CoverPlaybackButton)),
      matchesSemantics(
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        label: 'Play — album cover',
        hint: 'Tap the cover to play or pause',
      ),
    );
    expect(
      tester
          .widget<InkWell>(find.byKey(const ValueKey('cover-playback')))
          .onTap,
      isNull,
    );
    await tester.tap(find.byTooltip('Enter simple car mode'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(CarPlayerView), findsOneWidget);
    for (final name in ['toggle', 'rewind', 'forward', 'previous', 'next']) {
      expect(
        tester
            .widget<FilledButton>(find.byKey(ValueKey('car-$name')))
            .onPressed,
        isNull,
      );
    }
    resolver.pending.complete(const PlaybackSource('fixture-only.wav'));
    await opening;
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('car-toggle')))
          .onPressed,
      isNotNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    semantics.dispose();
    await tester.runAsync(services.close);
  });

  for (final size in [
    const Size(390, 844),
    const Size(360, 800),
    const Size(700, 900),
    const Size(1280, 800),
  ]) {
    for (final language in ['en', 'zh']) {
      testWidgets(
        'themed player and appearance settings fit $size, 200%, $language',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
            tester.platformDispatcher.clearTextScaleFactorTestValue();
          });
          final services = fixture();
          await services.settings.setLanguage(language);
          await services.settings.setBrightness(
            language == 'en' ? AppBrightness.dark : AppBrightness.light,
          );
          await services.player.start([
            Track(
              id: 'long',
              title: List.filled(8, '长篇有声书 · A long chapter title').join(' '),
              kind: SourceKind.demo,
              source: 'chapter-1.wav',
              duration: const Duration(minutes: 10),
            ),
          ], 0);
          await tester.pumpWidget(
            BPlayerApp(
              services: services,
              initialDestination: AppDestination.player,
            ),
          );
          await tester.pumpAndSettle();
          final nextChapter = find.widgetWithIcon(
            IconButton,
            Icons.skip_next_rounded,
          );
          await tester.scrollUntilVisible(
            nextChapter.hitTestable(),
            100,
            scrollable: find
                .descendant(
                  of: find.byType(PlayerView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(nextChapter.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
          final context = tester.element(find.byType(PlayerView));
          expect(
            Theme.of(context).brightness,
            language == 'en' ? Brightness.dark : Brightness.light,
          );
          await tester.scrollUntilVisible(
            find.byType(PopupMenuButton<double>).hitTestable(),
            150,
            scrollable: find
                .descendant(
                  of: find.byType(PlayerView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.tap(find.byType(PopupMenuButton<double>));
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(PopupMenuItem<double>, '1.25×'));
          await tester.pumpAndSettle();
          expect(services.player.rate, 1.25);
          await tester.pumpWidget(
            BPlayerApp(
              key: const ValueKey('settings-fixture'),
              services: services,
              initialDestination: AppDestination.settings,
            ),
          );
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.byType(DropdownButtonFormField<AppBrightness>).hitTestable(),
            180,
            scrollable: find.descendant(
              of: find.byType(SessionView),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.tap(find.byType(DropdownButtonFormField<AppBrightness>));
          await tester.pumpAndSettle();
          await tester.tap(find.text(language == 'en' ? 'Light' : '深色').last);
          await tester.pumpAndSettle();
          expect(
            services.settings.brightness,
            language == 'en' ? AppBrightness.light : AppBrightness.dark,
          );
          expect(services.player.isPlaying, isTrue);
          await tester.tap(find.byType(DropdownButtonFormField<AppBrightness>));
          await tester.pumpAndSettle();
          await tester.tap(
            find.text(language == 'en' ? 'Sunset Tide' : '暮潮').last,
          );
          await tester.pumpAndSettle();
          expect(services.settings.brightness, AppBrightness.sunsetTide);
          final colors = Theme.of(
            tester.element(find.byType(SessionView)),
          ).colorScheme;
          expect(colors.surface, const Color(0xff041439));
          expect(colors.tertiaryContainer, const Color(0xffff6249));
          expect(services.player.isPlaying, isTrue);
          final layoutField = find.byType(DropdownButtonFormField<MediaLayout>);
          await tester.scrollUntilVisible(
            layoutField.hitTestable(),
            150,
            scrollable: find.descendant(
              of: find.byType(SessionView),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.tap(layoutField);
          await tester.pumpAndSettle();
          await tester.tap(
            find.text(language == 'en' ? 'Wide-cover list' : '宽封面列表').last,
          );
          await tester.pumpAndSettle();
          expect(services.settings.mediaLayout, MediaLayout.wideList);
          expect(
            MediaLayoutScope.of(tester.element(layoutField)),
            MediaLayout.wideList,
          );
          expect(services.player.isPlaying, isTrue);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(services.close);
        },
      );
      testWidgets('car mode is transport-only at $size, 200%, $language', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final services = fixture();
        await services.settings.setLanguage(language);
        final longTitle = List.filled(
          8,
          '长篇有声书 · A long chapter title',
        ).join(' ');
        await services.player.start([
          Track(
            id: 'long',
            title: longTitle,
            kind: SourceKind.demo,
            source: 'chapter-1.wav',
            duration: const Duration(minutes: 10),
          ),
          ...DemoCatalog.decoderTracks,
        ], 0);
        await tester.pumpWidget(BPlayerApp(services: services));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.directions_car_outlined));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(CarPlayerView), findsOneWidget);
        expect(find.byType(TideBottomNavigation), findsNothing);
        expect(find.byType(TideNavigationRail), findsNothing);
        expect(find.byType(Slider), findsOneWidget);
        expect(find.byType(Scrollable), findsOneWidget);
        expect(find.text(longTitle), findsOneWidget);
        expect(services.player.isPlaying, isTrue);
        for (final name in [
          'toggle',
          'rewind',
          'forward',
          'previous',
          'next',
        ]) {
          final finder = find.byKey(ValueKey('car-$name'));
          expect(tester.getSize(finder).height, greaterThanOrEqualTo(72));
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          expect(finder.hitTestable(), findsOneWidget);
        }
        await tester.ensureVisible(find.byKey(const ValueKey('car-toggle')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('car-toggle')));
        await tester.pumpAndSettle();
        expect(services.player.isPlaying, isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(services.player.isPlaying, isTrue);
        final titleBeforeTick = tester.widget<Text>(find.text(longTitle));
        (services.player.engine as FakeEngine).positionController.add(
          const Duration(seconds: 20),
        );
        await tester.pump();
        expect(
          identical(titleBeforeTick, tester.widget<Text>(find.text(longTitle))),
          isTrue,
          reason: 'Car mode must not rebuild for progress ticks',
        );
        await tester.ensureVisible(find.byKey(const ValueKey('car-forward')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('car-forward')));
        await tester.pumpAndSettle();
        expect(
          (services.player.engine as FakeEngine).sought,
          const Duration(seconds: 35),
        );
        await tester.tap(find.byKey(const ValueKey('car-exit')));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(CarPlayerView), findsNothing);
        expect(services.player.isPlaying, isTrue);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      });
    }
  }
}
