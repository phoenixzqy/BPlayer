import 'dart:io';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as mobile;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../core/contracts.dart';
import '../features/discovery/discovery_controller.dart';
import '../features/downloads/download_controller.dart';
import '../features/library/library_controller.dart';
import '../features/player/player_controller.dart';
import '../features/session/session_controller.dart';
import '../infrastructure/bilibili/bilibili_api.dart';
import '../infrastructure/bilibili/bilibili_catalog.dart';
import '../infrastructure/bilibili/bilibili_session.dart';
import '../infrastructure/bilibili/wbi_signer.dart';
import '../infrastructure/demo/demo_catalog.dart';
import '../infrastructure/persistence/sqlite_library.dart';
import '../infrastructure/playback/media_kit_engine.dart';
import '../infrastructure/storage/local_audio.dart';
import '../infrastructure/storage/resumable_http_downloads.dart';

class AppServices {
  AppServices({
    required this.library,
    required this.player,
    required this.discovery,
    required this.downloads,
    required this.session,
    required this.repository,
    this.http,
  });
  final LibraryController library;
  final PlayerController player;
  final DiscoveryController discovery;
  final DownloadController downloads;
  final SessionController session;
  final LibraryRepository repository;
  final Dio? http;
  static Future<AppServices> create({Directory? dataDirectory}) async {
    final directory = dataDirectory ?? await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    final factory = Platform.isWindows || Platform.isLinux
        ? databaseFactoryFfi
        : mobile.databaseFactory;
    final repository = await SqliteLibrary.open(
      factory,
      p.join(directory.path, 'bplayer.sqlite'),
    );
    final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 15)));
    final api = BilibiliApi(dio);
    final catalog = BilibiliCatalog(api, WbiSigner(api));
    final resolver = LocalFirstResolver(
      repository,
      catalog,
      Directory(p.join(directory.path, 'demo')),
    );
    final library = LibraryController(
      repository,
      FileAudioPicker(),
      DemoCatalog(),
    );
    final downloads = DownloadController(
      repository,
      resolver,
      Directory(p.join(directory.path, 'offline')),
      remoteStore: ResumableHttpDownloads(
        Directory(p.join(directory.path, 'offline')),
      ),
    );
    final player = PlayerController(MediaKitEngine(), resolver, repository);
    await library.load();
    await player.restore(library.albums);
    await downloads.restore(library.albums);
    return AppServices(
      library: library,
      player: player,
      discovery: DiscoveryController(live: catalog, demo: DemoCatalog()),
      downloads: downloads,
      session: SessionController(BilibiliSession(api, SecureSessionVault())),
      repository: repository,
      http: dio,
    );
  }

  Future<void>? _shutdown;
  Future<void> close() => _shutdown ??= _close();
  Future<void> _close() async {
    session.dispose();
    discovery.dispose();
    library.dispose();
    await downloads.shutdown();
    downloads.dispose();
    await player.shutdown();
    player.dispose();
    await repository.close();
    http?.close(force: true);
  }
}
