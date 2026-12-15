import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/app/player_theme.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/features/player/video_panel.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/video_fakes.dart';

const videoTrack = Track(
  id: 'video',
  title:
      '原创视频 · A deliberately long original chapter title for accessible video playback',
  kind: SourceKind.local,
  source: 'original-fixture.mp4',
  duration: Duration(minutes: 2),
);

Widget videoApp(
  PlayerController player, {
  String language = 'en',
  ThemeData? theme,
}) => MaterialApp(
  theme: theme,
  locale: Locale(language),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: PlayerView(player: player)),
);

void main() {
  testWidgets('phone media expands above bottom-aligned playback actions', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final player = PlayerController(
      FakeVideoEngine(),
      FakeModeResolver(),
      MemoryLibrary(),
      videoOutput: FakeVideoOutput(),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(player.shutdown);
      player.dispose();
    });
    await player.start([videoTrack], 0);
    for (final mode in MediaMode.values) {
      await player.setMediaMode(mode);
      double? previousHeight;
      for (final height in [480.0, 680.0, 844.0, 1000.0]) {
        tester.view.physicalSize = Size(390, height);
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: PlayerView(player: player, onQueue: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final bottom = tester
            .getBottomLeft(find.byKey(const ValueKey('open-player-queue')))
            .dy;
        expect(bottom, closeTo(height - 14, 1));
        final media = tester.getSize(find.byType(VideoPanel)).height;
        if (previousHeight != null) expect(media, greaterThan(previousHeight));
        previousHeight = media;
        expect(
          find.byKey(const ValueKey('audio-toggle')).hitTestable(),
          findsOneWidget,
        );
      }
    }
  });

  testWidgets('cover and audio controls share position without shifting', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final output = FakeVideoOutput();
    final player = PlayerController(
      FakeVideoEngine(),
      FakeModeResolver(),
      MemoryLibrary(),
      videoOutput: output,
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(player.shutdown);
      player.dispose();
    });
    await player.start([videoTrack], 0);
    await player.pause();
    await player.seek(const Duration(seconds: 32));
    await tester.pumpWidget(videoApp(player));
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);
    final audio = find.byKey(const ValueKey('audio-toggle'));
    final video = find.byKey(const ValueKey('cover-video-play'));
    final before = tester.getRect(audio);
    expect(before.bottom, lessThan(800));
    await tester.tap(video);
    await tester.pumpAndSettle();
    expect(player.mediaMode, MediaMode.video);
    expect(player.isPlaying, isTrue);
    expect(player.position.value, const Duration(seconds: 32));
    expect(tester.getRect(audio), before);
    await player.seek(const Duration(seconds: 48));
    await tester.tap(audio);
    await tester.pumpAndSettle();
    expect(player.mediaMode, MediaMode.audio);
    expect(player.isPlaying, isTrue);
    expect(player.position.value, const Duration(seconds: 48));
    expect(output.surfaces, 0);
    expect(tester.getRect(audio), before);
    await tester.tap(audio);
    await tester.pumpAndSettle();
    expect(player.isPlaying, isFalse);
  });

  for (final highContrast in [false, true]) {
    for (final brightness in Brightness.values) {
      testWidgets('fullscreen keeps $brightness appearance ($highContrast)', (
        tester,
      ) async {
        final player = PlayerController(
          FakeVideoEngine(),
          FakeModeResolver(),
          MemoryLibrary(),
          videoOutput: FakeVideoOutput(),
        );
        await player.start([videoTrack], 0);
        await player.setMediaMode(MediaMode.video);
        final theme = playerTheme(brightness, highContrast: highContrast);
        await tester.pumpWidget(videoApp(player, theme: theme));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('video-fullscreen')),
        );
        await tester.tap(find.byKey(const ValueKey('video-fullscreen')));
        await tester.pumpAndSettle();
        final context = tester.element(
          find.byKey(const ValueKey('video-toggle')),
        );
        expect(Theme.of(context).brightness, Brightness.dark);
        expect(Theme.of(context).colorScheme.brightness, Brightness.dark);
        expect(
          (Theme.of(context).colorScheme.onSurface.computeLuminance() + .05) /
              .05,
          greaterThanOrEqualTo(4.5),
        );
        expect(Scaffold.of(context).widget.backgroundColor, Colors.black);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(player.shutdown);
        player.dispose();
      });
    }
  }
  for (final size in const [
    Size(390, 844),
    Size(360, 800),
    Size(700, 900),
    Size(1280, 800),
  ]) {
    for (final language in ['en', 'zh']) {
      testWidgets(
        'video fullscreen fits $size $language at 200% with one surface',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
            tester.platformDispatcher.clearTextScaleFactorTestValue();
          });
          final output = FakeVideoOutput();
          final player = PlayerController(
            FakeVideoEngine(),
            FakeModeResolver(),
            MemoryLibrary(),
            videoOutput: output,
          );
          await player.start([videoTrack], 0);
          await player.setMediaMode(MediaMode.video);
          await tester.pumpWidget(videoApp(player, language: language));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(
            find.byKey(const ValueKey('video-fullscreen')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('video-fullscreen')));
          await tester.pumpAndSettle();
          expect(output.enters, 1);
          expect(
            output.surfacesAtEnter,
            1,
            reason:
                'native fullscreen starts only after its surface is painted',
          );
          expect(output.surfaces, 1);
          expect(output.maxSurfaces, 1);
          expect(tester.takeException(), isNull);
          await tester.tap(find.byKey(const ValueKey('video-rotation-lock')));
          await tester.pumpAndSettle();
          expect(find.byIcon(Icons.screen_lock_rotation), findsOneWidget);
          final playRect = tester.getRect(
            find.byKey(const ValueKey('video-toggle')),
          );
          expect(playRect.left, greaterThanOrEqualTo(0));
          expect(playRect.top, greaterThanOrEqualTo(0));
          expect(playRect.right, lessThanOrEqualTo(size.width));
          expect(playRect.bottom, lessThanOrEqualTo(size.height));
          await tester.tap(find.byKey(const ValueKey('video-toggle')));
          await tester.pumpAndSettle();
          expect(player.isPlaying, isFalse);
          await tester.tap(find.byKey(const ValueKey('video-toggle')));
          await tester.pumpAndSettle();
          expect(player.isPlaying, isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(output.exits, 1);
          expect(player.videoFullscreen.value, isFalse);
          expect(output.maxSurfaces, 1);
          expect(
            player.isPlaying,
            isTrue,
            reason: 'closing surface must not pause audio',
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(player.shutdown);
          player.dispose();
        },
      );
    }
  }

  testWidgets('fullscreen volume has room for precise adjustment', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 575);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final engine = FakeVideoEngine();
    final player = PlayerController(
      engine,
      FakeModeResolver(),
      MemoryLibrary(),
      videoOutput: FakeVideoOutput(),
    );
    await player.start([videoTrack], 0);
    await player.setMediaMode(MediaMode.video);
    await tester.pumpWidget(videoApp(player));
    await tester.pumpAndSettle();
    final fullscreen = find.byKey(const ValueKey('video-fullscreen'));
    await tester.ensureVisible(fullscreen);
    await tester.tap(fullscreen);
    await tester.pumpAndSettle();

    final slider = find.byKey(const ValueKey('video-volume-slider'));
    final volume = find.byKey(
      const ValueKey('video-fullscreen-volume-controls'),
    );
    final top = find.byKey(const ValueKey('video-fullscreen-top-controls'));
    final bottom = find.byKey(
      const ValueKey('video-fullscreen-bottom-controls'),
    );
    for (final size in const [
      Size(1280, 575),
      Size(844, 390),
      Size(390, 844),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      final bounds = tester.getRect(slider);
      expect(bounds.height, greaterThanOrEqualTo(120));
      expect(
        tester.getRect(volume).top,
        greaterThanOrEqualTo(tester.getRect(top).bottom),
      );
      expect(bounds.bottom, lessThanOrEqualTo(tester.getRect(bottom).top));
      await tester.tapAt(Offset(bounds.center.dx, bounds.center.dy + 12));
      await tester.pumpAndSettle();
      final lowerVolume = engine.volume;
      await tester.tapAt(Offset(bounds.center.dx, bounds.center.dy - 12));
      await tester.pumpAndSettle();
      expect(lowerVolume, inExclusiveRange(0.2, 0.5));
      expect(engine.volume, inExclusiveRange(0.5, 0.8));
      expect(tester.takeException(), isNull);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(player.shutdown);
    player.dispose();
  });

  testWidgets(
    'fullscreen controls hide after five seconds and a tap reveals them',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final player = PlayerController(
        FakeVideoEngine(),
        FakeModeResolver(),
        MemoryLibrary(),
        videoOutput: FakeVideoOutput(),
      );
      await player.start([videoTrack], 0);
      await player.setMediaMode(MediaMode.video);
      await player.seek(const Duration(seconds: 40));
      await tester.pumpWidget(videoApp(player));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('video-fullscreen')));
      await tester.pumpAndSettle();

      const controls = ValueKey('video-fullscreen-controls');
      final forward = find.byKey(const ValueKey('video-double-tap-15'));
      expect(find.byKey(controls), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.byKey(controls), findsNothing);
      expect(find.bySemanticsLabel('Show video controls'), findsOneWidget);

      await tester.tap(forward);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byKey(controls), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.byKey(controls), findsNothing);

      await tester.tap(forward);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(forward);
      await tester.pumpAndSettle();
      expect(player.position.value, const Duration(seconds: 55));
      expect(
        find.byKey(controls),
        findsNothing,
        reason: 'double-tap seek must not also toggle controls',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(player.videoFullscreen.value, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(player.shutdown);
      player.dispose();
    },
  );

  testWidgets('accessible navigation keeps fullscreen controls visible', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final player = PlayerController(
      FakeVideoEngine(),
      FakeModeResolver(),
      MemoryLibrary(),
      videoOutput: FakeVideoOutput(),
    );
    await player.start([videoTrack], 0);
    await player.setMediaMode(MediaMode.video);
    await tester.pumpWidget(videoApp(player));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video-fullscreen')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    expect(
      find.byKey(const ValueKey('video-fullscreen-controls')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(player.shutdown);
    player.dispose();
  });

  testWidgets(
    'double taps seek precisely 15 seconds and fullscreen can return to audio',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final engine = FakeVideoEngine();
      final output = FakeVideoOutput();
      final player = PlayerController(
        engine,
        FakeModeResolver(),
        MemoryLibrary(),
        videoOutput: output,
      );
      await player.start([videoTrack], 0);
      await player.setMediaMode(MediaMode.video);
      await player.seek(const Duration(seconds: 40));
      await tester.pumpWidget(videoApp(player));
      await tester.pumpAndSettle();
      for (final delta in [-15, 15]) {
        final target = find.byKey(ValueKey('video-double-tap-$delta'));
        await tester.tap(target);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(player.position.value, Duration(seconds: delta < 0 ? 25 : 40));
      }
      await tester.tap(find.byKey(const ValueKey('video-fullscreen')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('video-to-audio')));
      await tester.pumpAndSettle();
      expect(player.mediaMode, MediaMode.audio);
      expect(player.videoFullscreen.value, isFalse);
      expect(output.exits, 1);
      expect(output.surfaces, 0);
      expect(engine.active, isTrue);
      expect(player.position.value, const Duration(seconds: 40));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(player.shutdown);
      player.dispose();
    },
  );

  testWidgets(
    'route removal restores display policy without stopping playback',
    (tester) async {
      final output = FakeVideoOutput();
      final engine = FakeVideoEngine();
      final player = PlayerController(
        engine,
        FakeModeResolver(),
        MemoryLibrary(),
        videoOutput: output,
      );
      await player.start([videoTrack], 0);
      await player.setMediaMode(MediaMode.video);
      await tester.pumpWidget(videoApp(player));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('video-fullscreen')),
      );
      await tester.tap(find.byKey(const ValueKey('video-fullscreen')));
      await tester.pumpAndSettle();
      await player.setMediaMode(MediaMode.audio);
      await tester.pumpAndSettle();
      expect(output.exits, 1);
      expect(engine.active, isTrue);
      expect(player.videoFullscreen.value, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(player.shutdown);
      player.dispose();
    },
  );

  testWidgets(
    'fullscreen survives replacing the inline shell at a breakpoint',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final output = FakeVideoOutput();
      final player = PlayerController(
        FakeVideoEngine(),
        FakeModeResolver(),
        MemoryLibrary(),
        videoOutput: output,
      );
      await player.start([videoTrack], 0);
      await player.setMediaMode(MediaMode.video);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: LayoutBuilder(
              builder: (context, constraints) => constraints.maxWidth < 600
                  ? Column(
                      children: [Expanded(child: PlayerView(player: player))],
                    )
                  : Row(
                      children: [Expanded(child: PlayerView(player: player))],
                    ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('video-fullscreen')));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(player.videoFullscreen.value, isTrue);
      expect(output.exits, 0);
      expect(output.surfaces, 1);
      expect(output.maxSurfaces, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(output.exits, 1);
      expect(output.surfaces, 1);
      expect(output.maxSurfaces, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(player.shutdown);
      player.dispose();
    },
  );
}
