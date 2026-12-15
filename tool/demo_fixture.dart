import 'dart:io';
import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/core/artwork.dart';
import 'package:bplayer/core/history.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:bplayer/shared/widgets/artwork.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'native_capture.dart';
import 'demo_services.dart';

class _FixtureArtwork implements ArtworkProvider {
  @override
  ImageProvider image(CoverUri cover, {required int pixels}) => ResizeImage(
    const AssetImage('assets/appearance/still-current.webp'),
    width: pixels,
  );
}

/// An explicitly selected, isolated native demo for screenshot and smoke runs.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  const surface = String.fromEnvironment(
    'BPLAYER_FIXTURE_SURFACE',
    defaultValue: 'album',
  );
  const play = bool.fromEnvironment('BPLAYER_FIXTURE_PLAY');
  const dark = bool.fromEnvironment('BPLAYER_FIXTURE_DARK');
  const useFixtureCover = bool.fromEnvironment('BPLAYER_FIXTURE_COVER');
  const locale = String.fromEnvironment(
    'BPLAYER_FIXTURE_LOCALE',
    defaultValue: 'en',
  );
  final support = await getApplicationSupportDirectory();
  final services = await createDemoServices(
    dataDirectory: Directory(
      p.join(
        Platform.environment['BPLAYER_CAPTURE_DIR'] ?? support.path,
        useFixtureCover ? 'cover-preview-fixture' : 'capture-fixture',
      ),
    ),
  );
  await services.settings.setLanguage(locale);
  final cover = useFixtureCover
      ? CoverUri.parse('https://i0.hdslb.com/bfs/archive/bplayer-fixture.webp')
      : null;
  final tracks = cover == null
      ? DemoCatalog.tracks
      : DemoCatalog.tracks
            .map(
              (track) => Track(
                id: track.id,
                title: track.title,
                kind: track.kind,
                source: track.source,
                duration: track.duration,
                author: track.author,
                cover: cover,
              ),
            )
            .toList(growable: false);
  final album = Album(
    id: 'capture-demo',
    title: 'The quiet station · DEMO',
    tracks: tracks,
    cover: cover,
  );
  await services.repository.saveAlbum(album);
  await services.repository.saveLastTrack(DemoCatalog.tracks.first.id);
  await services.repository.savePosition(
    DemoCatalog.tracks.first.id,
    const Duration(seconds: 8),
  );
  await services.library.load();
  services.library.select(surface == 'library' ? null : album);
  if (surface == 'preview') {
    await services.discovery.import('demo');
  }
  if (surface == 'discover' && useFixtureCover) {
    services.discovery.results = tracks;
    services.discovery.searched = true;
  }
  await services.player.restore([album]);
  if (surface == 'offline') {
    await services.downloads.save(DemoCatalog.tracks.first);
  }
  if (surface == 'history') {
    const other = Album(
      id: 'capture-other',
      title: 'Other · DEMO',
      tracks: DemoCatalog.tracks,
    );
    await services.repository.saveAlbum(other);
    await services.player.startAlbum(album, mode: PlaybackMode.shuffle);
    await services.player.startAlbum(other, mode: PlaybackMode.listLoop);
  } else if (play) {
    await services.player.startAlbum(album);
  }
  final destination = switch (surface) {
    'discover' || 'preview' => AppDestination.discover,
    'offline' => AppDestination.offline,
    'settings' || 'account' => AppDestination.settings,
    'player' => AppDestination.player,
    'history' => AppDestination.history,
    _ => AppDestination.library,
  };
  final app = BPlayerApp(
    services: services,
    initialDestination: destination,
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  );
  runApp(
    NativeCapture(
      child: useFixtureCover
          ? ArtworkScope(provider: _FixtureArtwork(), child: app)
          : app,
    ),
  );
}
