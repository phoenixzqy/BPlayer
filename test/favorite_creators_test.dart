import 'dart:async';
import 'package:bplayer/core/following.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/following_fixture.dart';

class FavoriteFixture implements FavoriteCreatorRepository {
  final entries = <String, FollowedCreator>{};
  int reads = 0;
  bool failSave = false;
  bool failRead = false;
  Completer<List<FollowedCreator>>? pending;
  @override
  Future<List<FollowedCreator>> loadFavoriteCreators() async {
    reads++;
    if (failRead) throw const AppFailure.localized(MessageKey.operationFailed);
    return pending?.future ?? entries.values.toList();
  }

  @override
  Future<void> saveFavoriteCreator(FollowedCreator creator) async {
    if (failSave) throw const AppFailure.localized(MessageKey.operationFailed);
    entries[creator.id] = creator;
  }

  @override
  Future<void> removeFavoriteCreator(String id) async {
    if (failSave) throw const AppFailure.localized(MessageKey.operationFailed);
    entries.remove(id);
  }
}

void main() {
  late FixtureAccount account;
  late FollowingFixtureCatalog catalog;
  late FavoriteFixture favorites;
  late FollowingController controller;
  setUp(() {
    account = FixtureAccount();
    catalog = FollowingFixtureCatalog();
    favorites = FavoriteFixture();
    controller = FollowingController(
      following: catalog,
      creators: catalog,
      account: account,
      favorites: favorites,
    );
  });
  tearDown(() {
    controller.dispose();
    account.dispose();
  });

  test(
    'favorite list spans following pages, local filter never fetches or saves others',
    () async {
      expect(favorites.reads, 0);
      expect(catalog.followingPages, isEmpty);
      await controller.loadFollowing();
      await controller.toggleFavorite(controller.followed.first);
      await controller.loadFollowing(page: 2);
      await controller.toggleFavorite(controller.followed.first);
      expect(favorites.entries.keys, ['1', '51']);
      expect(controller.followed, hasLength(3));
      await controller.showFavorites(true);
      expect(controller.filteredCreators.map((c) => c.id), ['1', '51']);
      controller.setFilter('Reader 1 ·');
      expect(controller.filteredCreators.single.id, '1');
      expect(catalog.followingPages, [1, 2]);
      expect(favorites.entries, hasLength(2));
      await controller.toggleFavorite(controller.filteredCreators.single);
      expect(controller.filteredCreators, isEmpty);
      expect(favorites.entries.keys, ['51']);
    },
  );

  test(
    'logout clears account pages but explicit favorites remain reachable offline',
    () async {
      await controller.loadFollowing();
      await controller.toggleFavorite(controller.followed.first);
      await controller.openCreator(controller.followed[1]);
      account.change(false);
      expect(controller.followed, isEmpty);
      expect(controller.videos, isEmpty);
      expect(controller.selected, isNull);
      await controller.showFavorites(true);
      expect(controller.filteredCreators.single.id, '1');
      await controller.openCreator(controller.filteredCreators.single);
      expect(controller.videos, hasLength(30));
      account.change(true);
      expect(controller.selected, isNull);
      expect(controller.videos, isEmpty);
      expect(controller.favoriteCreators.single.id, '1');
      expect(favorites.entries, hasLength(1));
    },
  );

  test('save/remove failures retain local state and surface errors', () async {
    await controller.loadFollowing();
    final creator = controller.followed.first;
    favorites.failSave = true;
    await controller.toggleFavorite(creator);
    expect(controller.isFavorite(creator.id), isFalse);
    expect(controller.favoriteError!.key, MessageKey.operationFailed);
    favorites.failSave = false;
    await controller.toggleFavorite(creator);
    expect(controller.isFavorite(creator.id), isTrue);
    favorites.failSave = true;
    await controller.toggleFavorite(creator);
    expect(controller.isFavorite(creator.id), isTrue);
    expect(controller.savingFavorite, isFalse);
  });

  test('failed favorites read cannot overwrite saved favorites', () async {
    favorites.entries['1'] = const FollowedCreator(id: '1', name: 'Saved');
    favorites.failRead = true;
    await controller.toggleFavorite(
      const FollowedCreator(id: '1', name: 'New'),
    );
    expect(favorites.entries['1']!.name, 'Saved');
    expect(controller.favoritesLoaded, isFalse);
    expect(controller.favoriteError, isNotNull);
  });

  test(
    'account switch during local read cancels following before any network',
    () async {
      favorites.pending = Completer<List<FollowedCreator>>();
      final loading = controller.loadFollowing();
      final duplicate = controller.loadFollowing();
      account.change(false);
      favorites.pending!.complete([]);
      await Future.wait([loading, duplicate]);
      expect(catalog.followingPages, isEmpty);
      expect(controller.followed, isEmpty);
      expect(controller.loadingFollowing, isFalse);
    },
  );

  test(
    'authorization failure while browsing a favorite stays visible without deleting it',
    () async {
      await controller.loadFollowing();
      await controller.toggleFavorite(controller.followed.first);
      await controller.showFavorites(true);
      catalog.creatorFailure = const AppFailure.localized(
        MessageKey.loginRequired,
      );
      await controller.openCreator(controller.favoriteCreators.single);
      expect(controller.favoriteError!.key, MessageKey.loginRequired);
      expect(controller.favoriteCreators, hasLength(1));
      expect(controller.followed, isEmpty);
      expect(controller.selected, isNull);
    },
  );
}
