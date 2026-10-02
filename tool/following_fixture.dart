import 'dart:async';
import 'dart:io';

import 'package:bplayer/core/following.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/discovery/discovery_hub.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:bplayer/shared/widgets/artwork.dart';
import 'package:flutter/material.dart';

import '../test/support/following_fixture.dart';
import 'artwork_fixture.dart';
import 'native_capture.dart';

/// Native rendering of real Discover/Following widgets with synthetic account
/// state, memory-only lists and original generated art. No live API or vault.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final fixture = await createFollowingFixture(
    surface:
        Platform.environment['BPLAYER_FIXTURE_SURFACE'] ??
        const String.fromEnvironment(
          'BPLAYER_FIXTURE_SURFACE',
          defaultValue: 'following',
        ),
    locale:
        Platform.environment['BPLAYER_FIXTURE_LOCALE'] ??
        const String.fromEnvironment(
          'BPLAYER_FIXTURE_LOCALE',
          defaultValue: 'en',
        ),
    dark: const bool.fromEnvironment('BPLAYER_FIXTURE_DARK'),
    textScale:
        double.tryParse(
          const String.fromEnvironment(
            'BPLAYER_FIXTURE_TEXT_SCALE',
            defaultValue: '1',
          ),
        ) ??
        1,
  );
  runApp(NativeCapture(child: fixture.widget));
}

class FollowingFixture {
  FollowingFixture(
    this.base,
    this.account,
    this.catalog,
    this.controller,
    this.textScale,
  );
  final ArtworkFixture base;
  final FixtureAccount account;
  final FollowingFixtureCatalog catalog;
  final FollowingController controller;
  final double textScale;
  Widget get widget => ArtworkScope(
    provider: base.artwork,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: base.services.settings.locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff386854),
          brightness: base.dark ? Brightness.dark : Brightness.light,
        ),
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        appBar: AppBar(
          title: const Text(
            'FOLLOWING FIXTURE · SYNTHETIC',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: DiscoveryHub(
          discovery: base.services.discovery,
          library: base.services.library,
          following: controller,
          initialFollowing: true,
          onImported: () {},
          onAccount: () {},
        ),
      ),
    ),
  );
  Future<void> close() async {
    controller.dispose();
    account.dispose();
    await base.services.close();
  }
}

Future<FollowingFixture> createFollowingFixture({
  String surface = 'following',
  String locale = 'en',
  bool dark = false,
  double textScale = 1,
}) async {
  final base = await createArtworkFixture(
    surface: 'library',
    locale: locale,
    dark: dark,
  );
  final account = FixtureAccount();
  final catalog = FollowingFixtureCatalog(
    covers: base.services.library.albums
        .where((album) => !album.isLike)
        .map((album) => album.cover!)
        .toList(),
    total: surface == 'empty' ? 0 : 53,
  )..relation = CreatorRelation.following;
  final controller = FollowingController(
    following: catalog,
    creators: catalog,
    relations: catalog,
    favorites: FollowingFavoriteFixture(),
    account: account,
  );
  await controller.loadFollowing();
  if (surface == 'after-pending-unfollow' || surface == 'after-read-error') {
    catalog.delayedRelationWrite = Completer<void>();
    final creator = controller.followed.first;
    final pending = controller.unfollowCreator(
      creator,
      expectedScopeRevision: controller.scopeRevision,
    );
    if (surface == 'after-read-error') {
      catalog.relationFailure = const AppFailure.localized(
        MessageKey.networkFailed,
      );
      await controller.openCreator(creator);
      catalog.relationFailure = null;
    } else {
      await controller.openCreator(controller.followed[1]);
    }
    catalog.delayedRelationWrite!.complete();
    await pending;
  } else if (surface == 'videos' || surface == 'playlists') {
    await controller.openCreator(controller.followed.first);
    if (surface == 'playlists') {
      await controller.setContent(CreatorContent.collections);
    }
  } else if (surface == 'error') {
    catalog.followingFailure = const AppFailure.localized(
      MessageKey.riskRejected,
    );
    await controller.loadFollowing();
  } else if (surface == 'signed-out') {
    account.change(false);
  }
  return FollowingFixture(base, account, catalog, controller, textScale);
}
