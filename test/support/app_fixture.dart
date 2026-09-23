import 'dart:io';

import 'package:bplayer/app/services.dart';
import 'package:bplayer/core/video_output.dart';
import 'package:bplayer/features/backup/backup_controller.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:bplayer/features/settings/settings_controller.dart';
import 'package:bplayer/infrastructure/artwork/bilibili_artwork.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:dio/dio.dart';

import 'fakes.dart';

AppServices fixture({
  bool demoLibrary = true,
  SettingsController? settings,
  BilibiliArtwork? artwork,
  FakeResolver? playbackResolver,
  FollowingController? following,
  FakeEngine? engine,
  VideoOutput? videoOutput,
  SessionController? session,
  BackupController? backup,
  DownloadController? downloads,
  bool ownsSession = true,
  MemoryLibrary? repository,
}) {
  final repo = repository ?? MemoryLibrary();
  final resolver = playbackResolver ?? FakeResolver();
  return AppServices(
    library: LibraryController(
      repo,
      FakePicker(),
      demoLibrary ? DemoCatalog() : null,
    ),
    player: PlayerController(
      engine ?? FakeEngine(),
      resolver,
      repo,
      videoOutput: videoOutput,
    ),
    discovery: DiscoveryController(live: DemoCatalog(), demo: DemoCatalog()),
    downloads:
        downloads ??
        DownloadController(repo, resolver, Directory('.scratch/widget-unused')),
    session:
        session ??
        SessionController(BilibiliSession(BilibiliApi(Dio()), MemoryVault())),
    repository: repo,
    settings: settings,
    artwork: artwork,
    following: following,
    backup: backup,
    ownsSession: ownsSession,
  );
}
