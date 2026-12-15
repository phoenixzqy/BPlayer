@Tags(['visual'])
@TestOn('windows')
library;

import 'dart:io';

import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/preferences.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/features/player/bookmarks_sheet.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app_fixture.dart';
import '../support/fakes.dart';

const _surface = ValueKey('golden-surface');
const _tracks = [
  Track(
    id: 'visual-1',
    title: 'A quiet beginning',
    kind: SourceKind.local,
    source: '/visual/chapter-1.m4a',
    duration: Duration(minutes: 24),
  ),
  Track(
    id: 'visual-2',
    title: '山间的声音 - A long chapter title for a quiet afternoon',
    kind: SourceKind.local,
    source: '/visual/chapter-2.m4a',
    duration: Duration(minutes: 38),
  ),
  Track(
    id: 'visual-3',
    title: 'The journey home',
    kind: SourceKind.local,
    source: '/visual/chapter-3.m4a',
    duration: Duration(minutes: 19),
  ),
];
const _album = Album(
  id: 'visual-album',
  title: '山间故事 - Stories from the mountains',
  tracks: _tracks,
);

enum _Scene {
  emptyLibrary,
  library,
  album,
  likeAlbum,
  player,
  bookmarks,
  bookmarksError,
  bookmarksScrolledError,
  bookmarksEmpty,
  queue,
  offline,
  offlineDetails,
  discover,
  settings,
  buffering,
  playbackError;

  AppDestination get destination => switch (this) {
    emptyLibrary || library || album || likeAlbum => AppDestination.library,
    player ||
    bookmarks ||
    bookmarksError ||
    bookmarksScrolledError ||
    bookmarksEmpty ||
    buffering ||
    playbackError => AppDestination.player,
    queue => AppDestination.queue,
    offline || offlineDetails => AppDestination.offline,
    discover => AppDestination.discover,
    settings => AppDestination.settings,
  };
}

typedef _Configuration = ({
  String name,
  Size size,
  String language,
  ThemeMode theme,
  double scale,
});

const _configurations = <_Configuration>[
  (
    name: 'compact-en-light',
    size: Size(390, 844),
    language: 'en',
    theme: ThemeMode.light,
    scale: 1,
  ),
  (
    name: 'desktop-en-light',
    size: Size(1280, 800),
    language: 'en',
    theme: ThemeMode.light,
    scale: 1,
  ),
  (
    name: 'compact-zh-dark-large',
    size: Size(390, 844),
    language: 'zh',
    theme: ThemeMode.dark,
    scale: 2,
  ),
  (
    name: 'desktop-zh-dark-large',
    size: Size(1280, 800),
    language: 'zh',
    theme: ThemeMode.dark,
    scale: 2,
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final font = await File('test/visual/fonts/NotoSansSC.ttf').readAsBytes();
    expect(
      sha256.convert(font).toString(),
      'a3041811a78c361b1de50f953c805e0244951c21c5bd412f7232ef0d899af0da',
      reason: 'Font changes require an explicit baseline review.',
    );
    // Bind the platform text families to one vendored Latin/CJK variable font.
    // Otherwise the test font or an OS fallback can hide text regressions.
    for (final family in ['Segoe UI', 'Roboto', 'Arial', 'Microsoft YaHei']) {
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(font)))).load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  for (final configuration in _configurations) {
    for (final scene in _Scene.values) {
      _golden(configuration, scene);
    }
  }
  for (final configuration in _configurations.take(2)) {
    for (final scene in [_Scene.album, _Scene.queue, _Scene.discover]) {
      _golden(configuration, scene, layout: MediaLayout.gallery);
    }
  }
  for (final configuration in <_Configuration>[
    (
      name: 'narrow-en-light-large',
      size: Size(360, 800),
      language: 'en',
      theme: ThemeMode.light,
      scale: 2,
    ),
    (
      name: 'tablet-zh-dark',
      size: Size(700, 900),
      language: 'zh',
      theme: ThemeMode.dark,
      scale: 1,
    ),
  ]) {
    for (final scene in [_Scene.album, _Scene.player]) {
      _golden(configuration, scene);
    }
  }
}

void _golden(
  _Configuration configuration,
  _Scene scene, {
  MediaLayout layout = MediaLayout.wideList,
}) {
  final name =
      '${configuration.name}-${scene.name}'
      '${layout == MediaLayout.gallery ? '-gallery' : ''}';
  testWidgets(name, (tester) async {
    tester.view.physicalSize = configuration.size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = configuration.scale;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final engine = FakeEngine();
    final services = fixture(engine: engine, demoLibrary: false);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    await services.settings.setLanguage(configuration.language);
    await services.settings.setMediaLayout(layout);
    // Select the fixture provider explicitly; no live account or HTTP is used.
    services.discovery.provider(true);
    if (scene != _Scene.emptyLibrary) {
      await services.repository.saveAlbum(_album);
      await services.library.load();
      if (scene == _Scene.album) services.library.select(_album);
      if (scene == _Scene.likeAlbum) {
        await services.library.toggleLike(_tracks.first);
        services.library.select(services.library.likeAlbum);
      }
      await services.player.startAlbum(_album, at: 1);
      await services.player.seek(const Duration(minutes: 7, seconds: 12));
      await services.player.pause();
      engine.durationController.add(_tracks[1].duration);
    }
    if (scene == _Scene.offline || scene == _Scene.offlineDetails) {
      services.downloads.items.addAll({
        _tracks[0].id: DownloadItem(
          _tracks[0],
          DownloadState.ready,
          bytes: 12 * 1024 * 1024,
        ),
        _tracks[1].id: DownloadItem(
          _tracks[1],
          DownloadState.paused,
          bytes: 3 * 1024 * 1024,
          total: 18 * 1024 * 1024,
          resumable: true,
        ),
        _tracks[2].id: DownloadItem(
          _tracks[2],
          DownloadState.failed,
          errorMessage: const AppMessage(MessageKey.resourceChanged),
        ),
      });
    }
    if (scene == _Scene.discover) {
      services.discovery.results = _tracks;
      services.discovery.searched = true;
    }
    if (scene == _Scene.playbackError) {
      services.player.errorMessage = const AppMessage(
        MessageKey.playbackFailed,
      );
    }
    if (scene == _Scene.bookmarks ||
        scene == _Scene.bookmarksError ||
        scene == _Scene.bookmarksScrolledError) {
      await services.player.bookmark(label: 'A quiet beginning · 山间故事');
      await services.player.seek(const Duration(minutes: 9, seconds: 30));
      await services.player.bookmark(label: '');
      if (scene == _Scene.bookmarksScrolledError) {
        for (var index = 0; index < 40; index++) {
          await services.player.bookmark(
            label: 'Bookmark $index · 山间的声音 Long bookmark title',
          );
        }
      }
    }
    await tester.pumpWidget(
      RepaintBoundary(
        key: _surface,
        child: BPlayerApp(
          services: services,
          initialDestination: scene.destination,
          themeMode: configuration.theme,
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (scene == _Scene.bookmarks ||
        scene == _Scene.bookmarksEmpty ||
        scene == _Scene.bookmarksError ||
        scene == _Scene.bookmarksScrolledError) {
      final label = configuration.language == 'en' ? 'Saved bookmarks' : '已存书签';
      final button = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == label,
      );
      await tester.scrollUntilVisible(
        button,
        200,
        scrollable: find.descendant(
          of: find.byType(PlayerView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      if (scene == _Scene.bookmarksError ||
          scene == _Scene.bookmarksScrolledError) {
        final bookmarks = await services.player.bookmarks(
          services.player.current!.id,
        );
        final context = tester.element(button);
        showModalBottomSheet<void>(
          context: context,
          builder: (_) => BookmarksSheet(
            bookmarks: bookmarks,
            onDelete: (_) async {
              throw const AppFailure.localized(MessageKey.operationFailed);
            },
            onSeek: (_) {},
          ),
        );
        await tester.pumpAndSettle();
        if (scene == _Scene.bookmarksScrolledError) {
          await tester.scrollUntilVisible(
            find.text('Bookmark 20 · 山间的声音 Long bookmark title'),
            200,
            scrollable: find.descendant(
              of: find.byType(BookmarksSheet),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.pumpAndSettle();
        }
        await tester.tap(
          find
              .byTooltip(
                configuration.language == 'en' ? 'Delete bookmark' : '删除书签',
              )
              .hitTestable()
              .first,
        );
      } else {
        await tester.tap(button);
      }
      await tester.pumpAndSettle();
      expect(find.byType(BookmarksSheet), findsOneWidget);
    }
    if (scene == _Scene.offlineDetails) {
      await tester.tap(find.text(_album.title));
      await tester.pumpAndSettle();
      expect(find.text(_tracks[0].title), findsOneWidget);
    }
    // pumpAndSettle does not wait for asynchronous asset image decoding.
    await tester.runAsync(() async {
      for (final element in find.byType(Image).evaluate()) {
        final image = element.widget as Image;
        Object? failure;
        await precacheImage(
          image.image,
          element,
          onError: (error, _) => failure = error,
        );
        expect(failure, isNull, reason: 'Fixture images must decode.');
      }
    });
    await tester.pumpAndSettle();
    if (scene == _Scene.buffering) {
      engine.bufferingController.add(true);
      // Capture an exact animation frame rather than waiting for a spinner.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(tester.takeException(), isNull);
    if (scene == _Scene.bookmarks ||
        scene == _Scene.bookmarksEmpty ||
        scene == _Scene.bookmarksError ||
        scene == _Scene.bookmarksScrolledError) {
      expect(find.byType(BookmarksSheet), findsOneWidget);
      expect(
        find.text(configuration.language == 'en' ? 'Bookmarks' : '书签'),
        findsOneWidget,
      );
      if (scene == _Scene.bookmarksError ||
          scene == _Scene.bookmarksScrolledError) {
        final context = tester.element(find.byType(BookmarksSheet));
        expect(
          find.text(context.l10n.operationFailed).hitTestable(),
          findsOneWidget,
        );
      }
    }
    expect(find.byType(AppShell), findsOneWidget);
    expect(tester.getSize(find.byKey(_surface)), configuration.size);
    await expectLater(
      find.byKey(_surface),
      matchesGoldenFile('goldens/$name.png'),
    );
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
