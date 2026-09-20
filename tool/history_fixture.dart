import 'dart:io';
import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/core/history.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'native_capture.dart';

/// Seeded presentation evidence, not a claim that these fixture plays occurred.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  const locale = String.fromEnvironment(
    'BPLAYER_FIXTURE_LOCALE',
    defaultValue: 'en',
  );
  final support = await getApplicationSupportDirectory();
  final services = await AppServices.create(
    dataDirectory: Directory(p.join(support.path, 'history-capture-fixture')),
  );
  await services.settings.setLanguage(locale);
  final repository = services.repository;
  final history = services.history?.repository;
  if (history == null) {
    throw StateError('The native history repository is required.');
  }
  const album = Album(
    id: 'history-capture-demo',
    title: 'The quiet station · DEMO',
    tracks: DemoCatalog.tracks,
  );
  const other = Album(
    id: 'history-capture-other',
    title: '另一段收听 · A second album',
    tracks: DemoCatalog.tracks,
  );
  await repository.saveAlbum(album);
  await repository.saveAlbum(other);
  await history.clearHistory();
  await history.saveAlbumMode(album.id, PlaybackMode.listLoop);
  await history.saveAlbumMode(other.id, PlaybackMode.shuffle);
  await history.recordPlayback(
    track: other.tracks.first,
    position: const Duration(seconds: 8),
    playedAt: DateTime.utc(2026, 9, 20, 10, 12),
    albumId: other.id,
    albumTitle: other.title,
  );
  await history.recordPlayback(
    track: album.tracks[1],
    position: const Duration(seconds: 19),
    playedAt: DateTime.utc(2026, 9, 20, 11, 24),
    albumId: album.id,
    albumTitle: album.title,
  );
  await services.library.load();
  await services.player.restore(services.library.albums);
  runApp(
    NativeCapture(
      child: BPlayerApp(
        services: services,
        initialDestination: AppDestination.history,
        themeMode: ThemeMode.light,
      ),
    ),
  );
}
