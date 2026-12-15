import 'dart:ui' show PointerDeviceKind;

import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/features/player/video_panel.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/video_fakes.dart';

const _controls = ValueKey('video-fullscreen-controls');
const _volume = ValueKey('video-volume-slider');

Future<PlayerController> _open(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final player = PlayerController(
    FakeVideoEngine(),
    FakeModeResolver(),
    MemoryLibrary(),
    videoOutput: FakeVideoOutput(),
  );
  await player.start([
    const Track(
      id: 'timeout-video',
      title: 'Video controls timeout fixture',
      kind: SourceKind.local,
      source: 'fixture.mp4',
      duration: Duration(minutes: 2),
    ),
  ], 0);
  await player.setMediaMode(MediaMode.video);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: VideoPanel(player: player, initiallyFullscreen: true),
      ),
    ),
  );
  await tester.pumpAndSettle();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(player.shutdown);
    player.dispose();
  });
  return player;
}

Future<void> _expectTimeout(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 4));
  expect(find.byKey(_controls), findsOneWidget);
  await tester.pump(const Duration(seconds: 1));
  expect(find.byKey(_controls), findsNothing);
}

Future<void> _focusVolume(WidgetTester tester) async {
  bool volumeFocused() {
    var focused = false;
    FocusManager.instance.primaryFocus?.context?.visitAncestorElements((
      element,
    ) {
      if (element.widget.key == _volume) focused = true;
      return !focused;
    });
    return focused;
  }

  for (var i = 0; i < 15 && !volumeFocused(); i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }
  expect(volumeFocused(), isTrue);
}

void main() {
  testWidgets('fullscreen follows valid video bounds until locked or closed', (
    tester,
  ) async {
    final player = await _open(tester, const Size(390, 844));
    final output = player.videoOutput! as FakeVideoOutput;
    const wide = Rect.fromLTWH(0, 0, 1920, 1080);
    const tall = Rect.fromLTWH(0, 0, 1080, 1920);
    output.displayBounds.value = const Rect.fromLTWH(0, 0, 1, 1);
    expect(output.orientations, isEmpty);
    output.displayBounds.value = wide;
    output.displayBounds.value = const Rect.fromLTWH(0, 0, 1280, 720);
    output.displayBounds.value = tall;
    expect(output.orientations, [true, false]);
    final lock = find.byKey(const ValueKey('video-rotation-lock'));
    await tester.tap(lock);
    await tester.pumpAndSettle();
    output.displayBounds.value = wide;
    expect(output.orientations.last, isFalse);
    await tester.tap(lock);
    await tester.pumpAndSettle();
    expect(output.orientations.last, isTrue);
    await tester.tap(find.byKey(const ValueKey('video-exit-fullscreen')));
    await tester.pumpAndSettle();
    expect(output.exits, 1);
    output.displayBounds.value = tall;
    expect(output.orientations.last, isTrue);
  });

  testWidgets('small touch movement does not cancel a tap to reveal controls', (
    tester,
  ) async {
    await _open(tester, const Size(390, 844));
    await _expectTimeout(tester);
    final touch = await tester.startGesture(const Offset(60, 300));
    await touch.moveBy(const Offset(2, 1));
    await tester.pump();
    await touch.up();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(_controls), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.byKey(_controls), findsNothing);
  });

  for (final size in const [
    Size(390, 844),
    Size(360, 800),
    Size(700, 900),
    Size(1280, 800),
  ]) {
    for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
      testWidgets(
        'pointer-focused volume hides after inactivity: $size $kind',
        (tester) async {
          final player = await _open(tester, size);
          await _focusVolume(tester);
          final gesture = await tester.startGesture(
            tester.getCenter(find.byKey(_volume)),
            kind: kind,
          );
          await gesture.up();
          await tester.pumpAndSettle();
          expect(player.volume, closeTo(.5, .02));
          await _expectTimeout(tester);
          expect(player.isPlaying, isTrue);
          expect(player.videoFullscreen.value, isTrue);
          expect(tester.takeException(), isNull);
        },
      );
    }
    testWidgets('mouse-opened speed menu records keyboard selection: $size', (
      tester,
    ) async {
      final player = await _open(tester, size);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('video-speed'))),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuItem<double>), findsNothing);
      expect(player.rate, .75);
      expect(
        Focus.of(
          tester.element(
            find.byKey(const ValueKey('video-speed-focus-anchor')),
          ),
        ).hasPrimaryFocus,
        isTrue,
      );
      await tester.pump(const Duration(seconds: 6));
      expect(find.byKey(_controls), findsOneWidget);
      expect(player.isPlaying, isTrue);
      expect(player.videoFullscreen.value, isTrue);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(_volume));
      await tester.pumpAndSettle();
      await _expectTimeout(tester);
    });
  }

  testWidgets(
    'seek gesture stays visible while held and times out on release',
    (tester) async {
      final player = await _open(tester, const Size(390, 844));
      final seek = find.descendant(
        of: find.byKey(const ValueKey('video-seek')),
        matching: find.byType(Slider),
      );
      final gesture = await tester.startGesture(tester.getCenter(seek));
      await tester.pump(const Duration(seconds: 6));
      expect(find.byKey(_controls), findsOneWidget);
      await gesture.moveBy(const Offset(30, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(player.position.value, greaterThan(const Duration(seconds: 60)));
      await _expectTimeout(tester);
    },
  );

  testWidgets('cancelled pointer releases timeout suspension', (tester) async {
    await _open(tester, const Size(390, 844));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(_volume)),
    );
    await tester.pump(const Duration(seconds: 6));
    expect(find.byKey(_controls), findsOneWidget);
    await gesture.cancel();
    await tester.pumpAndSettle();
    await _expectTimeout(tester);
  });

  testWidgets('transport interaction restarts the full five-second timeout', (
    tester,
  ) async {
    final player = await _open(tester, const Size(390, 844));
    await tester.pump(const Duration(seconds: 4));
    await tester.tap(find.byKey(const ValueKey('video-toggle')));
    await tester.pumpAndSettle();
    expect(player.isPlaying, isFalse);
    await _expectTimeout(tester);
  });

  testWidgets('one pointer ending does not hide another held interaction', (
    tester,
  ) async {
    await _open(tester, const Size(390, 844));
    final first = await tester.startGesture(
      tester.getCenter(find.byKey(_volume)),
      pointer: 10,
    );
    final second = await tester.startGesture(
      const Offset(100, 300),
      pointer: 11,
    );
    await first.up();
    await tester.pump(const Duration(seconds: 6));
    expect(find.byKey(_controls), findsOneWidget);
    await second.cancel();
    await tester.pumpAndSettle();
    await _expectTimeout(tester);
  });

  testWidgets(
    'keyboard after pointer focus retains controls, touch releases it',
    (tester) async {
      final player = await _open(tester, const Size(1280, 800));
      await _focusVolume(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(_volume)),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      final volume = player.volume;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(player.volume, greaterThan(volume));
      await tester.pump(const Duration(seconds: 6));
      expect(find.byKey(_controls), findsOneWidget);
      await tester.tap(find.byKey(_volume));
      await tester.pumpAndSettle();
      await _expectTimeout(tester);
    },
  );

  testWidgets('keyboard focus followed by mouse click can time out', (
    tester,
  ) async {
    await _open(tester, const Size(1280, 800));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    expect(find.byKey(_controls), findsOneWidget);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('video-fit-fill'))),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    await _expectTimeout(tester);
  });

  testWidgets('speed menu holds controls until dismissed then times out', (
    tester,
  ) async {
    await _open(tester, const Size(390, 844));
    await tester.tap(find.byKey(const ValueKey('video-speed')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    expect(find.byKey(_controls), findsOneWidget);
    await tester.tapAt(const Offset(10, 300));
    await tester.pumpAndSettle();
    await _expectTimeout(tester);
  });

  testWidgets('keyboard dismissal of speed menu retains controls', (
    tester,
  ) async {
    await _open(tester, const Size(390, 844));
    await tester.tap(find.byKey(const ValueKey('video-speed')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    expect(find.byKey(_controls), findsOneWidget);
  });

  testWidgets('unrelated route above speed menu does not record keyboard', (
    tester,
  ) async {
    await _open(tester, const Size(390, 844));
    await tester.tap(find.byKey(const ValueKey('video-speed')));
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: TextField(autofocus: true)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    navigator.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuItem<double>).first);
    await tester.pumpAndSettle();
    await _expectTimeout(tester);
  });

  testWidgets('accessible navigation overrides pointer timeout and can reset', (
    tester,
  ) async {
    await _open(tester, const Size(390, 844));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_volume));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    expect(find.byKey(_controls), findsOneWidget);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await tester.pumpAndSettle();
    await _expectTimeout(tester);
  });
}
