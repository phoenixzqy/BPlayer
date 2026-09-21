import 'dart:async';
import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/car_player_view.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:bplayer/shared/widgets/player_surfaces.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'responsive_widget_test.dart' show fixture;
import 'support/fakes.dart';
import 'support/video_fakes.dart';

void main() {
  testWidgets(
    'rapid car enter/exit does not restore video or override pause intent',
    (tester) async {
      final resolver = FakeModeResolver();
      final output = FakeVideoOutput();
      final services = fixture(
        engine: FakeVideoEngine(),
        playbackResolver: resolver,
        videoOutput: output,
      );
      await services.player.start(DemoCatalog.decoderTracks, 0);
      await services.player.setRate(1.5);
      await services.player.seek(const Duration(seconds: 10));
      resolver.videoPending = Completer<PlaybackSource>();
      final selection = services.player.setMediaMode(MediaMode.video);
      await tester.pumpWidget(
        BPlayerApp(
          services: services,
          initialDestination: AppDestination.player,
        ),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Enter simple car mode'));
      await tester.pump();
      expect(find.byType(CarPlayerView), findsOneWidget);
      expect(output.surfaces, 0);
      await tester.tap(find.byKey(const ValueKey('car-exit')));
      await tester.pump();
      expect(find.byType(CarPlayerView), findsNothing);
      expect(output.surfaces, 0);
      final pausing = services.player.pause();
      await tester.pump();
      await tester.tap(find.byTooltip('Enter simple car mode'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      resolver.videoPending!.complete(
        const PlaybackSource('video', externalAudioUri: 'audio'),
      );
      await selection;
      await pausing;
      await tester.pumpAndSettle();
      expect(find.byType(CarPlayerView), findsNothing);
      expect(services.player.mediaMode, MediaMode.audio);
      expect(services.player.isPlaying, isFalse);
      expect(services.player.rate, 1.5);
      expect(services.player.position.value, const Duration(seconds: 10));
      expect(output.surfaces, 0);
      expect(output.maxSurfaces, lessThanOrEqualTo(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    },
  );

  testWidgets(
    'cover/background toggle once; child transport and disabled progress do not bubble',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final services = fixture();
      final engine = services.player.engine as FakeEngine;
      await services.player.start(DemoCatalog.decoderTracks, 0);
      await tester.pumpWidget(BPlayerApp(services: services));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Enter simple car mode'));
      await tester.pumpAndSettle();
      var events = 0;
      var lastPlaying = engine.active;
      final subscription = engine.playing.listen((playing) {
        if (playing != lastPlaying) events++;
        lastPlaying = playing;
      });
      await tester.tap(find.byKey(const ValueKey('car-cover')));
      await tester.pumpAndSettle();
      expect(events, 1);
      expect(services.player.isPlaying, isFalse);
      await tester.tapAt(
        tester.getTopLeft(find.byKey(const ValueKey('car-background'))) +
            const Offset(5, 5),
      );
      await tester.pumpAndSettle();
      expect(events, 2);
      expect(services.player.isPlaying, isTrue);
      await tester.tap(find.byKey(const ValueKey('car-toggle')));
      await tester.pumpAndSettle();
      expect(events, 3);
      expect(services.player.isPlaying, isFalse);
      await tester.ensureVisible(find.byKey(const ValueKey('car-forward')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('car-forward')));
      await tester.pumpAndSettle();
      expect(events, 3);
      expect(engine.sought, const Duration(seconds: 15));
      await tester.ensureVisible(find.byType(Slider));
      await tester.pumpAndSettle();
      final sliderRect = tester.getRect(find.byType(Slider));
      await tester.tapAt(
        Offset(sliderRect.left + sliderRect.width * .75, sliderRect.center.dy),
      );
      await tester.pumpAndSettle();
      expect(events, 3);
      expect(engine.sought, greaterThan(const Duration(seconds: 15)));
      services.player.duration.value = Duration.zero;
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(Slider));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Slider));
      await tester.pumpAndSettle();
      expect(events, 3);
      await tester.tap(find.byKey(const ValueKey('car-exit')));
      await tester.pumpAndSettle();
      expect(events, 3);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await subscription.cancel();
        await services.close();
      });
    },
  );

  for (final size in [
    const Size(360, 800),
    const Size(600, 320),
    const Size(700, 360),
    const Size(800, 360),
  ]) {
    testWidgets(
      'empty, buffering and error car states stay reachable at $size and 200%',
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
        await tester.pumpWidget(BPlayerApp(services: services));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Enter simple car mode'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(find.byKey(const ValueKey('car-toggle')))
              .onPressed,
          isNull,
        );
        expect(
          find.byKey(const ValueKey('car-exit')).hitTestable(),
          findsOneWidget,
        );
        final disc = tester.getSize(find.byType(ArtworkDisc));
        expect(
          disc.width,
          disc.height,
          reason: 'Circular artwork must not stretch in landscape',
        );
        await services.player.start(DemoCatalog.decoderTracks, 0);
        (services.player.engine as FakeEngine).bufferingController.add(true);
        await tester.pumpAndSettle();
        expect(find.text('Buffering media…'), findsOneWidget);
        services.player.errorMessage = const AppMessage(
          MessageKey.playbackFailed,
        );
        await services.player.pause();
        await tester.pumpAndSettle();
        expect(find.text(MessageKey.playbackFailed.diagnostic), findsOneWidget);
        await tester.ensureVisible(find.byKey(const ValueKey('car-toggle')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('car-toggle')).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('car-exit')).hitTestable(),
          findsOneWidget,
        );
        expect(find.byType(Scrollable), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(CarPlayerView), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      },
    );
  }
}
