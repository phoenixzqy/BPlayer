import 'dart:io';

import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/core/following.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:flutter/material.dart';

import '../test/support/following_fixture.dart';
import 'artwork_fixture.dart';
import 'native_capture.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final base = await createArtworkFixture(
    locale: Platform.environment['BPLAYER_FIXTURE_LOCALE'] ?? 'en',
  );
  final catalog = FollowingFixtureCatalog(
    covers: base.services.library.albums
        .where((album) => !album.isLike)
        .map((album) => album.cover!)
        .toList(),
  );
  final following = FollowingController(
    following: catalog,
    creators: catalog,
    account: FixtureAccount(),
    favorites: _FavoriteStore(),
  );
  await following.loadFollowing();
  await following.toggleFavorite(following.followed.first);
  final services = AppServices(
    library: base.services.library,
    player: base.services.player,
    discovery: base.services.discovery,
    downloads: base.services.downloads,
    session: base.services.session,
    repository: base.services.repository,
    settings: base.services.settings,
    http: base.services.http,
    following: following,
  );
  void selectFollowing(Duration _) {
    TabBar? followingTab;
    void visit(Element element) {
      final widget = element.widget;
      if (widget is TabBar &&
          widget.tabs.any(
            (tab) => tab.key == const ValueKey('discovery-following-tab'),
          )) {
        followingTab = widget;
      }
      element.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement!.visitChildren(visit);
    final select = followingTab?.onTap;
    if (select == null) {
      throw StateError('The synthetic following tab is unavailable.');
    }
    select(1);
  }

  var scheduled = false;
  runApp(
    NativeCapture(
      child: Builder(
        builder: (context) {
          if (!scheduled) {
            scheduled = true;
            WidgetsBinding.instance.addPostFrameCallback(selectFollowing);
          }
          return ArtworkFixture(
            services,
            base.artwork,
            AppDestination.discover,
            false,
          ).widget;
        },
      ),
    ),
  );
}

class _FavoriteStore implements FavoriteCreatorRepository {
  final entries = <String, FollowedCreator>{};
  @override
  Future<List<FollowedCreator>> loadFavoriteCreators() async =>
      entries.values.toList();
  @override
  Future<void> saveFavoriteCreator(FollowedCreator creator) async {
    entries[creator.id] = creator;
  }

  @override
  Future<void> removeFavoriteCreator(String id) async {
    entries.remove(id);
  }
}
