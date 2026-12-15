import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as mobile;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/contracts.dart';
import '../core/app_update.dart';
import '../infrastructure/app_updates.dart';
import '../features/diagnostics/diagnostics_controller.dart';
import '../infrastructure/diagnostics/local_diagnostics.dart';
import '../infrastructure/diagnostics/system_diagnostic_clipboard.dart';
import '../core/models.dart';
import '../features/backup/backup_controller.dart';
import '../infrastructure/backup/local_backup_files.dart';
import '../infrastructure/persistence/sqlite_backup.dart';
import '../features/discovery/discovery_controller.dart';
import '../features/following/following_controller.dart';
import '../features/downloads/download_controller.dart';
import '../features/downloads/download_schedule.dart';
import '../infrastructure/storage/file_download_schedule.dart';
import '../features/history/history_controller.dart';
import '../features/library/library_controller.dart';
import '../features/player/player_controller.dart';
import '../features/session/session_controller.dart';
import '../features/settings/settings_controller.dart';
import '../features/cache/cache_controller.dart';
import '../infrastructure/persistence/file_preferences.dart';
import '../infrastructure/persistence/account_directory.dart';
import '../infrastructure/bilibili/bilibili_api.dart';
import '../infrastructure/bilibili/bilibili_catalog.dart';
import '../infrastructure/bilibili/bilibili_stream_probe.dart';
import '../infrastructure/bilibili/bilibili_creator_catalog.dart';
import '../infrastructure/bilibili/bilibili_creator_relation_catalog.dart';
import '../infrastructure/bilibili/bilibili_following_catalog.dart';
import '../infrastructure/storage/file_following_cache.dart';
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
    this.ownsSession = true,
    this.diagnostics,
    this.updates,
  }) : settings = settings ?? SettingsController();
  final DiagnosticsController? diagnostics;
  final UpdateService? updates;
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
  final bool ownsSession;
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
    SessionController? accountSession,
  }) async {
    final owner = accountSession?.accountId;
    if (accountSession == null && demoCatalog == null) {
      throw StateError('Production services require an authenticated account');
    }
    if (accountSession != null && owner == null) {
      throw const AppFailure.localized(MessageKey.loginRequired);
    }
    final root = dataDirectory ?? await getApplicationSupportDirectory();
    final directory = owner == null ? root : accountDirectory(root, owner);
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
    final diagnosticStore = LocalDiagnostics(
      Directory(p.join(directory.path, 'diagnostics')),
    );
    final diagnostics = DiagnosticsController(
      diagnosticStore,
      const SystemDiagnosticClipboard(),
    );
    final api = BilibiliApi(dio, diagnostics: diagnosticStore);
    final session =
        accountSession ??
        SessionController(
          BilibiliSession(api, sessionVault ?? SecureSessionVault()),
        );
    void ensureAccount() {
      if (owner != null && accountSession!.accountId != owner) {
        throw const AppFailure.localized(MessageKey.sessionExpired);
      }
    }

    if (owner != null) {
      final gateway = session.gateway;
      if (gateway is! BilibiliSession) {
        throw StateError('Production account requires a Bilibili session');
      }
      void authorize() {
        ensureAccount();
        gateway.api.copyCookiesTo(api);
      }

      gateway.api.copyCookiesTo(api);
      api.beforeAuthenticatedRequest = () async {
        await session.maintain();
        authorize();
      };
    } else {
      api.beforeAuthenticatedRequest = session.maintain;
    }
    final signer = WbiSigner(api);
    final catalog = BilibiliCatalog(api, signer);
    final artwork = BilibiliArtwork(
      directory: Directory(p.join(directory.path, 'artwork')),
    );
    final resolver = LocalFirstResolver(
      repository,
      catalog,
      demo: demoResolver,
    );
    final library = LibraryController(
      repository,
      demoCatalog,
      catalog,
      artwork,
    );
    final engine = MediaKitEngine(diagnostics: diagnosticStore);
    PlatformMobileAudioSession? mobileAudioSession;
    try {
      mobileAudioSession = await PlatformMobileAudioSession.create();
    } catch (error, stackTrace) {
      final stoppingArtwork = Future<void>.sync(artwork.shutdown);
      await cleanupInitializationFailure(error, stackTrace, stoppingArtwork, [
        engine.dispose,
        diagnostics.dispose,
        diagnosticStore.close,
        library.dispose,
        repository.close,
        () => dio.close(force: true),
      ]);
    }
    final player = PlayerController(
      engine,
      resolver,
      repository,
      audioFocus: mobileAudioSession,
      videoOutput: MediaKitVideoOutput(engine),
      diagnostics: diagnosticStore,
      streamProbe: probeBilibiliStream,
    );
    library.onSourceSyncApplied = player.retainAlbumSnapshot;
    final schedule = DownloadSchedule(
      store: FileDownloadSchedule(
        File(p.join(directory.path, 'download-schedule.json')),
      ),
    );
    final downloads = DownloadController(
      repository,
      resolver,
      Directory(p.join(directory.path, 'offline')),
      downloadResolver: catalog,
      schedule: schedule,
      diagnostics: diagnosticStore,
      isInUse: (id) => player.current?.id == id,
      remoteStore: ResumableHttpDownloads(
        Directory(p.join(directory.path, 'offline')),
        diagnostics: diagnosticStore,
      ),
    );
    MobileAudioService? mobileAudio;
    try {
      ensureAccount();
      await schedule.load();
      await library.load();
      await player.restore(library.albums);
      ensureAccount();
      mobileAudio = mobileAudioSession == null
          ? null
          : await MobileAudioService.initialize(
              player: player,
              session: mobileAudioSession,
              notificationChannelName: lookupAppLocalizations(
                settings.locale,
              ).mobileAudioChannel,
              likeAlbumTitle: lookupAppLocalizations(settings.locale).likeAlbum,
            );
      await downloads.restore(library.albums);
      ensureAccount();
    } catch (error, stackTrace) {
      final stoppingArtwork = Future<void>.sync(artwork.shutdown);
      await cleanupInitializationFailure(error, stackTrace, stoppingArtwork, [
        () async {
          await mobileAudio?.dispose();
        },
        downloads.shutdown,
        downloads.dispose,
        player.shutdown,
        player.dispose,
        diagnostics.dispose,
        diagnosticStore.close,
        () async {
          await mobileAudioSession?.dispose();
        },
        library.dispose,
        repository.close,
        () => dio.close(force: true),
      ]);
    }
    final activeSettings = settings;
    mobileAudio?.bindLikeAlbumTitle(
      activeSettings,
      () => lookupAppLocalizations(activeSettings.locale).likeAlbum,
    );
    return AppServices(
      updates: demoCatalog == null ? const PublishedUpdates() : null,
      library: library,
      player: player,
      discovery: DiscoveryController(
        live: catalog,
        demo: demoCatalog,
        store: owner == null
            ? null
            : FilePreferences(
                File(p.join(directory.path, 'language.preference')),
              ),
      ),
      downloads: downloads,
      session: session,
      ownsSession: accountSession == null,
      diagnostics: diagnostics,
      following: FollowingController(
        following: BilibiliFollowingCatalog(api),
        creators: BilibiliCreatorCatalog(api, signer),
        relations: BilibiliCreatorRelationCatalog(api),
        account: session,
        favorites: repository,
        cache: owner == null
            ? null
            : FileFollowingCache(
                File(p.join(directory.path, 'following-cache.json')),
                accountId: owner,
              ),
        cacheAuthorized: owner == null
            ? null
            : () => session.accountId == owner,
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
        persistPlayback: player.persist,
        startupRestoreFailed: restoreFailed,
      ),
    );
  }

  Future<void>? _shutdown;
  Future<void> maintainSessions() async {
    if (_shutdown != null) return;
    await session.maintain();
  }

  @visibleForTesting
  static Future<Never> cleanupInitializationFailure(
    Object error,
    StackTrace stackTrace,
    Future<void> stoppingArtwork,
    Iterable<FutureOr<void> Function()> cleanup,
  ) async {
    for (final dispose in cleanup) {
      try {
        await Future<void>.sync(dispose);
      } catch (cleanupError, cleanupStack) {
        _reportInitializationCleanupFailure(
          cleanupError,
          cleanupStack,
          'disposing an application service',
        );
      }
    }
    try {
      await stoppingArtwork;
    } catch (cleanupError, cleanupStack) {
      _reportInitializationCleanupFailure(
        cleanupError,
        cleanupStack,
        'stopping album artwork storage',
      );
    }
    Error.throwWithStackTrace(error, stackTrace);
  }

  static void _reportInitializationCleanupFailure(
    Object error,
    StackTrace stack,
    String context,
  ) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'BPlayer application services',
        context: ErrorDescription(
          '$context after application initialization failed',
        ),
      ),
    );
  }

  Future<void> close() => _shutdown ??= _close();
  Future<void> _close() async {
    // Drain artwork filesystem work here: a replacement provider may reopen the
    // same account artwork directory as soon as close() completes.
    final stoppingArtwork = artwork == null
        ? null
        : Future<void>.sync(artwork!.shutdown);
    try {
      backup?.dispose();
      following?.dispose();
      cache?.dispose();
      history?.dispose();
      if (ownsSession) session.dispose();
      discovery.dispose();
      library.dispose();
      http?.close(force: true);
      final stoppingDownloads = downloads.shutdown();
      final stoppingPlayer = player.shutdown();
      await Future.wait([
        stoppingDownloads,
        stoppingPlayer,
        if (mobileAudio != null) mobileAudio!.dispose(),
      ]);
      downloads.dispose();
      await mobileAudioSession?.dispose();
      player.dispose();
      await repository.close();
      await settings.finishSaving();
      settings.dispose();
    } finally {
      diagnostics?.dispose();
      await diagnostics?.store.close();
      await stoppingArtwork;
    }
  }
}
