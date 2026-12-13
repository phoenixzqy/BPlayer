import 'package:bplayer/shared/widgets/tide_navigation_rail.dart';
import 'package:bplayer/shared/widgets/tide_bottom_navigation.dart';

import 'dart:io';
import 'dart:typed_data';

import 'package:bplayer/app/account_app.dart';
import 'package:bplayer/app/account_runtime.dart';
import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/core/backup.dart';
import 'package:bplayer/core/catalog.dart';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/session.dart';
import 'package:bplayer/features/backup/backup_controller.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:bplayer/features/history/history_controller.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:bplayer/features/settings/settings_controller.dart';
import 'package:bplayer/infrastructure/persistence/account_directory.dart';
import 'package:bplayer/infrastructure/persistence/file_preferences.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_backup.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:bplayer/infrastructure/storage/local_audio.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/following_fixture.dart';
import '../support/video_fakes.dart';

final journeyChapters = List.generate(
  3,
  (index) => Track(
    id: 'journey-chapter-${index + 1}',
    title: 'Journey chapter ${index + 1}',
    kind: SourceKind.bilibili,
    source: 'BV1xx411c7mD',
    cid: index + 1,
    creatorId: '1',
    author: 'Journey narrator',
    duration: const Duration(minutes: 2),
  ),
);

class JourneyCatalog
    implements Catalog, SourcePreviewCatalog, CollectionCatalog {
  final searches = <(String, int)>[];
  final previews = <String>[];
  final collectionQueries = <String>[];
  int searchFailures = 0;

  @override
  Future<SearchPage> search(String query, {int page = 1}) async {
    searches.add((query, page));
    if (searchFailures > 0) {
      searchFailures--;
      throw const AppFailure.localized(MessageKey.providerUnavailable);
    }
    return SearchPage(
      query == 'nothing' ? [] : [journeyChapters[page - 1]],
      hasMore: query != 'nothing' && page < 2,
    );
  }

  @override
  Future<List<Track>> importSource(String source) async => journeyChapters;

  @override
  Future<SourcePreview> previewSource(String source) async {
    previews.add(source);
    return SourcePreview(journeyChapters, title: 'Journey collection');
  }

  @override
  Future<CollectionPage> collections(String creator, {int page = 1}) async {
    collectionQueries.add(creator);
    return const CollectionPage([
      CatalogCollection(
        id: '42',
        creatorId: '1',
        title: 'Journey playlist',
        kind: CollectionKind.season,
        videoCount: 3,
      ),
    ]);
  }
}

class JourneyGateway implements IdentifiedSessionGateway {
  JourneyGateway({this.accountId = '1'});
  @override
  String? accountId;
  String nextAccount = '1';
  LoginState nextPoll = LoginState.signedIn;
  int challenges = 0;
  int logouts = 0;

  @override
  Future<QrChallenge> generate() async {
    challenges++;
    return QrChallenge(
      'https://example.invalid/journey/$challenges',
      '$challenges',
    );
  }

  @override
  Future<LoginState> poll(String key) async {
    if (nextPoll == LoginState.signedIn) accountId = nextAccount;
    return nextPoll;
  }

  @override
  Future<LoginState> restore() async =>
      accountId == null ? LoginState.signedOut : LoginState.signedIn;
  @override
  Future<LoginState> maintain() => restore();
  @override
  void cancelMaintenance() {}
  @override
  Future<void> logout() async {
    logouts++;
    accountId = null;
  }
}

class JourneyBackupFiles implements BackupFilePicker {
  BackupArtifact? saved;
  @override
  Future<bool> save(BackupArtifact artifact) async {
    saved = artifact;
    return true;
  }

  @override
  Future<Uint8List?> open() async => saved?.bytes;
}

class JourneyEngine extends FakeVideoEngine {
  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) async {
    await super.open(source, initialPosition: initialPosition);
    durationController.add(const Duration(minutes: 2));
  }
}

/// Real app/controllers/storage; only provider, picker and native boundaries fake.
class Journey {
  Journey._(this.tester, this.directory, this.gateway);
  final WidgetTester tester;
  final Directory directory;
  final JourneyGateway gateway;
  final catalog = JourneyCatalog();
  final creators = FollowingFixtureCatalog(total: 2);
  final legacyTracks = <Track>[];
  static const legacyAlbumTitle = 'My local listening';
  final backupFiles = JourneyBackupFiles();
  late AccountRuntime runtime;
  late JourneyEngine engine;
  late FakeVideoOutput videoOutput;

  AppServices get services => runtime.services!;
  List<Album> get regularAlbums =>
      services.library.albums.where((album) => !album.isLike).toList();
  AppLocalizations get l10n => lookupAppLocalizations(
    runtime.services?.settings.locale ?? const Locale('en'),
  );

  static Future<Journey> launch(
    WidgetTester tester,
    Size size, {
    bool signedIn = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('bplayer-journey-'),
    ))!;
    final journey = Journey._(
      tester,
      directory,
      JourneyGateway(accountId: signedIn ? '1' : null),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await journey._close();
      await tester.runAsync(() => directory.delete(recursive: true));
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.runAsync(() async {
      for (var i = 1; i <= 3; i++) {
        final file = await File(
          'assets/audio/chapter-1.wav',
        ).copy('${directory.path}/local-$i.wav');
        journey.legacyTracks.add(
          Track(
            id: 'local-$i',
            title: 'Local chapter $i',
            kind: SourceKind.local,
            source: file.path,
            duration: const Duration(minutes: 2),
          ),
        );
      }
    });
    await journey._mount();
    return journey;
  }

  Future<AppServices> _open(String owner, SessionController session) async {
    final root = accountDirectory(directory, owner);
    await root.create(recursive: true);
    final repository = await SqliteLibrary.open(
      databaseFactoryFfiNoIsolate,
      '${root.path}/library.sqlite',
    );
    final backupStore = SqliteBackupStore(repository.database, root);
    await backupStore.applyPendingRestore();
    final settings = SettingsController(
      store: FilePreferences(File('${root.path}/language.preference')),
    );
    await settings.load();
    final resolver = LocalFirstResolver(repository, FakeModeResolver());
    engine = JourneyEngine();
    videoOutput = FakeVideoOutput();
    final player = PlayerController(
      engine,
      resolver,
      repository,
      videoOutput: videoOutput,
    );
    final library = LibraryController(repository);
    await library.load();
    await player.restore(library.albums);
    final downloads = DownloadController(
      repository,
      resolver,
      Directory('${root.path}/offline'),
      isInUse: (id) => player.current?.id == id,
    );
    await downloads.restore(library.albums);
    return AppServices(
      repository: repository,
      library: library,
      player: player,
      downloads: downloads,
      settings: settings,
      session: session,
      ownsSession: false,
      discovery: DiscoveryController(live: catalog),
      following: FollowingController(
        following: creators,
        creators: creators,
        relations: creators,
        favorites: repository,
        account: session,
      ),
      history: HistoryController(repository, player),
      backup: BackupController(
        store: backupStore,
        files: backupFiles,
        persistPlayback: player.persist,
      ),
    );
  }

  Future<void> _mount() async {
    final session = SessionController(gateway);
    runtime = AccountRuntime(
      session: session,
      open: (owner) => _open(owner, session),
    );
    await tester.pumpWidget(AccountApp(runtime: runtime));
    await until(
      () => gateway.accountId == null
          ? find.text(l10n.accountLoginHeading).evaluate().isNotEmpty
          : find.byType(BPlayerApp).evaluate().isNotEmpty,
      'account gate or restored workspace',
    );
  }

  Future<void> restart() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await _close();
    await _mount();
  }

  Future<void> _close() async {
    var closed = false;
    // Drain both the widget-test microtasks and real filesystem work.
    final closing = runtime.close().whenComplete(() => closed = true);
    await until(() => closed, 'account workspace shutdown');
    await closing;
    runtime.dispose();
  }

  Future<void> until(bool Function() ready, String description) async {
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      expect(tester.takeException(), isNull, reason: description);
      if (ready()) {
        await settle();
        expect(tester.takeException(), isNull, reason: description);
        return;
      }
    }
    fail('Timed out waiting for $description');
  }

  Future<void> tap(Finder target) async {
    await until(() => target.evaluate().isNotEmpty, 'control $target');
    await tester.ensureVisible(target);
    await settle();
    expect(
      target.hitTestable(),
      findsOneWidget,
      reason: 'Control must be reachable',
    );
    await tester.tap(target);
    await settle();
    expect(tester.takeException(), isNull);
  }

  Future<void> settle() async {
    // pumpAndSettle alone advances fake time without yielding to real I/O.
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      expect(tester.takeException(), isNull);
      if (!tester.binding.hasScheduledFrame) return;
    }
    fail('App did not settle after yielding to filesystem and database work');
  }

  Future<void> reveal(Finder target, Finder scrollable, double delta) async {
    await tester.scrollUntilVisible(target, delta, scrollable: scrollable);
    await settle();
  }

  Future<void> navigate(String label) => tap(
    find.descendant(
      of: find.byWidgetPredicate(
        (widget) =>
            widget is TideBottomNavigation || widget is TideNavigationRail,
      ),
      matching: find.text(label),
    ),
  );

  Future<void> saveName(String name) async {
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      name,
    );
    await tap(find.widgetWithText(FilledButton, l10n.save));
  }

  Future<void> openLegacyAlbum() async {
    await tester.runAsync(() async {
      await services.repository.saveAlbum(
        Album(
          id: 'legacy-local-album',
          title: legacyAlbumTitle,
          tracks: legacyTracks,
        ),
      );
      await services.library.load();
    });
    await settle();
    await tap(find.text(legacyAlbumTitle));
    expect(services.library.selected!.tracks, hasLength(3));
    expect(find.text(l10n.playAlbum), findsOneWidget);
  }

  Future<void> playAlbum() async {
    await tap(find.text(l10n.playAlbum));
    await until(() => services.player.isPlaying, 'album playback');
  }

  Future<void> openPlayer() async {
    if (find.byType(MiniPlayer).evaluate().isNotEmpty) {
      await tap(find.byType(MiniPlayer));
    }
    expect(find.byType(PlayerView), findsOneWidget);
  }

  Future<void> leavePlayer() async {
    final close = find.byTooltip(l10n.closePlayer);
    if (close.evaluate().isNotEmpty) await tap(close);
  }

  Future<void> login() async {
    await tap(find.text(l10n.newQr));
    await tester.pump(const Duration(seconds: 3));
    await until(() => runtime.services != null, 'verified account workspace');
  }
}
