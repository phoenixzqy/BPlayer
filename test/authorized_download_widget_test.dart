import 'dart:io';

import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/downloads/download_view.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

class _ProgressDownloadController extends DownloadController {
  _ProgressDownloadController()
    : super(
        MemoryLibrary(),
        FakeResolver(),
        Directory('.scratch/widget-downloads'),
      );

  int completed = 30;

  @override
  int get batchCompletedCount => completed;

  @override
  int get batchTotalCount => 100;

  @override
  bool get batchInProgress => true;

  void publishCompleted(int value) {
    completed = value;
    notifyListeners();
  }
}

void main() {
  for (final width in [360.0, 390.0, 700.0, 1280.0]) {
    for (final language in ['en', 'zh']) {
      testWidgets('audio-only downloads fit $width/$language at 200% text', (
        tester,
      ) async {
        tester.view.physicalSize = Size(
          width,
          width == 390
              ? 844
              : width == 700
              ? 900
              : 800,
        );
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final downloads = _ProgressDownloadController();
        addTearDown(downloads.dispose);
        final library = LibraryController(MemoryLibrary(), FakePicker());
        addTearDown(library.dispose);
        const denied = Track(
          id: 'denied',
          title: '未获准下载的章节 — Download permission not granted',
          kind: SourceKind.bilibili,
          source: 'BV1xx411c7mD',
          cid: 1,
        );
        const saved = Track(
          id: 'saved',
          title: '已保存音频 — Saved audio chapter',
          kind: SourceKind.bilibili,
          source: 'BV1xx411c7mD',
          cid: 2,
        );
        downloads.items.addAll({
          denied.id: const DownloadItem(
            denied,
            DownloadState.failed,
            errorMessage: AppMessage(MessageKey.bilibiliDownloadNotPermitted),
          ),
          saved.id: const DownloadItem(saved, DownloadState.ready, bytes: 1024),
        });
        library.albums = const [
          Album(
            id: 'downloads',
            title: '离线专辑 — Offline album',
            tracks: [denied, saved],
          ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: Scaffold(
              body: DownloadView(downloads: downloads, library: library),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(DownloadView)),
        );
        expect(find.text('离线专辑 — Offline album'), findsOneWidget);
        expect(
          find.text(l10n.offlineAlbumSummary(2, 1024 / 1024 / 1024)),
          findsOneWidget,
        );
        expect(
          find.text(l10n.downloadStorageUsed(1024 / 1024 / 1024)),
          findsOneWidget,
        );
        expect(find.text(l10n.downloadBatchProgress(30, 100)), findsOneWidget);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .value,
          0.3,
        );
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
        await tester.pumpAndSettle();
        await tester.tap(find.text('离线专辑 — Offline album'));
        await tester.pumpAndSettle();
        expect(find.text(denied.title), findsOneWidget);
        expect(find.text(l10n.bilibiliDownloadNotPermitted), findsOneWidget);
        await tester.scrollUntilVisible(find.text(saved.title), 200);
        expect(find.text(saved.title), findsOneWidget);
        final remove = find
            .widgetWithIcon(IconButton, Icons.delete_outline)
            .last;
        await tester.scrollUntilVisible(remove, 100);
        expect(tester.widget<IconButton>(remove).onPressed, isNotNull);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'batch progress is one live semantic region and publishes updates',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final downloads = _ProgressDownloadController();
      addTearDown(downloads.dispose);
      final library = LibraryController(MemoryLibrary(), FakePicker());
      addTearDown(library.dispose);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DownloadView(downloads: downloads, library: library),
          ),
        ),
      );
      final context = tester.element(find.byType(DownloadView));
      final initialLabel = context.l10n.downloadBatchProgress(30, 100);
      final initialNode = tester.getSemantics(
        find.byKey(const ValueKey('download-batch-progress')),
      );
      final initialData = initialNode.getSemanticsData();
      expect(initialData.label, initialLabel);
      expect(initialData.value, '30%');
      expect(initialData.flagsCollection.isLiveRegion, isTrue);
      expect(initialNode.childrenCount, 0);

      downloads.publishCompleted(31);
      await tester.pump();
      final updatedLabel = context.l10n.downloadBatchProgress(31, 100);
      final updatedNode = tester.getSemantics(
        find.byKey(const ValueKey('download-batch-progress')),
      );
      final updatedData = updatedNode.getSemanticsData();
      expect(updatedData.label, updatedLabel);
      expect(updatedData.label, isNot(initialLabel));
      expect(updatedData.value, '31%');
      expect(updatedData.flagsCollection.isLiveRegion, isTrue);
      expect(updatedNode.childrenCount, 0);
      semantics.dispose();
    },
  );

  testWidgets('Offline bulk mode removes selected copies together', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = MemoryLibrary();
    final downloads = DownloadController(
      repository,
      FakeResolver(),
      Directory('.scratch/widget-bulk-downloads'),
    );
    final library = LibraryController(repository, FakePicker());
    addTearDown(downloads.dispose);
    addTearDown(library.dispose);
    const tracks = [
      Track(
        id: 'saved-1',
        title: 'Saved chapter one',
        kind: SourceKind.bilibili,
        source: 'BV1xx411c7mD',
        cid: 1,
      ),
      Track(
        id: 'saved-2',
        title: 'Saved chapter two',
        kind: SourceKind.bilibili,
        source: 'BV1xx411c7mD',
        cid: 2,
      ),
    ];
    downloads.items.addAll({
      for (final track in tracks)
        track.id: DownloadItem(track, DownloadState.ready, bytes: 1024),
    });
    library.albums = const [
      Album(id: 'saved-album', title: 'Saved album', tracks: tracks),
    ];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadView(downloads: downloads, library: library),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saved album'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bulk operations'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select all'));
    await tester.pump();
    expect(find.text('2 selected chapters'), findsOneWidget);
    await tester.tap(find.byTooltip('Actions for selected chapters'));
    await tester.pumpAndSettle();
    expect(find.text('Resume selected downloads'), findsOneWidget);
    expect(find.text('Pause selected downloads'), findsOneWidget);
    await tester.tap(find.text('Remove selected downloads'));
    await tester.pumpAndSettle();
    expect(
      find.text('Remove the offline copies for 2 selected chapters?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Remove download'));
    await tester.pumpAndSettle();
    expect(downloads.items, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Offline clear all removes files but keeps Library albums', (
    tester,
  ) async {
    final repository = MemoryLibrary();
    final downloads = DownloadController(
      repository,
      FakeResolver(),
      Directory('.scratch/widget-clear-downloads'),
    );
    final library = LibraryController(repository, FakePicker());
    addTearDown(downloads.dispose);
    addTearDown(library.dispose);
    const track = Track(
      id: 'clear-saved',
      title: 'Saved chapter',
      kind: SourceKind.bilibili,
      source: 'BV1xx411c7mD',
      cid: 1,
    );
    downloads.items[track.id] = const DownloadItem(
      track,
      DownloadState.ready,
      bytes: 2 * 1024 * 1024,
    );
    library.albums = const [
      Album(id: 'kept-album', title: 'Kept album', tracks: [track]),
    ];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadView(downloads: downloads, library: library),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Downloaded audio uses 2.0 MB'), findsOneWidget);
    await tester.tap(find.text('Clear all downloads'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Remove 1 downloaded audio file using 2.0 MB? Albums and chapters stay in your Library.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Clear all downloads').last);
    await tester.pumpAndSettle();
    expect(downloads.items, isEmpty);
    expect(library.albums.single.tracks, [track]);
  });
}
