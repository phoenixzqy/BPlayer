import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/video_fakes.dart';

const _videoTrack = Track(
  id: 'fullscreen-layout-video',
  title: 'Original video fixture',
  kind: SourceKind.local,
  source: 'original-fixture.mp4',
  duration: Duration(minutes: 2),
);

Widget _videoApp(PlayerController player) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: PlayerView(player: player)),
);

void main() {
  for (final size in const [
    Size(390, 844),
    Size(360, 800),
    Size(700, 900),
    Size(1280, 800),
  ]) {
    testWidgets(
      'fullscreen controls stay bottom-aligned with vertical volume at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final player = PlayerController(
          FakeVideoEngine(),
          FakeModeResolver(),
          MemoryLibrary(),
          videoOutput: FakeVideoOutput(),
        );
        await player.start([_videoTrack], 0);
        await player.setMediaMode(MediaMode.video);
        await tester.pumpWidget(_videoApp(player));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('video-fullscreen')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final bottomControlsRect = tester.getRect(
          find.byKey(const ValueKey('video-fullscreen-bottom-controls')),
        );
        expect(bottomControlsRect.bottom, size.height);
        final volumeRect = tester.getRect(
          find.byKey(const ValueKey('video-volume-slider')),
        );
        expect(volumeRect.height, greaterThan(volumeRect.width));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(player.shutdown);
        player.dispose();
      },
    );
  }
}
