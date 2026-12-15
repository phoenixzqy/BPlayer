import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/core/artwork.dart';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/shared/widgets/tide_navigation_rail.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fixture.dart';
import 'support/video_fakes.dart';

void main() {
  testWidgets('ultrawide library keeps its panes together and centered', (
    tester,
  ) async {
    await pumpLibrary(tester, const Size(2560, 1370));
    final header = tester.getRect(
      find.byKey(const ValueKey('desktop-header-panel')),
    );
    final rail = tester.getRect(find.byType(TideNavigationRail));
    final player = tester.getRect(find.byType(PlayerView));
    final library = tester.getRect(find.byKey(const ValueKey('main-content')));
    expect(library.left - rail.right, 12);
    expect(player.left - library.right, 12);
    expect(header.left, rail.left);
    expect(header.right, player.right);
    final title = find.descendant(
      of: find.byKey(const ValueKey('main-content')),
      matching: find.text('Library'),
    );
    expect(tester.getTopLeft(title).dx - rail.right, lessThan(48));
    expect(rail.left, closeTo(2560 - player.right, 1));
    expect(player.right - rail.left, lessThanOrEqualTo(1600));
    expect(tester.takeException(), isNull);
  });

  testWidgets('short desktop player fits transport and listening tools', (
    tester,
  ) async {
    final (services, engine, _) = await pumpLibrary(
      tester,
      const Size(1452, 575),
    );
    final opens = engine.sources.length;
    for (final size in [const Size(1280, 560), const Size(1452, 575)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expectInsidePlayer(tester, find.textContaining('A long chapter title'));
      expectInsidePlayer(tester, find.byType(Slider));
      expectInsidePlayer(tester, find.byIcon(Icons.pause_rounded));
      expectInsidePlayer(tester, find.byTooltip('Rewind 15 seconds'));
      expectInsidePlayer(tester, find.byIcon(Icons.speed));
      expectInsidePlayer(tester, find.byTooltip('Sleep timer'));
      expect(tester.takeException(), isNull);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(services.player.isPlaying, isFalse);
    expectInsidePlayer(tester, find.byKey(const ValueKey('audio-toggle')));
    expectInsidePlayer(tester, find.byKey(const ValueKey('cover-video-play')));
    expect(engine.sources.length, opens);
  });

  testWidgets('short desktop video fits seek and the primary transport', (
    tester,
  ) async {
    final (services, engine, output) = await pumpLibrary(
      tester,
      const Size(1452, 575),
    );
    await services.player.setMediaMode(MediaMode.video);
    await tester.pumpAndSettle();
    final opens = engine.sources.length;
    expectInsidePlayer(tester, find.byType(Slider));
    expectInsidePlayer(tester, find.byIcon(Icons.play_arrow_rounded));
    expectInsidePlayer(tester, find.byKey(const ValueKey('video-fullscreen')));
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(output.surfaces, 1);
    expect(output.maxSurfaces, 1);
    expect(engine.sources.length, opens);
    expect(tester.takeException(), isNull);
  });
}

Future<(AppServices, FakeVideoEngine, FakeVideoOutput)> pumpLibrary(
  WidgetTester tester,
  Size size,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final engine = FakeVideoEngine();
  final output = FakeVideoOutput();
  final services = fixture(
    engine: engine,
    videoOutput: output,
    playbackResolver: FakeModeResolver(),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
  await services.player.start([
    Track(
      id: 'short-window',
      title: 'A long chapter title · 夜色下的车站与远处亮起的灯',
      author: 'Library fixture',
      kind: SourceKind.local,
      source: 'local.mp4',
      cover: CoverUri.parse('https://i0.hdslb.com/bfs/fixture.jpg'),
      duration: const Duration(minutes: 10),
    ),
  ], 0);
  await tester.pumpWidget(BPlayerApp(services: services));
  await tester.pumpAndSettle();
  return (services, engine, output);
}

void expectInsidePlayer(WidgetTester tester, Finder control) {
  expect(control.hitTestable(), findsOneWidget);
  final pane = tester.getRect(find.byType(PlayerView));
  final bounds = tester.getRect(control);
  expect(bounds.top, greaterThanOrEqualTo(pane.top));
  expect(bounds.bottom, lessThanOrEqualTo(pane.bottom));
}
