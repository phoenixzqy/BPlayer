import 'dart:io';

import 'package:bplayer/core/cache.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/cache/cache_controller.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/downloads/download_view.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';

import '../test/support/fakes.dart';
import 'native_capture.dart';

/// Synthetic storage counters; this entry never opens application data.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final downloads = _FixtureDownloads();
  final library = LibraryController(MemoryLibrary(), FakePicker());
  library.albums = const [
    Album(
      id: 'fixture-album',
      title: 'Evening stories',
      tracks: [
        Track(
          id: 'fixture',
          title: 'Saved local audio',
          kind: SourceKind.local,
          source: 'fixture.wav',
        ),
      ],
    ),
  ];
  final cache = CacheController(downloads, artwork: _FixtureArtworkCache());
  final player = PlayerController(
    FakeEngine(),
    FakeResolver(),
    MemoryLibrary(),
  );
  runApp(
    NativeCapture(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: Locale(Platform.environment['BPLAYER_FIXTURE_LOCALE'] ?? 'en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          appBar: AppBar(title: const Text('CACHE FIXTURE · SYNTHETIC')),
          body: DownloadView(
            downloads: downloads,
            library: library,
            cache: cache,
            player: player,
            initialAlbumId:
                Platform.environment['BPLAYER_FIXTURE_DETAIL'] == '1'
                ? 'fixture-album'
                : null,
          ),
        ),
      ),
    ),
  );
}

class _FixtureArtworkCache implements ArtworkCache {
  @override
  int cachedBytes = 2 * 1024 * 1024;
  @override
  int cachedEntries = 4;
  @override
  void clearCachedArtwork() {
    cachedBytes = 0;
    cachedEntries = 0;
  }
}

class _FixtureDownloads extends DownloadController {
  _FixtureDownloads()
    : super(MemoryLibrary(), FakeResolver(), Directory('.scratch/unused')) {
    items['fixture'] = const DownloadItem(
      Track(
        id: 'fixture',
        title: 'Evening stories · Saved local audio',
        kind: SourceKind.local,
        source: 'fixture.wav',
      ),
      DownloadState.ready,
      bytes: 24 * 1024 * 1024,
    );
  }
  int incomplete = 3 * 1024 * 1024;
  @override
  Future<CacheUsage> storageUsage() async =>
      CacheUsage(incompleteBytes: incomplete, offlineBytes: 24 * 1024 * 1024);
  @override
  Future<void> clearIncomplete() async {
    incomplete = 0;
  }
}
