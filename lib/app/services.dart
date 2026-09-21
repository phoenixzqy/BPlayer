import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as mobile;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/contracts.dart';
import '../core/backup.dart';
import '../core/models.dart';
import '../features/backup/backup_controller.dart';
import '../infrastructure/backup/cloud_auth.dart';
import '../infrastructure/backup/cloud_transport.dart';
import '../infrastructure/backup/drive_backup_provider.dart';
import '../infrastructure/backup/baidu_backup_provider.dart';
import '../infrastructure/backup/local_backup_files.dart';
import '../infrastructure/persistence/sqlite_backup.dart';
import '../features/discovery/discovery_controller.dart';
import '../features/following/following_controller.dart';
import '../features/downloads/download_controller.dart';
import '../features/history/history_controller.dart';
import '../features/library/library_controller.dart';
import '../features/player/player_controller.dart';
import '../features/session/session_controller.dart';
import '../features/settings/settings_controller.dart';
import '../features/cache/cache_controller.dart';
import '../infrastructure/persistence/file_preferences.dart';
import '../infrastructure/bilibili/bilibili_api.dart';
import '../infrastructure/bilibili/bilibili_catalog.dart';
import '../infrastructure/bilibili/bilibili_creator_catalog.dart';
import '../infrastructure/bilibili/bilibili_following_catalog.dart';
import '../infrastructure/bilibili/bilibili_session.dart';
import '../infrastructure/bilibili/wbi_signer.dart';
import '../infrastructure/artwork/bilibili_artwork.dart';
import '../infrastructure/persistence/sqlite_library.dart';
import '../infrastructure/playback/media_kit_engine.dart';
import '../infrastructure/playback/media_kit_video_output.dart';
import '../infrastructure/playback/mobile_audio_service.dart';
import '../infrastructure/playback/mobile_audio_session.dart';
import '../l10n/l10n.dart';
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
    SettingsController? settings,
    this.history,
    this.artwork,
    this.following,
    this.cache,
    this.mobileAudio,
    this.mobileAudioSession,
    this.backup,
  }) : settings = settings ?? SettingsController();
  final SettingsController settings;
  final HistoryController? history;
  final LibraryController library;
  final PlayerController player;
  final DiscoveryController discovery;
  final DownloadController downloads;
  final SessionController session;
  final LibraryRepository repository;
  final Dio? http;
  final BilibiliArtwork? artwork;
  final FollowingController? following;
  final CacheController? cache;
  final MobileAudioService? mobileAudio;
  final PlatformMobileAudioSession? mobileAudioSession;
  final BackupController? backup;
  static Future<SettingsController> loadSettings({
    Directory? dataDirectory,
  }) async {
    final directory = dataDirectory ?? await getApplicationSupportDirectory();
    final settings = SettingsController(
      store: FilePreferences(
        File(p.join(directory.path, 'language.preference')),
      ),
    );
    await settings.load();
    return settings;
  }

  static Future<AppServices> create({
    Directory? dataDirectory,
    SettingsController? settings,
    Catalog? demoCatalog,
    PlaybackResolver? demoResolver,
    SessionVault? sessionVault,
  }) async {
    final directory = dataDirectory ?? await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    settings ??= await loadSettings(dataDirectory: directory);
    final factory = Platform.isWindows || Platform.isLinux
        ? databaseFactoryFfi
        : mobile.databaseFactory;
    final repository = await SqliteLibrary.open(
      factory,
      p.join(directory.path, 'bplayer.sqlite'),
    );
    final backupStore = SqliteBackupStore(repository.database, directory);
    var restoreFailed = false;
    try {
      await backupStore.applyPendingRestore();
    } on AppFailure {
      restoreFailed = true;
    } on FileSystemException {
      restoreFailed = true;
    } on DatabaseException {
      restoreFailed = true;
    }
    final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 15)));
    final api = BilibiliApi(dio);
    final signer = WbiSigner(api);
    final catalog = BilibiliCatalog(api, signer);
    final resolver = LocalFirstResolver(
      repository,
      catalog,
      demo: demoResolver,
    );
    final library = LibraryController(
      repository,
      FileAudioPicker(),
      demoCatalog,
      catalog,
    );
    final engine = MediaKitEngine();
    PlatformMobileAudioSession? mobileAudioSession;
    try {
      mobileAudioSession = await PlatformMobileAudioSession.create();
    } catch (_) {
      await engine.dispose();
      library.dispose();
      await repository.close();
      dio.close(force: true);
      rethrow;
    }
    final player = PlayerController(
      engine,
      resolver,
      repository,
      audioFocus: mobileAudioSession,
      videoOutput: MediaKitVideoOutput(engine),
    );
    library.onSourceSyncApplied = player.retainAlbumSnapshot;
    final downloads = DownloadController(
      repository,
      resolver,
      Directory(p.join(directory.path, 'offline')),
      downloadResolver: catalog,
      isInUse: (id) => player.current?.id == id,
      remoteStore: ResumableHttpDownloads(
        Directory(p.join(directory.path, 'offline')),
      ),
    );
    MobileAudioService? mobileAudio;
    try {
      await library.load();
      await player.restore(library.albums);
      mobileAudio = mobileAudioSession == null
          ? null
          : await MobileAudioService.initialize(
              player: player,
              session: mobileAudioSession,
              notificationChannelName: lookupAppLocalizations(
                settings.locale,
              ).mobileAudioChannel,
            );
      await downloads.restore(library.albums);
    } catch (_) {
      await mobileAudio?.dispose();
      await downloads.shutdown();
      downloads.dispose();
      await player.shutdown();
      player.dispose();
      await mobileAudioSession?.dispose();
      library.dispose();
      await repository.close();
      dio.close(force: true);
      rethrow;
    }
    final session = SessionController(
      BilibiliSession(api, sessionVault ?? SecureSessionVault()),
    );
    final artwork = BilibiliArtwork();
    api.beforeAuthenticatedRequest = session.maintain;
    final activeSettings = settings;
    String authorizationComplete() =>
        lookupAppLocalizations(activeSettings.locale).cloudBrowserComplete;
    final providers = <CloudBackupProvider>[];
    for (final drive in CloudDrive.values) {
      final http = CloudTransport();
      final auth = OAuthCloudAuth(
        drive: drive,
        clientId: switch (drive) {
          CloudDrive.google => const String.fromEnvironment(
            'BPLAYER_GOOGLE_CLIENT_ID',
          ),
          CloudDrive.oneDrive => const String.fromEnvironment(
            'BPLAYER_ONEDRIVE_CLIENT_ID',
          ),
          CloudDrive.baidu => const String.fromEnvironment(
            'BPLAYER_BAIDU_CLIENT_ID',
          ),
        },
        googleDesktopSecret: const String.fromEnvironment(
          'BPLAYER_GOOGLE_DESKTOP_SECRET',
        ),
        googleServerClientId: const String.fromEnvironment(
          'BPLAYER_GOOGLE_SERVER_CLIENT_ID',
        ),
        namespace: demoCatalog == null ? 'production' : 'demo',
        completedText: authorizationComplete,
        transport: http,
      );
      providers.add(
        drive == CloudDrive.baidu
            ? BaiduBackupProvider(
                auth,
                http,
                appName: const String.fromEnvironment('BPLAYER_BAIDU_APP_NAME'),
              )
            : DriveBackupProvider(drive, auth, http),
      );
    }
    return AppServices(
      library: library,
      player: player,
      discovery: DiscoveryController(live: catalog, demo: demoCatalog),
      downloads: downloads,
      session: session,
      following: FollowingController(
        following: BilibiliFollowingCatalog(api),
        creators: BilibiliCreatorCatalog(api, signer),
        account: session,
        favorites: repository,
      ),
      repository: repository,
      http: dio,
      settings: settings,
      history: HistoryController(repository, player),
      artwork: artwork,
      cache: CacheController(downloads, artwork: artwork),
      mobileAudio: mobileAudio,
      mobileAudioSession: mobileAudioSession,
      backup: BackupController(
        store: backupStore,
        files: LocalBackupFiles(),
        providers: providers,
        persistPlayback: player.persist,
        startupRestoreFailed: restoreFailed,
      ),
    );
  }

  Future<void>? _shutdown;
  Future<void> maintainSessions() async {
    if (_shutdown != null) return;
    await Future.wait([
      session.maintain(),
      if (backup != null) backup!.maintainSessions(),
    ]);
  }

  Future<void> close() => _shutdown ??= _close();
  Future<void> _close() async {
    backup?.dispose();
    following?.dispose();
    cache?.dispose();
    history?.dispose();
    session.dispose();
    settings.dispose();
    discovery.dispose();
    artwork?.dispose();
    library.dispose();
    await downloads.shutdown();
    downloads.dispose();
    await mobileAudio?.dispose();
    await player.shutdown();
    await mobileAudioSession?.dispose();
    player.dispose();
    await repository.close();
    http?.close(force: true);
  }
}
