import 'dart:async';
import 'dart:math' as math;

import 'package:bplayer/app/player_theme.dart';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/preferences.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

const _nextVideoTrack = Track(
  id: 'fullscreen-layout-video-next',
  title: 'Next video fixture',
  kind: SourceKind.local,
  source: 'next-fixture.mp4',
  duration: Duration(minutes: 3),
);

Widget _videoApp(
  PlayerController player, {
  ThemeData? theme,
  bool highContrast = false,
  double bottomPadding = 0,
  bool initiallyFullscreen = false,
}) => MaterialApp(
  theme: theme,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      highContrast: highContrast,
      padding: EdgeInsets.only(bottom: bottomPadding),
    ),
    child: child!,
  ),
  home: Scaffold(
    body: PlayerView(
      player: player,
      initialVideoFullscreen: initiallyFullscreen,
    ),
  ),
);

Future<PlayerController> _openFullscreen(
  WidgetTester tester, {
  ThemeData? theme,
  bool highContrast = false,
  double bottomPadding = 0,
  bool enterAtTargetSize = false,
  FakeModeResolver? resolver,
  List<Track> tracks = const [_videoTrack],
}) async {
  final targetSize = tester.view.physicalSize;
  final startsLandscape = targetSize.width > targetSize.height;
  if (startsLandscape && !enterAtTargetSize) {
    tester.view.physicalSize = const Size(390, 844);
  }
  final player = PlayerController(
    FakeVideoEngine(),
    resolver ?? FakeModeResolver(),
    MemoryLibrary(),
    videoOutput: FakeVideoOutput(),
  );
  await player.start(tracks, 0);
  await player.setMediaMode(MediaMode.video);
  await tester.pumpWidget(
    _videoApp(
      player,
      theme: theme,
      highContrast: highContrast,
      bottomPadding: bottomPadding,
      initiallyFullscreen: enterAtTargetSize,
    ),
  );
  await tester.pumpAndSettle();
  if (!enterAtTargetSize) {
    await tester.ensureVisible(find.byKey(const ValueKey('video-fullscreen')));
    await tester.tap(find.byKey(const ValueKey('video-fullscreen')));
    await tester.pumpAndSettle();
  }
  if (startsLandscape && !enterAtTargetSize) {
    tester.view.physicalSize = targetSize;
    await tester.pumpAndSettle();
  }
  return player;
}

Future<void> _disposePlayer(
  WidgetTester tester,
  PlayerController player,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.runAsync(player.shutdown);
  player.dispose();
}

void _expectInBounds(Rect rect, Rect bounds, String name) {
  expect(rect.left, greaterThanOrEqualTo(bounds.left), reason: name);
  expect(rect.top, greaterThanOrEqualTo(bounds.top), reason: name);
  expect(rect.right, lessThanOrEqualTo(bounds.right), reason: name);
  expect(rect.bottom, lessThanOrEqualTo(bounds.bottom), reason: name);
}

String? _focusedControl() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  String? result;
  void inspect(Element element) {
    final key = element.widget.key;
    if (key is ValueKey<String> && key.value.startsWith('video-')) {
      result = key.value;
    }
  }

  inspect(context as Element);
  context.visitAncestorElements((element) {
    inspect(element);
    return result == null;
  });
  return result;
}

void main() {
  for (final size in const [Size(932, 479), Size(932, 481)]) {
    testWidgets('landscape uses low-profile controls at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final player = await _openFullscreen(tester);

      final deck = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('video-fullscreen-bottom-controls')),
      );
      final padding = deck.child! as Padding;
      expect(padding.child, isA<Row>());

      await _disposePlayer(tester, player);
    });
  }

  for (final size in const [
    Size(390, 844),
    Size(360, 800),
    Size(700, 900),
    Size(1280, 800),
    Size(844, 390),
    Size(844, 421),
    Size(932, 430),
    Size(932, 479),
    Size(932, 481),
    Size(800, 360),
  ]) {
    testWidgets(
      'fullscreen control regions fit without overlap at $size and 200%',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final player = await _openFullscreen(tester);

        expect(tester.takeException(), isNull);
        final safeViewport = Rect.fromLTWH(0, 0, size.width, size.height);
        final regions = {
          'top actions': tester.getRect(
            find.byKey(const ValueKey('video-fullscreen-top-controls')),
          ),
          'center play': tester.getRect(
            find.byKey(const ValueKey('video-toggle')),
          ),
          'vertical volume': tester.getRect(
            find.byKey(const ValueKey('video-fullscreen-volume-controls')),
          ),
          'bottom deck': tester.getRect(
            find.byKey(const ValueKey('video-fullscreen-bottom-controls')),
          ),
        };
        for (final entry in regions.entries) {
          _expectInBounds(entry.value, safeViewport, entry.key);
        }
        if (size.width > size.height) {
          final entries = regions.entries.toList();
          for (var i = 0; i < entries.length; i++) {
            for (var j = i + 1; j < entries.length; j++) {
              expect(
                entries[i].value.overlaps(entries[j].value),
                isFalse,
                reason: '${entries[i].key} overlaps ${entries[j].key} at $size',
              );
            }
          }
        }
        final volumeRect = tester.getRect(
          find.byKey(const ValueKey('video-volume-slider')),
        );
        expect(volumeRect.height, greaterThan(volumeRect.width));

        await _disposePlayer(tester, player);
      },
    );
  }

  for (final size in const [Size(844, 390), Size(800, 360)]) {
    testWidgets('enters fullscreen directly from landscape at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final player = await _openFullscreen(tester, enterAtTargetSize: true);

      expect(player.videoFullscreen.value, isTrue);
      expect(
        find.byKey(const ValueKey('video-fullscreen-controls')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await _disposePlayer(tester, player);
    });
  }

  testWidgets('decorated bottom deck ends at the safe viewport bottom', (
    tester,
  ) async {
    const size = Size(844, 390);
    const bottomPadding = 18.0;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final player = await _openFullscreen(tester, bottomPadding: bottomPadding);

    final deck = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('video-fullscreen-bottom-controls')),
    );
    expect(deck.decoration, isA<BoxDecoration>());
    expect(
      tester
          .getRect(
            find.byKey(const ValueKey('video-fullscreen-bottom-controls')),
          )
          .bottom,
      size.height - bottomPadding,
    );

    await _disposePlayer(tester, player);
  });

  testWidgets(
    'Tab reveals hidden controls and traverses the complete ordered control set',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final player = await _openFullscreen(tester);

      await tester.pump(const Duration(seconds: 5));
      expect(
        find.byKey(const ValueKey('video-fullscreen-controls')),
        findsNothing,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('video-fullscreen-controls')),
        findsOneWidget,
      );
      expect(_focusedControl(), 'video-exit-fullscreen');

      for (final expected in const [
        'video-rotation-lock',
        'video-fit-fill',
        'video-to-audio',
        'video-toggle',
        'video-volume-mute',
        'video-volume-slider',
        'video-seek',
        'video-previous',
        'video-back-15',
        'video-forward-15',
        'video-next',
        'video-speed',
      ]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(_focusedControl(), expected);
      }

      await tester.pump(const Duration(seconds: 5));
      expect(
        find.byKey(const ValueKey('video-fullscreen-controls')),
        findsOneWidget,
        reason: 'focused keyboard controls must not auto-hide',
      );
      await _disposePlayer(tester, player);
    },
  );

  testWidgets(
    'Shift+Tab reveals hidden controls at the final ordered control',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final player = await _openFullscreen(tester);

      await tester.pump(const Duration(seconds: 5));
      expect(
        find.byKey(const ValueKey('video-fullscreen-controls')),
        findsNothing,
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      expect(
        find.byKey(const ValueKey('video-fullscreen-controls')),
        findsOneWidget,
      );
      expect(
        Focus.of(
          tester.element(
            find.byKey(const ValueKey('video-speed-focus-anchor')),
          ),
        ).hasFocus,
        isTrue,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuItem<double>), findsNWidgets(5));

      await _disposePlayer(tester, player);
    },
  );

  testWidgets('loading disables native speed-menu activation', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final resolver = FakeModeResolver();
    final player = await _openFullscreen(
      tester,
      resolver: resolver,
      tracks: const [_videoTrack, _nextVideoTrack],
    );
    resolver.videoPending = Completer<PlaybackSource>();

    final next = player.next();
    await tester.pump();
    expect(player.loading, isTrue);
    final speed = tester.widget<PopupMenuButton<double>>(
      find.byKey(const ValueKey('video-speed')),
    );
    expect(speed.enabled, isFalse);
    final speedFocus = Focus.of(
      tester.element(find.byKey(const ValueKey('video-speed-focus-anchor'))),
    );
    expect(speedFocus.canRequestFocus, isFalse);
    speedFocus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.byType(PopupMenuItem<double>), findsNothing);

    resolver.videoPending!.complete(
      const PlaybackSource(
        'fixture-video:fullscreen-layout-video-next',
        externalAudioUri: 'fixture-audio:fullscreen-layout-video-next',
      ),
    );
    await next;
    await tester.pumpAndSettle();
    await _disposePlayer(tester, player);
  });

  for (final brightness in Brightness.values) {
    for (final highContrast in [false, true]) {
      testWidgets('fullscreen uses on-dark controls from $brightness '
          'highContrast=$highContrast', (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final player = await _openFullscreen(
          tester,
          theme: playerTheme(
            AppPalette.bilibili,
            brightness,
            highContrast: highContrast,
          ),
          highContrast: highContrast,
        );

        final context = tester.element(
          find.byKey(const ValueKey('video-fullscreen-bottom-controls')),
        );
        final theme = Theme.of(context);
        expect(theme.brightness, Brightness.dark);
        expect(theme.colorScheme.brightness, Brightness.dark);
        final foreground = theme.colorScheme.onSurface.computeLuminance();
        final background = Colors.black.computeLuminance();
        expect(
          (math.max(foreground, background) + .05) /
              (math.min(foreground, background) + .05),
          greaterThanOrEqualTo(highContrast ? 7 : 4.5),
        );
        expect(theme.iconTheme.color, theme.colorScheme.onSurface);
        expect(theme.textTheme.bodyMedium?.color, theme.colorScheme.onSurface);
        final topDecoration =
            tester
                    .widget<DecoratedBox>(
                      find.byKey(
                        const ValueKey('video-fullscreen-top-controls'),
                      ),
                    )
                    .decoration
                as BoxDecoration;
        expect(topDecoration.border, highContrast ? isNotNull : isNull);
        final bottomDecoration =
            tester
                    .widget<DecoratedBox>(
                      find.byKey(
                        const ValueKey('video-fullscreen-bottom-controls'),
                      ),
                    )
                    .decoration
                as BoxDecoration;
        final gradient = bottomDecoration.gradient! as LinearGradient;
        for (final scrim in gradient.colors) {
          final worstCaseBackdrop = Color.alphaBlend(scrim, Colors.white);
          final backdropLuminance = worstCaseBackdrop.computeLuminance();
          expect(
            (math.max(foreground, backdropLuminance) + .05) /
                (math.min(foreground, backdropLuminance) + .05),
            greaterThanOrEqualTo(highContrast ? 7 : 4.5),
            reason: 'control text must contrast over a bright video frame',
          );
        }

        await _disposePlayer(tester, player);
      });
    }
  }

  testWidgets('volume drag reuses the cached fullscreen theme', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final player = await _openFullscreen(tester);
    final control = find.byKey(const ValueKey('video-volume-slider'));
    final themeFinder = find.byKey(const ValueKey('video-fullscreen-theme'));
    final themeBefore = tester.widget<Theme>(themeFinder).data;

    await tester.drag(control, const Offset(0, -20));
    await tester.pump();

    expect(
      identical(tester.widget<Theme>(themeFinder).data, themeBefore),
      isTrue,
    );

    await _disposePlayer(tester, player);
  });
}
