import 'dart:io';

import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/shared/widgets/media_tiles.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/core/history.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/history/history_controller.dart';
import 'package:bplayer/features/history/history_view.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/history_fixture.dart';

class _UnavailableResolver extends FakeResolver {
  @override
  Future<PlaybackSource> resolve(Track track) async =>
      throw const AppFailure.localized(MessageKey.localFileMissing);
}

Future<AppServices> historyServices(HistoryFixture fixture) async {
  final library = LibraryController(fixture.repository, DemoCatalog());
  await library.load();
  final services = AppServices(
    library: library,
    player: fixture.player,
    discovery: DiscoveryController(live: DemoCatalog(), demo: DemoCatalog()),
    downloads: DownloadController(
      fixture.repository,
      FakeResolver(),
      Directory('.scratch/history-widget-unused'),
    ),
    session: SessionController(
      BilibiliSession(BilibiliApi(Dio()), MemoryVault()),
    ),
    repository: fixture.repository,
    history: HistoryController(fixture.repository, fixture.player),
  );
  addTearDown(services.close);
  return services;
}

void main() {
  for (final locale in ['en', 'zh']) {
    for (final timeline in [false, true]) {
      testWidgets(
        'history playback failure is visible in $locale timeline=$timeline',
        (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });
          final fixture = (await tester.runAsync(
            () => HistoryFixture.create(resolver: _UnavailableResolver()),
          ))!;
          final services = (await tester.runAsync(
            () => historyServices(fixture),
          ))!;
          await tester.runAsync(() async {
            await fixture.repository.recordPlayback(
              track: historyA,
              position: const Duration(seconds: 7),
              playedAt: fixture.now,
              albumId: albumOne.id,
              albumTitle: albumOne.title,
            );
            await services.settings.setLanguage(locale);
          });
          await tester.pumpWidget(
            BPlayerApp(
              services: services,
              initialDestination: AppDestination.history,
            ),
          );
          await tester.pumpAndSettle();
          if (timeline) {
            await tester.tap(find.text(locale == 'en' ? 'Timeline' : '时间线'));
            await tester.pumpAndSettle();
          }
          await tester.tap(
            find.text(locale == 'en' ? 'Resume listening' : '继续收听'),
          );
          await tester.pumpAndSettle();
          expect(
            find.text(
              locale == 'en'
                  ? 'This local file has moved or is unavailable.'
                  : '此本地文件已移动或不可用。',
            ),
            findsOneWidget,
          );
          expect(find.byType(HistoryView), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(services.close);
        },
      );
    }
  }

  testWidgets('library play retains album context through the real shell', (
    tester,
  ) async {
    final fixture = (await tester.runAsync(HistoryFixture.create))!;
    final services = (await tester.runAsync(() => historyServices(fixture)))!;
    services.library.select(albumOne);
    await tester.pumpWidget(BPlayerApp(services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play album'));
    await tester.pumpAndSettle();
    expect(services.player.albumId, albumOne.id);
    expect(services.player.current!.id, historyA.id);
    await tester.tap(find.text('History').last);
    await tester.pumpAndSettle();
    expect(find.byType(HistoryView), findsOneWidget);
    expect(find.text('One'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });

  testWidgets('album history resumes chapter/position and selected loop mode', (
    tester,
  ) async {
    final fixture = (await tester.runAsync(HistoryFixture.create))!;
    final services = (await tester.runAsync(() => historyServices(fixture)))!;
    await tester.runAsync(() async {
      await fixture.player.startAlbum(albumOne, at: 1);
      await fixture.player.seek(const Duration(seconds: 19));
      fixture.now = fixture.now.add(const Duration(minutes: 1));
      await fixture.player.startAlbum(albumTwo);
      await fixture.player.seek(const Duration(seconds: 7));
      await fixture.player.toggle();
    });
    await tester.pumpWidget(
      BPlayerApp(
        services: services,
        initialDestination: AppDestination.history,
      ),
    );
    await tester.pumpAndSettle();
    final one = find.ancestor(
      of: find.text('One'),
      matching: find.byType(MediaTile),
    );
    expect(
      find.descendant(of: one, matching: find.text('Sequential')),
      findsOneWidget,
    );
    final mode = find.descendant(
      of: one,
      matching: find.byTooltip('Playback mode'),
    );
    await tester.ensureVisible(mode);
    await tester.pumpAndSettle();
    await tester.tap(mode);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is CheckedPopupMenuItem<PlaybackMode> &&
            widget.value == PlaybackMode.listLoop,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      await tester.runAsync(() => fixture.repository.loadAlbumMode('one')),
      PlaybackMode.listLoop,
    );
    expect(fixture.player.albumId, 'two');
    expect(fixture.player.mode, PlaybackMode.sequential);
    expect(
      find.descendant(of: one, matching: find.text('Repeat album')),
      findsOneWidget,
    );
    final resume = find.descendant(
      of: one,
      matching: find.text('Resume listening'),
    );
    await tester.ensureVisible(resume);
    await tester.pumpAndSettle();
    await tester.tap(resume);
    await tester.pumpAndSettle();
    expect(fixture.player.albumId, 'one');
    expect(fixture.player.current!.id, historyB.id);
    expect(fixture.player.position.value, const Duration(seconds: 19));
    expect(fixture.player.mode, PlaybackMode.listLoop);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });

  testWidgets(
    'timeline replay ignores album and clearing it preserves albums',
    (tester) async {
      final fixture = (await tester.runAsync(HistoryFixture.create))!;
      final services = (await tester.runAsync(() => historyServices(fixture)))!;
      await tester.runAsync(() async {
        await fixture.player.startAlbum(albumOne);
        await fixture.player.seek(const Duration(seconds: 23));
        await fixture.player.toggle();
      });
      await tester.pumpWidget(
        BPlayerApp(
          services: services,
          initialDestination: AppDestination.history,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Timeline'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resume listening'));
      await tester.pumpAndSettle();
      expect(fixture.player.albumId, isNull);
      expect(fixture.player.queue.single.toJson(), historyA.toJson());
      expect(fixture.player.position.value, const Duration(seconds: 23));
      await tester.tap(find.text('Clear history').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Clear history'));
      await tester.pumpAndSettle();
      expect(services.history!.timeline, isEmpty);
      expect(services.history!.albums, hasLength(1));
      expect(services.library.albums, hasLength(3));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    },
  );

  for (final locale in ['en', 'zh']) {
    for (final size in [
      const Size(390, 844),
      const Size(360, 800),
      const Size(700, 900),
      const Size(1280, 800),
    ]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('history fits $locale $size at $scale text', (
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
          final fixture = (await tester.runAsync(HistoryFixture.create))!;
          final services = (await tester.runAsync(
            () => historyServices(fixture),
          ))!;
          await tester.runAsync(() async {
            await fixture.repository.recordPlayback(
              track: historyA,
              position: const Duration(seconds: 19),
              playedAt: fixture.now,
              albumId: 'one',
              albumTitle: 'One',
            );
            await services.settings.setLanguage(locale);
          });
          await tester.pumpWidget(
            BPlayerApp(
              services: services,
              initialDestination: AppDestination.history,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.text(locale == 'zh' ? '收听历史' : 'Listening history'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await tester.tap(find.text(locale == 'zh' ? '时间线' : 'Timeline'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(services.close);
        });
      }
    }
  }
}
