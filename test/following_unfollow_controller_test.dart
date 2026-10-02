import 'dart:async';

import 'package:bplayer/core/following.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/following_fixture.dart';

void main() {
  late FixtureAccount account;
  late FollowingFixtureCatalog catalog;
  late FollowingFavoriteFixture favorites;
  late FollowingController controller;
  setUp(() async {
    account = FixtureAccount();
    catalog = FollowingFixtureCatalog()..relation = CreatorRelation.following;
    favorites = FollowingFavoriteFixture();
    controller = FollowingController(
      following: catalog,
      creators: catalog,
      relations: catalog,
      favorites: favorites,
      account: account,
    );
    await controller.loadFollowing();
  });
  tearDown(() {
    controller.dispose();
    account.dispose();
  });

  Future<void> unfollow(FollowedCreator creator) => controller.unfollowCreator(
    creator,
    expectedScopeRevision: controller.scopeRevision,
  );

  test('list unfollow preserves local favorites and filter', () async {
    final creator = controller.followed.first;
    await controller.toggleFavorite(creator);
    controller.setFilter(creator.name);
    await unfollow(creator);
    expect(controller.filteredCreators, isEmpty);
    expect(controller.filter, creator.name);
    expect(controller.isFavorite(creator.id), isTrue);
    expect(favorites.entries[creator.id], creator);
    expect(catalog.relationReads, isEmpty);
    expect(catalog.videoPages, isEmpty);
    expect(catalog.followingPages, [1]);
    await unfollow(creator);
    expect(catalog.relationWrites, [(creator.id, false)]);
  });

  test(
    'list unfollow keeps current page and updates later-page count',
    () async {
      await controller.loadFollowing(page: 2);
      final creator = controller.followed.first;
      await unfollow(creator);
      expect(controller.followingPage, 2);
      expect(controller.followed, hasLength(2));
      expect(controller.followingTotal, 52);
      expect(controller.followingHasMore, isFalse);
    },
  );

  test('navigation cannot cancel or duplicate a pending mutation', () async {
    final first = controller.followed[0];
    final second = controller.followed[1];
    catalog.delayedRelationWrite = Completer<void>();
    final pending = unfollow(first);
    final request = catalog.requests.last!;
    await controller.openCreator(second);
    controller.backToFollowing();
    expect(request.isCancelled, isFalse);
    expect(controller.changingRelation, isTrue);
    await unfollow(second);
    await controller.loadFollowing(page: 2);
    expect(catalog.relationWrites, [(first.id, false)]);
    expect(catalog.followingPages, [1]);
    catalog.delayedRelationWrite!.complete();
    await pending;
    expect(controller.followed.any((c) => c.id == first.id), isFalse);
    expect(controller.followed.any((c) => c.id == second.id), isTrue);
    expect(controller.changingRelation, isFalse);
    expect(controller.relation, isNull);
  });

  test(
    'detail mutation remains single flight after returning to list',
    () async {
      final first = controller.followed.first;
      await controller.openCreator(first);
      catalog.delayedRelationWrite = Completer<void>();
      final pending = controller.setCreatorFollowed(false);
      controller.backToFollowing();
      await unfollow(controller.followed[1]);
      expect(catalog.relationWrites, [(first.id, false)]);
      catalog.delayedRelationWrite!.complete();
      await pending;
      expect(controller.followed, hasLength(49));
    },
  );

  test('account change cancels and ignores stale mutation result', () async {
    final creator = controller.followed.first;
    final oldScope = controller.scopeRevision;
    catalog.delayedRelationWrite = Completer<void>();
    final pending = unfollow(creator);
    final request = catalog.requests.last!;
    account.change(true);
    catalog.owner = '901';
    await controller.loadFollowing();
    expect(request.isCancelled, isTrue);
    await controller.unfollowCreator(creator, expectedScopeRevision: oldScope);
    expect(catalog.relationWrites, [(creator.id, false)]);
    catalog.delayedRelationWrite!.complete();
    await pending;
    expect(controller.followed, hasLength(50));
    expect(controller.followingTotal, 53);
    expect(controller.relationError, isNull);
    expect(controller.changingRelation, isFalse);
  });

  test(
    'expired login invalidates following without removing favorites',
    () async {
      final creator = controller.followed.first;
      await controller.toggleFavorite(creator);
      catalog.relationFailure = const AppFailure.localized(
        MessageKey.loginRequired,
      );
      await unfollow(creator);
      expect(controller.signedIn, isFalse);
      expect(controller.followed, isEmpty);
      expect(controller.followingError?.key, MessageKey.loginRequired);
      expect(controller.isFavorite(creator.id), isTrue);
    },
  );

  test('unknown creators cannot be unfollowed from a list snapshot', () async {
    await unfollow(const FollowedCreator(id: '999', name: 'Unknown'));
    expect(catalog.relationWrites, isEmpty);
  });

  test('disposed controllers ignore pending mutation failures', () async {
    final separate = FollowingController(
      following: catalog,
      creators: catalog,
      relations: catalog,
      account: account,
    );
    await separate.loadFollowing();
    catalog.delayedRelationWrite = Completer<void>();
    final pending = separate.unfollowCreator(
      separate.followed.first,
      expectedScopeRevision: separate.scopeRevision,
    );
    final request = catalog.requests.last!;
    separate.dispose();
    expect(request.isCancelled, isTrue);
    catalog.delayedRelationWrite!.completeError(
      const AppFailure.localized(MessageKey.networkFailed),
    );
    await pending;
    expect(separate.relationError, isNull);
  });
}
