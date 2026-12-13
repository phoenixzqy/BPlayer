import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bplayer/core/cache.dart';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/cache/cache_controller.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/downloads/download_view.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

const _track = Track(
  id: 'local:cache-test',
  title: 'Long saved audio',
  kind: SourceKind.local,
  source: 'original.wav',
);

class _Artwork implements ArtworkCache {
  @override
  int cachedBytes = 512;
  @override
  int cachedEntries = 1;
  @override
  void clearCachedArtwork() {
    cachedBytes = 0;
    cachedEntries = 0;
  }
}

class _WaitingResolver implements PlaybackResolver {
  final ready = Completer<PlaybackSource>();
  @override
  Future<PlaybackSource> resolve(Track track) => ready.future;
}

class _LayoutDownloads extends DownloadController {
  _LayoutDownloads(super.repository, super.resolver, super.directory);
  @override
  Future<CacheUsage> storageUsage() async => const CacheUsage();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory offline;
  late MemoryLibrary repository;
  late DownloadController downloads;
  late CacheController cache;
  late _Artwork artwork;
  final key = sha256.convert(utf8.encode(_track.id)).toString();

  setUp(() async {
    root = await Directory.systemTemp.createTemp('bplayer-cache-test-');
    offline = await Directory('${root.path}/offline').create();
    repository = MemoryLibrary();
    downloads = DownloadController(repository, FakeResolver(), offline);
    artwork = _Artwork();
    cache = CacheController(downloads, artwork: artwork);
  });
  tearDown(() async {
    cache.dispose();
    await downloads.shutdown();
    downloads.dispose();
    await root.delete(recursive: true);
  });

  test(
    'clear targets only incomplete managed files and cached artwork',
    () async {
      final original = await File(
        '${root.path}/original.wav',
      ).writeAsString('source');
      final saved = await File(
        '${offline.path}/$key.wav',
      ).writeAsString('saved');
      await repository.setOfflinePath(_track.id, saved.path);
      await repository.saveAlbum(
        const Album(id: 'a', title: 'Album', tracks: [_track]),
      );
      await repository.savePosition(_track.id, const Duration(seconds: 42));
      final part = await File(
        '${offline.path}/$key.wav.part',
      ).writeAsString('partial');
      final metadata = await File(
        '${offline.path}/$key.resume.json',
      ).writeAsString('{}');
      final unrelated = await File(
        '${offline.path}/user-note.txt',
      ).writeAsString('keep');
      final nested = await Directory('${offline.path}/nested').create();
      await File('${nested.path}/$key.wav.part').writeAsString('not ours');
      downloads.items[_track.id] = const DownloadItem(
        _track,
        DownloadState.paused,
        resumable: true,
      );
      await cache.refresh();
      expect(cache.usage!.artworkBytes, 512);
      expect(cache.usage!.offlineBytes, 5);
      expect(cache.usage!.incompleteBytes, 9);

      await cache.clear();
      expect(artwork.cachedBytes, 0);
      expect(cache.usage!.incompleteBytes, 0);
      expect(await part.exists(), isFalse);
      expect(await metadata.exists(), isFalse);
      expect(await saved.readAsString(), 'saved');
      expect(await original.readAsString(), 'source');
      expect(await unrelated.exists(), isTrue);
      expect(await File('${nested.path}/$key.wav.part').exists(), isTrue);
      expect(await repository.offlinePath(_track.id), saved.path);
      expect((await repository.loadAlbums()).single.title, 'Album');
      expect(
        await repository.loadPosition(_track.id),
        const Duration(seconds: 42),
      );
      expect(downloads.items, isEmpty);
    },
  );

  test('cache clear rejects a transfer before touching artwork', () async {
    final waiting = _WaitingResolver();
    final transferring = DownloadController(repository, waiting, offline);
    final activeCache = CacheController(transferring, artwork: artwork);
    final pending = transferring.save(_track);
    await expectLater(activeCache.clear(), throwsA(isA<AppFailure>()));
    expect(artwork.cachedBytes, 512);
    expect(activeCache.usage, isNull);
    transferring.cancel();
    final source = await File(
      '${root.path}/source.wav',
    ).writeAsString('source');
    waiting.ready.complete(PlaybackSource(source.path));
    await pending;
    activeCache.dispose();
    await transferring.shutdown();
    transferring.dispose();
  });

  test(
    'removal rejects in-use audio and paths outside managed storage',
    () async {
      final original = await File(
        '${root.path}/original.wav',
      ).writeAsString('keep');
      await repository.setOfflinePath(_track.id, original.path);
      await expectLater(
        downloads.remove(_track.id),
        throwsA(isA<AppFailure>()),
      );
      expect(await original.readAsString(), 'keep');
      final saved = await File(
        '${offline.path}/$key.wav',
      ).writeAsString('saved');
      await repository.setOfflinePath(_track.id, saved.path);
      final guarded = DownloadController(
        repository,
        FakeResolver(),
        offline,
        isInUse: (_) => true,
      );
      await expectLater(guarded.remove(_track.id), throwsA(isA<AppFailure>()));
      expect(await saved.exists(), isTrue);
      guarded.dispose();
      await downloads.remove(_track.id);
      expect(await saved.exists(), isFalse);
      expect(await repository.offlinePath(_track.id), isNull);
      expect(await original.exists(), isTrue);
    },
  );

  for (final width in [360.0, 390.0, 700.0, 1280.0]) {
    testWidgets('cache controls fit $width with large text', (tester) async {
      final layoutDownloads = _LayoutDownloads(
        repository,
        FakeResolver(),
        offline,
      );
      final layoutCache = CacheController(layoutDownloads, artwork: artwork);
      final layoutLibrary = LibraryController(repository, FakePicker());
      addTearDown(layoutCache.dispose);
      addTearDown(layoutDownloads.dispose);
      addTearDown(layoutLibrary.dispose);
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
      await tester.pumpWidget(
        MaterialApp(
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
              downloads: layoutDownloads,
              library: layoutLibrary,
              cache: layoutCache,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Storage'), findsOneWidget);
      expect(find.text('Measure storage'), findsNothing);
      expect(find.text('Clear all downloads'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('Clear cache'),
        250,
        scrollable: find
            .descendant(
              of: find.byType(DownloadView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Clear cache').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Clear cache'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Clear cached artwork and discard incomplete downloads? Incomplete downloads will need to restart.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(artwork.cachedBytes, 512);
    });
  }
}
