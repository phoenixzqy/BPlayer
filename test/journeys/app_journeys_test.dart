@Tags(['journey'])
library;

import 'package:bplayer/shared/widgets/tide_navigation_rail.dart';
import 'package:bplayer/shared/widgets/tide_bottom_navigation.dart';

import 'dart:io';

import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/core/history.dart';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/preferences.dart';
import 'package:bplayer/core/session.dart';
import 'package:bplayer/features/backup/backup_view.dart';
import 'package:bplayer/features/discovery/discovery_view.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/downloads/download_view.dart';
import 'package:bplayer/features/following/following_view.dart';
import 'package:bplayer/features/history/history_view.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/features/player/player_queue.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/features/session/session_view.dart';
import 'package:bplayer/shared/widgets/common.dart';
import 'package:bplayer/shared/widgets/media_tiles.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'journey_fixture.dart';

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Finder _in(Type type, Finder target) =>
    find.descendant(of: find.byType(type), matching: target);

Future<void> _preview(Journey j) async {
  await j.navigate(j.l10n.discover);
  await j.tester.enterText(_field(j.l10n.searchSource), 'BV1xx411c7mD');
  await j.tap(find.byTooltip(j.l10n.search));
  expect(find.text(j.l10n.backToSearchResults), findsOneWidget);
}

Future<void> _rename(Journey j, String name) async {
  await j.tap(find.byTooltip(j.l10n.albumOptions));
  await j.tap(find.text(j.l10n.renameAlbum));
  await j.saveName(name);
  await j.until(
    () => j.services.library.selected?.title == name,
    'renamed album',
  );
}

void main() {
  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    final viewport = size.width < 600 ? 'compact' : 'desktop';

    testWidgets(
      '$viewport discovery: empty/error/retry, pagination, preview, selective import and back',
      (tester) async {
        final j = await Journey.launch(tester, size);
        await j.navigate(j.l10n.discover);
        final query = _field(j.l10n.searchSource);
        await tester.enterText(query, 'nothing');
        await j.tap(find.byTooltip(j.l10n.search));
        expect(j.services.discovery.searched, isTrue);
        expect(j.services.discovery.results, isEmpty);
        expect(find.byType(MediaTile), findsNothing);

        j.catalog.searchFailures = 1;
        await tester.enterText(query, 'quiet stories');
        await j.tap(find.byTooltip(j.l10n.search));
        expect(j.services.discovery.errorMessage, isNotNull);
        expect(find.text(j.l10n.providerUnavailable), findsOneWidget);
        await j.tap(find.byTooltip(j.l10n.search));
        expect(find.text(j.l10n.providerUnavailable), findsNothing);
        expect(find.text(journeyChapters.first.title), findsOneWidget);
        final results = find.byKey(const PageStorageKey('discovery-search'));
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: tester.getCenter(results),
            scrollDelta: const Offset(0, 160),
          ),
        );
        await j.until(
          () => j.services.discovery.results.length == 2,
          'next search page after scrolling',
        );
        expect(j.catalog.searches, [
          ('nothing', 1),
          ('quiet stories', 1),
          ('quiet stories', 1),
          ('quiet stories', 2),
        ]);
        expect(j.services.discovery.results, hasLength(2));

        final preview = find.byKey(
          ValueKey('preview-audio-${journeyChapters.first.id}'),
        );
        final resultsScroll = find.descendant(
          of: results,
          matching: find.byType(Scrollable),
        );
        tester.state<ScrollableState>(resultsScroll).position.jumpTo(0);
        await j.settle();
        await j.reveal(preview, resultsScroll, 150);
        await j.tap(preview);
        await j.until(
          () => j.services.player.isPlaying,
          'discovery preview playback',
        );
        expect(j.services.player.previewing, isTrue);
        expect(j.regularAlbums, isEmpty);
        await j.navigate(j.l10n.history);
        await j.until(
          () => !j.services.history!.loading,
          'preview history check',
        );
        expect(j.services.history!.timeline, isEmpty);
        expect(j.services.history!.albums, isEmpty);
        await j.navigate(j.l10n.discover);
        expect(find.text(journeyChapters[1].title), findsOneWidget);
        await j.tap(find.text(journeyChapters.first.title).first);
        final secondChoice = _in(
          DiscoveryView,
          find.widgetWithText(MediaTile, journeyChapters[1].title),
        );
        await j.reveal(
          secondChoice,
          _in(DiscoveryView, find.byType(Scrollable)).first,
          150,
        );
        await j.tap(
          find.descendant(of: secondChoice, matching: find.byType(Checkbox)),
        );
        final import = find.widgetWithText(FilledButton, j.l10n.newAlbum);
        await j.reveal(
          import,
          _in(DiscoveryView, find.byType(Scrollable)).first,
          -150,
        );
        await j.tap(import);
        await j.saveName('Selected journey');
        await j.until(
          () => j.regularAlbums.length == 1,
          'selected import persisted',
        );
        final album = j.regularAlbums.single;
        expect(album.title, 'Selected journey');
        expect(album.tracks.map((track) => track.id), [
          journeyChapters[0].id,
          journeyChapters[2].id,
        ]);
        expect(find.text(j.l10n.playAlbum), findsOneWidget);
        await j.playAlbum();
        expect(j.services.player.previewing, isFalse);
        expect(j.services.player.albumId, album.id);
        if (size.width < 600) {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text(j.l10n.backToSearchResults), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        } else {
          await j.navigate(j.l10n.discover);
          await j.tap(find.text(j.l10n.backToSearchResults));
        }
        expect(
          tester.widget<TextField>(query).controller!.text,
          'quiet stories',
        );
        expect(j.services.player.isPlaying, isTrue);
      },
    );

    testWidgets(
      '$viewport library: create, merge, rename, drag reorder, remove chapter and cancel/confirm delete',
      (tester) async {
        final j = await Journey.launch(tester, size);
        await tester.runAsync(
          () => j.services.settings.setMediaLayout(MediaLayout.wideList),
        );
        await tester.pumpAndSettle();
        await j.tap(find.text(j.l10n.newAlbum));
        await j.saveName('My journey');
        await j.until(
          () => j.services.library.selected != null,
          'new empty album',
        );
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, j.l10n.playAlbum),
              )
              .onPressed,
          isNull,
        );
        await _preview(j);
        await j.tap(find.text(j.l10n.mergeAlbum));
        await j.tap(find.text('My journey'));
        await j.until(
          () => j.services.library.selected!.tracks.length == 3,
          'merge into existing album',
        );
        expect(j.regularAlbums, hasLength(1));
        await _rename(j, 'Renamed journey');

        final first = find.byKey(ValueKey(journeyChapters.first.id));
        final second = find.byKey(ValueKey(journeyChapters[1].id));
        final handle = find.descendant(
          of: first,
          matching: find.byType(ReorderableDragStartListener),
        );
        await tester.ensureVisible(handle);
        await tester.pumpAndSettle();
        final distance =
            tester.getCenter(second).dy - tester.getCenter(first).dy;
        final drag = await tester.startGesture(tester.getCenter(handle));
        await tester.pump(const Duration(milliseconds: 200));
        await drag.moveBy(const Offset(0, 20));
        await tester.pump();
        for (var step = 0; step < 4; step++) {
          await drag.moveBy(Offset(0, distance / 4));
          await tester.pump(const Duration(milliseconds: 100));
        }
        await drag.up();
        await j.settle();
        await j.until(
          () =>
              j.services.library.selected!.tracks.first.id ==
              journeyChapters[1].id,
          'dragged chapter order saved',
        );
        expect(j.services.library.selected!.tracks.map((track) => track.id), [
          journeyChapters[1].id,
          journeyChapters[0].id,
          journeyChapters[2].id,
        ]);
        await j.tap(
          find.descendant(
            of: first,
            matching: find.byTooltip(j.l10n.chapterOptions),
          ),
        );
        await j.tap(find.text(j.l10n.removeFromAlbum));
        await j.until(
          () => j.services.library.selected!.tracks.length == 2,
          'chapter removed',
        );
        await j.restart();
        await j.tap(find.text('Renamed journey'));
        expect(j.services.library.selected!.tracks.map((track) => track.id), [
          journeyChapters[1].id,
          journeyChapters[2].id,
        ]);
        await j.playAlbum();
        await j.tap(find.byTooltip(j.l10n.albumOptions));
        await j.tap(find.text(j.l10n.deleteAlbum));
        await j.tap(find.text(j.l10n.cancel));
        expect(j.regularAlbums, hasLength(1));
        expect(j.services.player.isPlaying, isTrue);
        await j.tap(find.byTooltip(j.l10n.albumOptions));
        await j.tap(find.text(j.l10n.deleteAlbum));
        await j.tap(find.widgetWithText(FilledButton, j.l10n.delete));
        await j.until(() => j.regularAlbums.isEmpty, 'album deletion');
        expect(j.services.player.current, isNull);
        expect(j.engine.active, isFalse);
        await j.restart();
        expect(j.regularAlbums, isEmpty);
      },
    );

    testWidgets(
      '$viewport player: transport, seek, speed, sleep, bookmarks, queue and resize without reopening audio',
      (tester) async {
        final j = await Journey.launch(tester, size);
        await j.openLegacyAlbum();
        await j.playAlbum();
        await j.openPlayer();
        await j.tap(find.byTooltip(j.l10n.forward));
        await j.until(
          () => j.engine.sought == const Duration(seconds: 15),
          'forward seek',
        );
        await j.tap(find.byTooltip(j.l10n.rewind));
        await j.until(() => j.engine.sought == Duration.zero, 'rewind seek');
        final slider = _in(PlayerView, find.byType(Slider));
        await tester.ensureVisible(slider);
        await tester.tapAt(tester.getCenter(slider));
        await j.until(() => j.engine.sought.inSeconds >= 50, 'slider seek');
        final markedPosition = j.engine.sought;
        await j.tap(find.byTooltip(j.l10n.addBookmark));
        await j.until(
          () => find.text(j.l10n.bookmarkSaved).evaluate().isNotEmpty,
          'bookmark saved notification',
        );
        await j.tap(find.byTooltip(j.l10n.forward));
        await j.until(
          () => j.engine.sought > markedPosition,
          'seek away from bookmark',
        );
        await j.tap(find.byTooltip(j.l10n.savedBookmarks));
        await j.tap(
          find
              .widgetWithText(
                ListTile,
                j.l10n.bookmarkAt(clock(markedPosition)),
              )
              .first,
        );
        await j.until(
          () => j.engine.sought == markedPosition,
          'bookmark jumps to saved position',
        );
        await j.tap(find.byTooltip(j.l10n.playbackSpeed));
        await j.tap(find.text('1.5×'));
        await j.until(
          () => j.engine.rate == 1.5,
          'speed reaches native boundary',
        );
        await j.tap(find.byTooltip(j.l10n.sleepTimer));
        await j.tap(find.text(j.l10n.minutes(5)));
        expect(j.services.player.sleepUntil, isNotNull);
        await j.tap(
          find.byTooltip(j.l10n.sleepUntil(j.services.player.sleepUntil!)),
        );
        await j.tap(find.text(j.l10n.off));
        expect(j.services.player.sleepUntil, isNull);

        await j.tap(find.byTooltip(j.l10n.nextChapter));
        await j.until(
          () => j.services.player.current?.id == 'local-2',
          'next chapter',
        );
        await j.tap(find.byTooltip(j.l10n.previousChapter));
        await j.until(
          () => j.services.player.current?.id == 'local-1',
          'previous chapter',
        );
        await j.tap(find.byKey(const ValueKey('open-player-queue')));
        await j.tap(find.byKey(const ValueKey('queue-local-3')));
        await j.until(
          () => j.services.player.current?.id == 'local-3',
          'queue selection reaches player',
        );
        final opens = j.engine.sources.length;
        final otherSize = size.width < 600
            ? const Size(1280, 800)
            : const Size(390, 844);
        tester.view.physicalSize = otherSize;
        await tester.pumpAndSettle();
        expect(find.byType(PlayerQueue), findsOneWidget);
        expect(j.services.player.isPlaying, isTrue);
        expect(j.engine.sources, hasLength(opens));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await j.until(() => !j.services.player.isPlaying, 'keyboard pause');
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await j.until(() => j.services.player.isPlaying, 'keyboard resume');
        await j.leavePlayer();
        await j.navigate(j.l10n.settings);
        expect(j.engine.sources, hasLength(opens));
        expect(j.services.player.isPlaying, isTrue);
      },
    );

    testWidgets(
      '$viewport history: playback survives restart, album resume and timeline clear preserve library',
      (tester) async {
        final j = await Journey.launch(tester, size);
        await j.openLegacyAlbum();
        await j.playAlbum();
        await j.openPlayer();
        await j.tap(find.byTooltip(j.l10n.nextChapter));
        await j.until(
          () => j.services.player.current?.id == 'local-2',
          'second chapter',
        );
        await j.services.player.setMode(PlaybackMode.listLoop);
        await j.tap(find.byTooltip(j.l10n.forward));
        await j.until(
          () => j.services.player.position.value == const Duration(seconds: 15),
          'resume position',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await j.until(
          () => !j.services.player.isPlaying,
          'paused before restart',
        );
        await j.restart();
        expect(j.services.player.current?.id, 'local-2');
        expect(j.services.player.position.value, const Duration(seconds: 15));
        expect(j.services.player.isPlaying, isFalse);
        await j.navigate(j.l10n.history);
        await j.until(
          () =>
              !j.services.history!.loading &&
              j.services.history!.albums.isNotEmpty,
          'album history loaded',
        );
        expect(
          _in(HistoryView, find.byTooltip(j.l10n.playbackMode)),
          findsNothing,
        );
        await j.tap(_in(HistoryView, find.byType(MediaTile)).first);
        await j.until(
          () => j.services.player.isPlaying,
          'history resumes album',
        );
        expect(j.services.player.current?.id, 'local-2');
        expect(j.engine.sought, const Duration(seconds: 15));
        expect(j.services.player.mode, PlaybackMode.listLoop);
        await j.tap(find.text(j.l10n.chronologicalHistory));
        await j.tap(find.text(j.l10n.clearHistory));
        await j.tap(find.text(j.l10n.cancel));
        expect(j.services.history!.timeline, isNotEmpty);
        await j.tap(find.text(j.l10n.clearHistory));
        await j.tap(find.widgetWithText(FilledButton, j.l10n.clearHistory));
        await j.until(
          () => j.services.history!.timeline.isEmpty,
          'timeline cleared',
        );
        expect(j.services.history!.albums, hasLength(1));
        await j.navigate(j.l10n.library);
        expect(j.regularAlbums.single.tracks, hasLength(3));
        expect(j.services.player.isPlaying, isTrue);
      },
    );

    testWidgets(
      '$viewport offline: selected downloads, restart, missing original playback and confirmed removal',
      (tester) async {
        final j = await Journey.launch(tester, size);
        await j.openLegacyAlbum();
        await j.tap(find.text(j.l10n.bulkOperations));
        await j.tap(find.byType(Checkbox).at(0));
        await j.tap(find.byType(Checkbox).at(1));
        await j.tap(find.byTooltip(j.l10n.bulkActions));
        await j.tap(find.text(j.l10n.downloadSelected));
        await j.until(
          () =>
              j.services.downloads.items.values
                  .where((item) => item.state == DownloadState.ready)
                  .length ==
              2,
          'selected local downloads ready',
        );
        expect(j.services.downloads.items.keys, ['local-1', 'local-2']);
        await j.navigate(j.l10n.offline);
        await j.tap(_in(DownloadView, find.text(Journey.legacyAlbumTitle)));
        expect(find.text('Local chapter 3'), findsNothing);
        await tester.runAsync(() => File(j.legacyTracks.first.source).delete());
        await j.restart();
        await j.navigate(j.l10n.offline);
        await j.tap(_in(DownloadView, find.text(Journey.legacyAlbumTitle)));
        await j.tap(_in(DownloadView, find.text('Local chapter 1')));
        await j.until(
          () => j.services.player.isPlaying,
          'offline playback without original',
        );
        expect(j.services.player.playbackLocation, PlaybackLocation.offline);
        expect(j.engine.opened!.uri, contains('offline'));
        await j.navigate(j.l10n.library);
        await j.tap(find.text(Journey.legacyAlbumTitle).first);
        await j.tap(find.text('Local chapter 3'));
        await j.until(
          () => j.services.player.current?.id == 'local-3',
          'switch away from saved copy',
        );
        await j.navigate(j.l10n.offline);
        if (find.text('Local chapter 1').evaluate().isEmpty) {
          await j.tap(_in(DownloadView, find.text(Journey.legacyAlbumTitle)));
        }
        await j.tap(find.byTooltip(j.l10n.removeDownload).first);
        await j.tap(find.text(j.l10n.cancel));
        expect(j.services.downloads.items, hasLength(2));
        await j.tap(find.byTooltip(j.l10n.removeDownload).first);
        await j.tap(find.widgetWithText(FilledButton, j.l10n.removeDownload));
        await j.until(
          () => j.services.downloads.items.length == 1,
          'remove one downloaded copy',
        );
        expect(j.services.downloads.items.containsKey('local-2'), isTrue);
        await j.tap(_in(DownloadView, find.byTooltip(j.l10n.offline)));
        await j.tap(find.text(j.l10n.clearAllDownloads));
        await j.tap(
          find.widgetWithText(FilledButton, j.l10n.clearAllDownloads),
        );
        await j.until(
          () => j.services.downloads.items.isEmpty,
          'all downloaded copies removed',
        );
        expect(j.regularAlbums.single.tracks, hasLength(3));
        await j.restart();
        expect(j.services.downloads.items, isEmpty);
        expect(j.regularAlbums.single.tracks, hasLength(3));
      },
    );

    testWidgets(
      '$viewport recovery: missing audio fails visibly, then selected download retry and playback succeed',
      (tester) async {
        final j = await Journey.launch(tester, size);
        await j.openLegacyAlbum();
        final source = File(j.legacyTracks.first.source);
        final hidden = await tester.runAsync(
          () => source.rename('${source.path}.held'),
        );
        await j.tap(find.text(j.l10n.playAlbum));
        await j.until(
          () => j.services.player.errorMessage != null,
          'missing local playback error',
        );
        expect(j.services.player.isPlaying, isFalse);
        await j.tap(find.text(j.l10n.downloadAlbum));
        await j.until(
          () =>
              !j.services.downloads.busy &&
              j.services.downloads.items.length == 3,
          'failed and successful downloads settled',
        );
        expect(
          j.services.downloads.items['local-1']!.state,
          DownloadState.failed,
        );
        expect(
          j.services.downloads.items['local-2']!.state,
          DownloadState.ready,
        );
        await j.navigate(j.l10n.offline);
        await j.tap(_in(DownloadView, find.text(Journey.legacyAlbumTitle)));
        expect(
          _in(DownloadView, find.text(j.l10n.localFileMissing)),
          findsOneWidget,
        );
        await tester.runAsync(() => hidden!.rename(source.path));
        await j.tap(find.text(j.l10n.bulkOperations));
        await j.tap(find.byType(Checkbox).first);
        await j.tap(find.byTooltip(j.l10n.bulkActions));
        await j.tap(find.text(j.l10n.resumeSelectedDownloads));
        await j.until(
          () => j.services.downloads.items.values.every(
            (item) => item.state == DownloadState.ready,
          ),
          'explicit selected retry completes',
        );
        expect(
          _in(DownloadView, find.text(j.l10n.localFileMissing)),
          findsNothing,
        );
        await j.tap(_in(DownloadView, find.text('Local chapter 1')));
        await j.until(
          () => j.services.player.isPlaying,
          'recovered offline playback',
        );
        expect(j.services.player.errorMessage, isNull);
        expect(j.services.player.playbackLocation, PlaybackLocation.offline);
        expect(j.regularAlbums.single.tracks, hasLength(3));
      },
    );

    testWidgets(
      '$viewport account: QR expiry/retry, logout stops playback, isolated account and return',
      (tester) async {
        final j = await Journey.launch(tester, size, signedIn: false);
        expect(find.byType(BPlayerApp), findsNothing);
        j.gateway.nextPoll = LoginState.expired;
        await j.tap(find.text(j.l10n.newQr));
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(find.text(j.l10n.qrExpired), findsOneWidget);
        expect(j.runtime.services, isNull);
        j.gateway.nextPoll = LoginState.signedIn;
        await j.login();
        expect(j.gateway.challenges, 2);
        await j.openLegacyAlbum();
        await _rename(j, 'Account one album');
        await j.playAlbum();
        final firstEngine = j.engine;
        await j.navigate(j.l10n.settings);
        await j.reveal(
          find.text(j.l10n.logout),
          _in(SessionView, find.byType(Scrollable)).first,
          200,
        );
        await j.tap(find.text(j.l10n.logout));
        await j.until(
          () => j.runtime.services == null && !firstEngine.active,
          'logout closes workspace and audio',
        );
        expect(find.text('Account one album'), findsNothing);
        expect(find.byType(TideBottomNavigation), findsNothing);
        expect(find.byType(TideNavigationRail), findsNothing);
        j.gateway.nextAccount = '2';
        await j.login();
        expect(j.regularAlbums, isEmpty);
        expect(j.services.player.current, isNull);
        expect(j.services.downloads.items, isEmpty);
        await j.navigate(j.l10n.settings);
        await j.reveal(
          find.text(j.l10n.logout),
          _in(SessionView, find.byType(Scrollable)).first,
          200,
        );
        await j.tap(find.text(j.l10n.logout));
        await j.until(() => j.runtime.services == null, 'second logout');
        j.gateway.nextAccount = '1';
        await j.login();
        expect(find.text('Account one album'), findsOneWidget);
        expect(j.regularAlbums, hasLength(1));
        expect(j.services.player.isPlaying, isFalse);
      },
    );

    testWidgets(
      '$viewport settings: theme and language apply across pages and survive restart',
      (tester) async {
        final j = await Journey.launch(tester, size);
        await j.openLegacyAlbum();
        await j.navigate(j.l10n.settings);
        await j.tap(find.byType(DropdownButtonFormField<AppBrightness>));
        await j.tap(find.text(j.l10n.themeDark).last);
        await j.until(
          () => j.services.settings.brightness == AppBrightness.dark,
          'dark theme persisted',
        );
        await j.reveal(
          find.byType(DropdownButtonFormField<String>),
          _in(SessionView, find.byType(Scrollable)).first,
          -200,
        );
        await j.tap(find.byType(DropdownButtonFormField<String>));
        await j.tap(find.text(j.l10n.chinese).last);
        await j.until(
          () => j.services.settings.locale.languageCode == 'zh',
          'Chinese applied',
        );
        await j.reveal(
          find.text(j.l10n.settingsHeading),
          _in(SessionView, find.byType(Scrollable)).first,
          -200,
        );
        expect(find.text(j.l10n.settingsHeading), findsOneWidget);
        await j.navigate(j.l10n.library);
        expect(j.regularAlbums.single.title, 'My local listening');
        await j.restart();
        expect(j.services.settings.locale.languageCode, 'zh');
        expect(j.services.settings.brightness, AppBrightness.dark);
        expect(
          Theme.of(tester.element(find.byType(AppShell))).brightness,
          Brightness.dark,
        );
        await j.navigate(j.l10n.offline);
        expect(find.text(j.l10n.storageHeading), findsOneWidget);
        await j.navigate(j.l10n.settings);
        await j.tap(find.byType(DropdownButtonFormField<String>));
        await j.tap(find.text(j.l10n.english).last);
        await j.until(
          () => j.services.settings.locale.languageCode == 'en',
          'English restored',
        );
        await j.reveal(
          find.text(j.l10n.settingsHeading),
          _in(SessionView, find.byType(Scrollable)).first,
          -200,
        );
        expect(find.text(j.l10n.settingsHeading), findsOneWidget);
      },
    );

    testWidgets(
      '$viewport following and search collections: sync, favorite and creator import',
      (tester) async {
        final j = await Journey.launch(tester, size);
        await j.navigate(j.l10n.discover);
        await j.tap(find.byKey(const ValueKey('discovery-following-tab')));
        await j.until(
          () => j.services.following!.followingLoaded,
          'initial sync',
        );
        expect(j.creators.followingPages, [1]);
        await j.tap(find.text('Reader 1 · 原创有声读物'));
        await j.tap(find.byTooltip(j.l10n.favoriteAdd));
        await j.until(
          () => j.services.following!.isFavorite('1'),
          'creator favorite saved',
        );
        await j.tap(find.byKey(const ValueKey('follow-creator')));
        expect(j.creators.relationWrites, [('1', true)]);
        await j.tap(find.byKey(const ValueKey('unfollow-creator')));
        await j.tap(find.text(j.l10n.cancel));
        expect(j.creators.relationWrites, [('1', true)]);
        await j.tap(find.byKey(const ValueKey('unfollow-creator')));
        await j.tap(find.widgetWithText(FilledButton, j.l10n.unfollowCreator));
        expect(j.creators.relationWrites, [('1', true), ('1', false)]);
        expect(j.services.following!.isFavorite('1'), isTrue);
        final video = _in(
          FollowingView,
          find.text('Narrated chapter 1-1 · 原创章节'),
        );
        await tester.scrollUntilVisible(
          video,
          150,
          scrollable: _in(FollowingView, find.byType(Scrollable)).first,
        );
        await j.tap(
          _in(FollowingView, find.byTooltip(j.l10n.previewAudio)).first,
        );
        expect(j.services.player.mediaMode, MediaMode.audio);
        expect(video, findsOneWidget);
        await j.tap(
          _in(FollowingView, find.byTooltip(j.l10n.previewVideo)).first,
        );
        await j.until(
          () =>
              j.services.player.isPlaying &&
              j.services.player.mediaMode == MediaMode.video,
          'following video playback',
        );
        expect(find.byKey(const ValueKey('video-fullscreen')), findsOneWidget);
        await j.leavePlayer();
        await j.tap(video);
        expect(j.catalog.previews, ['BV1xx411c7mD']);
        await j.tap(find.widgetWithText(FilledButton, j.l10n.newAlbum));
        await j.saveName('Creator import');
        await j.until(() => j.regularAlbums.isNotEmpty, 'creator import');
        expect(j.regularAlbums.single.tracks, hasLength(3));
        await j.navigate(j.l10n.discover);
        await j.tap(find.text(j.l10n.backToSearchResults));
        expect(j.services.following!.selected?.id, '1');
        await j.tap(find.byKey(const ValueKey('discovery-search-tab')));
        await tester.enterText(_field(j.l10n.searchSource), '1');
        await j.tap(find.byTooltip(j.l10n.search));
        await j.tap(find.byTooltip(j.l10n.collectionSearch));
        expect(j.catalog.collectionQueries, ['1']);
        final playlist = find.text('Journey playlist');
        await tester.scrollUntilVisible(
          playlist,
          150,
          scrollable: _in(DiscoveryView, find.byType(Scrollable)).first,
        );
        await j.tap(playlist);
        expect(j.catalog.previews.last, contains('/lists/42'));
        await j.tap(find.text(j.l10n.backToSearchResults));
        expect(j.services.discovery.collectionResults, hasLength(1));
        await j.restart();
        await j.navigate(j.l10n.discover);
        await j.tap(find.byKey(const ValueKey('discovery-following-tab')));
        await j.tap(find.widgetWithText(ChoiceChip, j.l10n.favoriteCreators));
        await j.until(
          () => j.services.following!.isFavorite('1'),
          'favorite survives restart',
        );
        expect(find.text('Reader 1 · 原创有声读物'), findsOneWidget);
      },
    );

    testWidgets(
      '$viewport backup: export, cancelled restore, schedule/cancel and restore on restart',
      (tester) async {
        final j = await Journey.launch(tester, size);
        await j.openLegacyAlbum();
        await _rename(j, 'Before backup');
        await j.navigate(j.l10n.settings);
        await j.tap(find.text(j.l10n.backupHeading));
        expect(find.byType(BackupView), findsOneWidget);
        await j.tap(find.text(j.l10n.backupExport));
        await j.until(
          () => j.backupFiles.saved != null && !j.services.backup!.busy,
          'real JSON backup exported',
        );
        expect(j.backupFiles.saved!.preview.albums, 2);
        expect(j.backupFiles.saved!.preview.chapters, 3);
        await j.tap(find.text(j.l10n.backupImport));
        await j.until(
          () => find.byType(AlertDialog).evaluate().isNotEmpty,
          'backup restore preview',
        );
        await j.tap(find.text(j.l10n.cancel));
        expect(j.services.backup!.pendingRestore, isFalse);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await j.navigate(j.l10n.library);
        await _rename(j, 'After backup');
        await j.navigate(j.l10n.settings);
        await j.tap(find.text(j.l10n.backupHeading));
        await j.tap(find.text(j.l10n.backupImport));
        await j.tap(find.text(j.l10n.backupScheduleRestore));
        await j.until(
          () => j.services.backup!.pendingRestore,
          'restore staged',
        );
        expect(j.regularAlbums.single.title, 'After backup');
        await j.tap(find.text(j.l10n.backupCancelRestore));
        await j.until(
          () => !j.services.backup!.pendingRestore,
          'scheduled restore cancelled',
        );
        await j.tap(find.text(j.l10n.backupImport));
        await j.tap(find.text(j.l10n.backupScheduleRestore));
        await j.until(
          () => j.services.backup!.pendingRestore,
          'restore restaged',
        );
        await j.restart();
        expect(j.regularAlbums.single.title, 'Before backup');
        expect(j.regularAlbums.single.tracks, hasLength(3));
        expect(find.text('After backup'), findsNothing);
      },
    );

    testWidgets(
      '$viewport video preview: fullscreen/back and navigation retain one surface without history',
      (tester) async {
        final j = await Journey.launch(tester, size);
        await _preview(j);
        await j.tap(
          find
              .byKey(ValueKey('preview-video-${journeyChapters.first.id}'))
              .first,
        );
        await j.until(
          () =>
              j.services.player.isPlaying &&
              j.services.player.mediaMode == MediaMode.video,
          'video preview',
        );
        expect(find.byKey(const ValueKey('video-fullscreen')), findsOneWidget);
        await j.tap(find.byKey(const ValueKey('video-fullscreen')));
        expect(j.videoOutput.enters, 1);
        expect(j.services.player.videoFullscreen.value, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(j.videoOutput.exits, 1);
        expect(j.services.player.isPlaying, isTrue);
        expect(j.videoOutput.maxSurfaces, 1);
        await j.leavePlayer();
        await j.navigate(j.l10n.history);
        await j.until(
          () => !j.services.history!.loading,
          'video preview history',
        );
        expect(j.services.history!.timeline, isEmpty);
        expect(j.services.history!.albums, isEmpty);
        expect(j.regularAlbums, isEmpty);
      },
    );
  }
}
