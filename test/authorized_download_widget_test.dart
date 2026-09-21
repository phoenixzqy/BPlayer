import 'dart:io';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/downloads/download_view.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/fakes.dart';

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
        final downloads = DownloadController(
          MemoryLibrary(),
          FakeResolver(),
          Directory('.scratch/widget-downloads'),
        );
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
        expect(find.text(l10n.offlineAlbumItems(2)), findsOneWidget);
        expect(tester.takeException(), isNull);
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
}
