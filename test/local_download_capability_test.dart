import 'dart:io';

import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/library/library_view.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

const videoExtensions = [
  '.mp4',
  '.mkv',
  '.webm',
  '.mov',
  '.avi',
  '.m4v',
  '.MP4',
];

class CountingLocalResolver extends FakeResolver {
  int calls = 0;
  @override
  Future<PlaybackSource> resolve(Track track) {
    calls++;
    return super.resolve(track);
  }
}

void main() {
  for (final extension in videoExtensions) {
    test(
      'local $extension has no audio-copy capability and fails before resolution',
      () async {
        final resolver = CountingLocalResolver();
        final controller = DownloadController(
          MemoryLibrary(),
          resolver,
          Directory('.scratch/local-capability-unused'),
        );
        addTearDown(controller.dispose);
        final track = Track(
          id: extension,
          title: 'Original local video',
          kind: SourceKind.local,
          source: 'original$extension',
        );
        expect(controller.canSaveAudio(track), isFalse);
        await expectLater(
          controller.save(track),
          throwsA(
            isA<AppFailure>().having(
              (failure) => failure.presentation.key,
              'unsupported',
              MessageKey.unsupportedContainer,
            ),
          ),
        );
        expect(resolver.calls, 0);
        expect(controller.items, isEmpty);
      },
    );
  }

  test(
    'supported local audio remains copyable without changing original-file semantics',
    () async {
      final root = Directory(
        '.scratch/local-copy-${DateTime.now().microsecondsSinceEpoch}',
      );
      await root.create(recursive: true);
      final repository = MemoryLibrary();
      final controller = DownloadController(
        repository,
        FakeResolver(),
        Directory('${root.path}/offline'),
      );
      addTearDown(() async {
        controller.dispose();
        await root.delete(recursive: true);
      });
      for (final extension in [
        '.wav',
        '.mp3',
        '.m4a',
        '.flac',
        '.ogg',
        '.aac',
        '.opus',
        '.WAV',
      ]) {
        // Local copies deliberately verify identity, not decode or extraction.
        final original = await File(
          '${root.path}/original$extension',
        ).writeAsBytes([1, 2, 3, 4]);
        final track = Track(
          id: extension,
          title: 'Local audio',
          kind: SourceKind.local,
          source: original.path,
        );
        expect(controller.canSaveAudio(track), isTrue);
        await controller.save(track);
        expect(controller.items[track.id]!.state, DownloadState.ready);
        expect(await original.readAsBytes(), [1, 2, 3, 4]);
        final saved = await repository.offlinePath(track.id);
        expect(saved, isNotNull);
        expect(await File(saved!).readAsBytes(), [1, 2, 3, 4]);
      }
      expect(
        controller.canSaveAudio(
          const Track(
            id: 'demo',
            title: 'Demo',
            kind: SourceKind.demo,
            source: 'demo',
          ),
        ),
        isTrue,
      );
    },
  );

  for (final locale in ['en', 'zh']) {
    for (final (extension, size) in [
      for (final extension in videoExtensions)
        (extension, const Size(390, 844)),
      ('.mp4', const Size(360, 800)),
      ('.mp4', const Size(700, 900)),
      ('.mp4', const Size(1280, 800)),
    ]) {
      testWidgets(
        'local $extension menu explains unavailable extraction ($locale/$size)',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final repository = MemoryLibrary();
          final library = LibraryController(repository, FakePicker());
          final player = PlayerController(
            FakeEngine(),
            FakeResolver(),
            repository,
          );
          final downloads = DownloadController(
            repository,
            FakeResolver(),
            Directory('.scratch/local-menu-unused'),
          );
          addTearDown(() async {
            await tester.pumpWidget(const SizedBox.shrink());
            downloads.dispose();
            library.dispose();
            await player.shutdown();
            player.dispose();
          });
          final video = Track(
            id: 'video',
            title: 'Original video',
            kind: SourceKind.local,
            source: 'original$extension',
          );
          const audio = Track(
            id: 'audio',
            title: 'Original audio',
            kind: SourceKind.local,
            source: 'original.wav',
          );
          final album = Album(
            id: 'local',
            title: 'Local files',
            tracks: [video, audio],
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
                body: AlbumView(
                  library: library,
                  player: player,
                  downloads: downloads,
                  album: album,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final l10n = AppLocalizations.of(
            tester.element(find.byType(AlbumView)),
          );
          expect(
            find.widgetWithText(OutlinedButton, l10n.downloadAlbum),
            findsOneWidget,
          );
          expect(
            tester
                .widget<OutlinedButton>(
                  find.widgetWithText(OutlinedButton, l10n.downloadAlbum),
                )
                .onPressed,
            isNotNull,
          );
          await tester.ensureVisible(find.byTooltip(l10n.chapterOptions).first);
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip(l10n.chapterOptions).first);
          await tester.pumpAndSettle();
          final unavailable = locale == 'en'
              ? 'Audio extraction unavailable'
              : '暂不支持提取音频';
          expect(find.text(unavailable), findsOneWidget);
          final item = tester.widget<PopupMenuItem<String>>(
            find.ancestor(
              of: find.text(unavailable),
              matching: find.byType(PopupMenuItem<String>),
            ),
          );
          expect(item.enabled, isFalse);
          expect(find.text(l10n.offlineRights), findsNothing);
          expect(tester.takeException(), isNull);
          Navigator.of(tester.element(find.text(unavailable))).pop();
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.byTooltip(l10n.chapterOptions).last);
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip(l10n.chapterOptions).last);
          await tester.pumpAndSettle();
          expect(find.text(l10n.saveOffline), findsOneWidget);
          final supported = tester.widget<PopupMenuItem<String>>(
            find.ancestor(
              of: find.text(l10n.saveOffline),
              matching: find.byType(PopupMenuItem<String>),
            ),
          );
          expect(supported.enabled, isTrue);
        },
      );
    }
  }
}
