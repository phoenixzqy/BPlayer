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
  for (final size in [
    const Size(360, 800),
    const Size(390, 844),
    const Size(700, 900),
    const Size(1280, 800),
  ]) {
    for (final locale in ['en', 'zh']) {
      testWidgets('waiting download remains readable at $size/$locale/200%', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final downloads = DownloadController(
          MemoryLibrary(),
          FakeResolver(),
          Directory('/DEMO'),
        );
        final library = LibraryController(downloads.repository, FakePicker());
        addTearDown(downloads.dispose);
        addTearDown(library.dispose);
        const track = Track(
          id: 'waiting',
          title: '山间故事 · A quiet journey with a long chapter title',
          kind: SourceKind.bilibili,
          source: 'BV1xx411c7mD',
          cid: 1,
        );
        library.albums = const [
          Album(
            id: 'album',
            title: '恢复下载 · Download recovery',
            tracks: [track],
          ),
        ];
        for (final reason in DownloadWaitReason.values) {
          downloads.items[track.id] = DownloadItem(
            track,
            DownloadState.waiting,
            bytes: 1048576,
            total: 8388608,
            waitReason: reason,
            waitSeconds: 600,
            attempt: 2,
          );
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(locale),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: Scaffold(
                body: DownloadView(
                  downloads: downloads,
                  library: library,
                  initialAlbumId: 'album',
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final context = tester.element(find.byType(DownloadView));
          final label = switch (reason) {
            DownloadWaitReason.pacing => context.l10n.downloadPacing(600),
            DownloadWaitReason.retry => context.l10n.downloadRetryScheduled(
              2,
              600,
            ),
            DownloadWaitReason.cooldown => context.l10n.downloadCooldown(600),
          };
          expect(find.text(label), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      });
    }
  }
}
