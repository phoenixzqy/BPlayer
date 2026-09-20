import 'dart:io';
import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/downloads/download_view.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:bplayer/features/settings/settings_controller.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:bplayer/infrastructure/artwork/bilibili_artwork.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:bplayer/shared/widgets/common.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/fakes.dart';

AppServices fixture({SettingsController? settings, BilibiliArtwork? artwork}) {
  final repo = MemoryLibrary();
  final resolver = FakeResolver();
  return AppServices(
    library: LibraryController(repo, FakePicker(), DemoCatalog()),
    player: PlayerController(FakeEngine(), resolver, repo),
    discovery: DiscoveryController(live: DemoCatalog(), demo: DemoCatalog()),
    downloads: DownloadController(
      repo,
      resolver,
      Directory('.scratch/widget-unused'),
    ),
    session: SessionController(
      BilibiliSession(BilibiliApi(Dio()), MemoryVault()),
    ),
    repository: repo,
    settings: settings,
    artwork: artwork,
  );
}

void main() {
  testWidgets(
    'paused authorized transfers expose accessible Resume and Remove controls',
    (tester) async {
      final services = fixture();
      services.downloads.items['paused'] = DownloadItem(
        DemoCatalog.decoderTracks.first,
        DownloadState.paused,
        bytes: 1024,
        total: 8192,
        resumable: true,
      );
      await tester.pumpWidget(
        BPlayerApp(
          services: services,
          initialDestination: AppDestination.offline,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Resume download'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.play_circle_outline),
            )
            .onPressed,
        isNotNull,
      );
      expect(find.byTooltip('Remove download'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    },
  );
  testWidgets('capture destinations select real app surfaces without network', (
    tester,
  ) async {
    for (final destination in AppDestination.values) {
      final services = fixture();
      await tester.pumpWidget(
        BPlayerApp(
          services: services,
          initialDestination: destination,
          themeMode: ThemeMode.dark,
        ),
      );
      await tester.pumpAndSettle();
      final heading = switch (destination) {
        AppDestination.library => 'A little space to listen.',
        AppDestination.discover => 'Find your next chapter',
        AppDestination.offline => 'Keep a chapter close',
        AppDestination.account => 'Account & privacy',
        AppDestination.history => 'Listening history',
        AppDestination.player => 'Now playing',
      };
      expect(find.text(heading), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    }
  });
  testWidgets('a 500-chapter album builds only visible rows', (tester) async {
    final services = fixture();
    await services.library.create(
      'Large album',
      List.generate(
        500,
        (i) => Track(
          id: 'demo:large:$i',
          title: 'Chapter $i',
          kind: SourceKind.demo,
          source: 'chapter-1.wav',
          duration: const Duration(seconds: 30),
        ),
      ),
    );
    await tester.pumpWidget(BPlayerApp(services: services));
    await tester.pumpAndSettle();
    expect(find.byType(TrackTile).evaluate().length, lessThan(30));
    expect(find.text('Chapter 499'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
  for (final size in [
    const Size(390, 844),
    const Size(360, 800),
    const Size(700, 900),
    const Size(1280, 800),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'library, album, player and navigation fit $size at $scale text',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
            tester.platformDispatcher.clearTextScaleFactorTestValue();
          });
          final services = fixture();
          await tester.pumpWidget(BPlayerApp(services: services));
          await tester.pumpAndSettle();
          expect(find.text('BPlayer'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await services.library.create(
            '我的有声书 · A very long English audiobook title',
            DemoCatalog.decoderTracks,
          );
          await tester.pumpAndSettle();
          expect(find.text('Play album'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await services.player.start(DemoCatalog.decoderTracks, 0);
          await tester.pumpAndSettle();
          if (size.width < 1040) {
            await tester.tap(find.byType(MiniPlayer));
            await tester.pumpAndSettle();
          }
          await tester.scrollUntilVisible(
            find.byTooltip('Next chapter'),
            150,
            scrollable: find
                .descendant(
                  of: find.byType(PlayerView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(find.byTooltip('Next chapter'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Discover').last);
          await tester.pumpAndSettle();
          expect(find.text('Bilibili live'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Offline').last);
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text('Ready for offline listening'),
            150,
            scrollable: find
                .descendant(
                  of: find.byType(DownloadView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(find.text('Ready for offline listening'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Account').last);
          await tester.pumpAndSettle();
          expect(find.text('Account & privacy'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(services.close);
        },
      );
    }
  }
}
