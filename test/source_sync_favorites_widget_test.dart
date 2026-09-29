import 'dart:io';
import 'package:bplayer/core/album_source.dart';
import 'package:bplayer/core/catalog.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/discovery/discovery_view.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:bplayer/features/following/following_view.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/library/library_view.dart';
import 'package:bplayer/features/library/source_sync_dialog.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'favorite_creators_test.dart' show FavoriteFixture;
import 'source_sync_test.dart'
    show SyncCatalog, chapter, imported, baseline, source;
import 'support/fakes.dart';
import 'support/following_fixture.dart';

class SyncMemoryLibrary extends MemoryLibrary implements SourceSyncRepository {
  @override
  Future<void> applySourceSync(Album expected, Album replacement) async {
    if (albums[expected.id] == null ||
        albumSnapshot(albums[expected.id]!) != albumSnapshot(expected)) {
      throw const AppFailure.localized(MessageKey.sourceSyncConflict);
    }
    await saveAlbum(replacement);
  }
}

Widget localized(Widget child, {String locale = 'en', double scale = 2}) =>
    MaterialApp(
      locale: Locale(locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(body: child),
    );

void main() {
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  for (final locale in ['en', 'zh']) {
    testWidgets('active synced album shows snapshot notice at 200% ($locale)', (
      tester,
    ) async {
      viewport(tester, const Size(360, 800));
      final repo = SyncMemoryLibrary();
      final original = imported([chapter(1), chapter(2)]);
      await repo.saveAlbum(original);
      final library = LibraryController(repo, FakePicker());
      final player = PlayerController(FakeEngine(), FakeResolver(), repo);
      final downloads = DownloadController(
        repo,
        FakeResolver(),
        Directory('build/source-sync-widget-unused'),
      );
      library.onSourceSyncApplied = player.retainAlbumSnapshot;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        library.dispose();
        downloads.dispose();
        await player.shutdown();
        player.dispose();
      });
      await library.load();
      library.select(original);
      await player.startAlbum(original, at: 1);
      await library.applySourceSync(
        SourceSyncPreview(original, baseline([chapter(1), chapter(3)])),
        removeMissing: true,
      );
      await tester.pumpWidget(
        localized(
          SizedBox(
            height: 560,
            child: LibraryView(
              library: library,
              player: player,
              downloads: downloads,
              onDiscover: () {},
            ),
          ),
          locale: locale,
        ),
      );
      await tester.pumpAndSettle();
      final notice = locale == 'en'
          ? 'Playing the previous snapshot. Start this album again to use changes.'
          : '正在播放原有快照。重新播放此专辑以使用更新。';
      expect(find.text(notice), findsOneWidget);
      expect(player.current!.cid, 2);
      expect(tester.takeException(), isNull);
      await player.startAlbum(library.selected!);
      await tester.pumpAndSettle();
      expect(find.text(notice), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [
    const Size(360, 800),
    const Size(390, 844),
    const Size(700, 900),
    const Size(1280, 800),
  ]) {
    for (final locale in ['en', 'zh']) {
      testWidgets(
        '$locale local favorites fit $size at 200% with local removal',
        (tester) async {
          viewport(tester, size);
          final account = FixtureAccount();
          final provider = FollowingFixtureCatalog();
          final favorites = FavoriteFixture();
          final controller = FollowingController(
            following: provider,
            creators: provider,
            account: account,
            favorites: favorites,
          );
          addTearDown(controller.dispose);
          addTearDown(account.dispose);
          await controller.loadFollowing();
          final creator = controller.followed.first;
          await controller.toggleFavorite(creator);
          await controller.showFavorites(true);
          await tester.pumpWidget(
            localized(
              FollowingView(
                controller: controller,
                onAccount: () {},
                onVideo: (_) {},
                onCollection: (_) {},
              ),
              locale: locale,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.scrollUntilVisible(
            find.widgetWithText(ListTile, creator.name),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final tooltip = locale == 'en' ? 'Remove local favorite' : '取消本地收藏';
          await tester.tap(find.byTooltip(tooltip));
          await tester.pumpAndSettle();
          expect(favorites.entries, isEmpty);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        '$locale source-sync preview fits $size at 200% and cancel is inert',
        (tester) async {
          viewport(tester, size);
          final repo = SyncMemoryLibrary();
          final a = chapter(
            1,
            title: 'A very long audiobook chapter · 很长的有声读物章节',
          );
          final b = chapter(2);
          final album = imported([a, b]);
          await repo.saveAlbum(album);
          final controller = LibraryController(repo, FakePicker());
          addTearDown(controller.dispose);
          final preview = SourceSyncPreview(
            album,
            baseline([
              chapter(1, title: 'Updated metadata · 更新的章节名称'),
              chapter(3),
            ], title: 'New source album · 来源专辑标题'),
          );
          await tester.pumpWidget(
            localized(
              Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      previewAlbumSource(context, controller, preview),
                  child: const Text('Open fixture'),
                ),
              ),
              locale: locale,
            ),
          );
          await tester.tap(find.text('Open fixture'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(AlertDialog), findsOneWidget);
          final cancel = locale == 'en' ? 'Cancel' : '取消';
          await tester.tap(find.widgetWithText(TextButton, cancel));
          await tester.pumpAndSettle();
          expect(albumSnapshot(repo.albums[album.id]!), albumSnapshot(album));
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'source-sync apply keeps missing chapters by default and advances baseline',
    (tester) async {
      viewport(tester, const Size(390, 844));
      final repo = SyncMemoryLibrary();
      final album = imported([chapter(1), chapter(2)]);
      await repo.saveAlbum(album);
      final controller = LibraryController(repo, FakePicker());
      addTearDown(controller.dispose);
      await controller.load();
      controller.select(album);
      final preview = SourceSyncPreview(
        album,
        baseline([chapter(1), chapter(3)]),
      );
      await tester.pumpWidget(
        localized(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => previewAlbumSource(context, controller, preview),
              child: const Text('Open fixture'),
            ),
          ),
          scale: 1,
        ),
      );
      await tester.tap(find.text('Open fixture'));
      await tester.pumpAndSettle();
      final checkboxes = tester.widgetList<CheckboxListTile>(
        find.byType(CheckboxListTile),
      );
      expect(checkboxes.every((tile) => tile.value == false), isTrue);
      await tester.tap(find.widgetWithText(FilledButton, 'Apply source sync'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(controller.selected!.tracks.map((t) => t.cid), [1, 2, 3]);
      expect(repo.albums[album.id]!.provenance!.tracks.map((t) => t.cid), [
        1,
        3,
      ]);
    },
  );

  testWidgets(
    'source title prefills editable import name; selected subset retains full baseline',
    (tester) async {
      viewport(tester, const Size(390, 844));
      final catalog = SyncCatalog(
        SourcePreview(
          [chapter(1), chapter(2)],
          title: 'Detected source album',
          source: source,
          isComplete: true,
        ),
      );
      final discovery = DiscoveryController(live: catalog);
      final repository = SyncMemoryLibrary();
      final library = LibraryController(repository, FakePicker());
      addTearDown(discovery.dispose);
      addTearDown(library.dispose);
      await discovery.import('source');
      discovery.toggle(chapter(2).id, false);
      await tester.pumpWidget(
        localized(
          DiscoveryView(
            discovery: discovery,
            library: library,
            onImported: () {},
          ),
          scale: 1,
        ),
      );
      await tester.scrollUntilVisible(
        find.widgetWithText(FilledButton, 'New album'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'New album'));
      await tester.pumpAndSettle();
      final name = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(
        tester.widget<TextField>(name).controller!.text,
        'Detected source album',
      );
      await tester.enterText(name, 'My edited album');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(FilledButton),
        ),
      );
      await tester.pumpAndSettle();
      final imported = library.albums.singleWhere((a) => !a.isLike);
      expect(imported.title, 'My edited album');
      expect(imported.tracks, hasLength(1));
      expect(imported.provenance!.tracks, hasLength(2));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'signed-out favorites are reachable without restoring former following pages',
    (tester) async {
      viewport(tester, const Size(390, 844));
      final account = FixtureAccount();
      final provider = FollowingFixtureCatalog();
      final favorites = FavoriteFixture();
      final controller = FollowingController(
        following: provider,
        creators: provider,
        account: account,
        favorites: favorites,
      );
      addTearDown(controller.dispose);
      addTearDown(account.dispose);
      await controller.loadFollowing();
      await controller.toggleFavorite(controller.followed.first);
      account.change(false);
      await tester.pumpWidget(
        localized(
          FollowingView(
            controller: controller,
            onAccount: () {},
            onVideo: (_) {},
            onCollection: (_) {},
          ),
          scale: 1,
        ),
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'Local favorites'));
      await tester.pumpAndSettle();
      expect(controller.followed, isEmpty);
      expect(controller.filteredCreators, hasLength(1));
      expect(provider.followingPages, [1]);
      expect(tester.takeException(), isNull);
    },
  );
}
