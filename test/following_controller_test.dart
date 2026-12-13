import 'dart:async';
import 'package:bplayer/core/following.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/session.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/following_fixture.dart';

class DelayedLogout implements SessionGateway {
  final loggedOut = Completer<void>();
  @override
  Future<LoginState> restore() async => LoginState.signedIn;
  @override
  Future<LoginState> maintain() => restore();
  @override
  void cancelMaintenance() {}
  @override
  Future<void> logout() => loggedOut.future;
  @override
  Future<QrChallenge> generate() async =>
      const QrChallenge('https://example.invalid', 'fixture');
  @override
  Future<LoginState> poll(String key) async => LoginState.signedIn;
}

void main() {
  late FixtureAccount account;
  late DateTime now;
  late FollowingFixtureCatalog catalog;
  late FollowingController controller;
  setUp(() {
    account = FixtureAccount();
    now = DateTime.utc(2026);
    catalog = FollowingFixtureCatalog();
    controller = FollowingController(
      following: catalog,
      creators: catalog,
      account: account,
      now: () => now,
    );
  });
  tearDown(() {
    controller.dispose();
    account.dispose();
  });

  test(
    'explicit sync and loaded-page filtering never add network work',
    () async {
      expect(catalog.followingPages, isEmpty);
      await controller.loadFollowing();
      expect(controller.followed, hasLength(50));
      controller.setFilter('Reader 1 ·');
      expect(controller.filteredCreators, hasLength(1));
      expect(catalog.followingPages, [1]);
      await controller.loadFollowing(page: 2);
      expect(controller.followed, hasLength(3));
      expect(controller.filteredCreators, isEmpty);
      expect(controller.followingPage, 2);
      expect(controller.followingHasMore, isFalse);
      expect(catalog.expectedAccounts, [null, '900']);
      await controller.loadFollowing(page: 1);
      expect(controller.followed, hasLength(50));
    },
  );

  test(
    'failed refresh preserves previous page, filter and pagination with explicit error',
    () async {
      await controller.loadFollowing(page: 2);
      controller.setFilter('Reader 51');
      final saved = controller.followed;
      catalog.followingFailure = const AppFailure.localized(
        MessageKey.riskRejected,
      );
      await controller.loadFollowing();
      expect(controller.followed, same(saved));
      expect(controller.filter, 'Reader 51');
      expect(controller.followingPage, 2);
      expect(controller.followingError!.key, MessageKey.riskRejected);
      expect(controller.loadingFollowing, isFalse);
    },
  );

  test(
    'creator videos and playlists are separate reachable bounded pages',
    () async {
      await controller.openCreator(
        const FollowedCreator(id: '42', name: 'Reader'),
      );

      expect(controller.videos, hasLength(30));
      await controller.loadNextCreator();
      expect(controller.videos, hasLength(31));
      expect(controller.creatorHasMore, isFalse);
      await controller.setContent(CreatorContent.collections);
      expect(controller.videos, isEmpty);
      expect(controller.collections, hasLength(20));
      expect(controller.creatorPage, 1);
      await controller.loadNextCreator();
      expect(controller.collections, hasLength(21));
      expect(catalog.videoPages, [('42', 1), ('42', 2)]);
      expect(catalog.collectionPages, [('42', 1), ('42', 2)]);
      catalog.creatorFailure = const AppFailure.localized(
        MessageKey.networkFailed,
      );
      await controller.loadCreator();
      expect(controller.creatorPage, 2);
      expect(controller.collections, hasLength(21));
      expect(controller.creatorError!.key, MessageKey.networkFailed);
    },
  );

  test(
    'creator re-entry shows cached pages and syncs only after five minutes',
    () async {
      const creator = FollowedCreator(id: '42', name: 'Reader');
      await controller.openCreator(creator);
      await controller.loadNextCreator();
      controller.backToFollowing();
      now = now.add(const Duration(minutes: 4));
      await controller.openCreator(creator);
      expect(controller.videos, hasLength(31));
      expect(catalog.videoPages, [('42', 1), ('42', 2)]);

      final fresh = Completer<CreatorVideoPage>();
      catalog.delayedVideos = (_, _) => fresh.future;
      final firstPage = controller.videos.take(30).toList();
      controller.backToFollowing();
      now = now.add(const Duration(minutes: 1));
      final opening = controller.openCreator(creator);
      expect(controller.loadingCreator, isTrue);
      expect(controller.videos, hasLength(31));
      fresh.complete(CreatorVideoPage(firstPage, page: 1, total: 31));
      await opening;
      expect(controller.videos, hasLength(31));
      expect(controller.creatorPage, 2);
      expect(catalog.videoPages, [('42', 1), ('42', 2), ('42', 1)]);
      account.change(false);
      expect(controller.videos, isEmpty);
    },
  );

  test('signed-out discovery can browse public creator content', () async {
    account.change(false);
    await controller.openCreator(
      const FollowedCreator(id: '42', name: 'Reader'),
      allowAnonymous: true,
    );
    expect(controller.selected?.id, '42');
    expect(controller.videos, hasLength(30));
    expect(controller.creatorLoaded, isTrue);
    expect(controller.relation, isNull);
    await controller.setContent(CreatorContent.collections);
    expect(controller.collections, hasLength(20));
  });

  test(
    'relationship status and explicit mutations reconcile the loaded first page',
    () async {
      final scoped = FollowingController(
        following: catalog,
        creators: catalog,
        relations: catalog,
        account: account,
      );
      addTearDown(scoped.dispose);
      await scoped.loadFollowing();
      final creator = scoped.followed.first;
      catalog.relation = CreatorRelation.following;
      await scoped.openCreator(creator, allowAnonymous: true);
      expect(scoped.relation, CreatorRelation.following);
      expect(catalog.relationReads, [creator.id]);

      await scoped.setCreatorFollowed(false);
      expect(scoped.relation, CreatorRelation.notFollowing);
      expect(scoped.followed.any((item) => item.id == creator.id), isFalse);
      expect(scoped.followingTotal, 52);

      await scoped.setCreatorFollowed(true);
      expect(scoped.relation, CreatorRelation.following);
      expect(scoped.followed.first.id, creator.id);
      expect(scoped.followingTotal, 53);
      expect(catalog.relationWrites, [(creator.id, false), (creator.id, true)]);
    },
  );

  test('relationship mutation is single flight and preserves errors', () async {
    final scoped = FollowingController(
      following: catalog,
      creators: catalog,
      relations: catalog,
      account: account,
    );
    addTearDown(scoped.dispose);
    await scoped.openCreator(
      const FollowedCreator(id: '42', name: 'Reader'),
      allowAnonymous: true,
    );
    catalog.delayedRelationWrite = Completer<void>();
    final first = scoped.setCreatorFollowed(true);
    await scoped.setCreatorFollowed(true);
    expect(catalog.relationWrites, [('42', true)]);
    catalog.delayedRelationWrite!.complete();
    await first;

    catalog.delayedRelationWrite = null;
    catalog.relationFailure = const AppFailure.localized(
      MessageKey.riskRejected,
    );
    await scoped.setCreatorFollowed(false);
    expect(scoped.relation, CreatorRelation.following);
    expect(scoped.relationError?.key, MessageKey.riskRejected);
  });

  test(
    'rapid mode switch cancels and ignores the old creator response',
    () async {
      final old = Completer<CreatorVideoPage>();
      catalog.delayedVideos = (_, _) => old.future;
      final first = controller.openCreator(
        const FollowedCreator(id: '42', name: 'Reader'),
      );
      final request = catalog.requests.last!;
      await controller.setContent(CreatorContent.collections);
      expect(request.isCancelled, isTrue);
      expect(controller.collections, hasLength(20));
      old.complete(const CreatorVideoPage([], page: 1, total: 0));
      await first;
      expect(controller.content, CreatorContent.collections);
      expect(controller.collections, hasLength(20));
      expect(controller.creatorHasMore, isTrue);
    },
  );

  test(
    'creator switch and back discard both stale failures and data',
    () async {
      final old = Completer<CreatorVideoPage>();
      catalog.delayedVideos = (_, _) => old.future;
      final first = controller.openCreator(
        const FollowedCreator(id: '1', name: 'One'),
      );
      catalog.delayedVideos = null;
      await controller.openCreator(const FollowedCreator(id: '2', name: 'Two'));
      old.completeError(const AppFailure.localized(MessageKey.riskRejected));
      await first;
      expect(controller.selected!.id, '2');
      expect(controller.creatorError, isNull);
      expect(controller.videos.first.author, 'Reader 2');
      controller.backToFollowing();
      expect(controller.videos, isEmpty);
      expect(controller.selected, isNull);
    },
  );

  test(
    'logout and account switch clear sensitive state and ignore pending following',
    () async {
      await controller.loadFollowing();
      final old = Completer<FollowingPage>();
      catalog.delayedFollowing = (_) => old.future;
      final refreshing = controller.loadFollowing();
      final request = catalog.requests.last!;
      account.change(false);
      expect(controller.followed, isEmpty);
      expect(controller.followingLoaded, isFalse);
      expect(request.isCancelled, isTrue);
      account.change(true);
      catalog.delayedFollowing = null;
      catalog.owner = '901';
      await controller.loadFollowing();
      old.complete(
        const FollowingPage([], accountId: '900', page: 1, total: 0),
      );
      await refreshing;
      expect(controller.followed, hasLength(50));
      expect(controller.followingError, isNull);
      expect(catalog.expectedAccounts.last, isNull);
    },
  );

  test(
    'expired authorization clears old list even if session UI has not checked yet',
    () async {
      await controller.loadFollowing();
      catalog.followingFailure = const AppFailure.localized(
        MessageKey.loginRequired,
      );
      await controller.loadFollowing();
      expect(controller.followed, isEmpty);
      expect(controller.signedIn, isFalse);
      expect(controller.followingError!.key, MessageKey.loginRequired);
      final calls = catalog.followingPages.length;
      await controller.loadFollowing();
      expect(catalog.followingPages.length, calls);
    },
  );

  test('unexpected account identity cannot mix following lists', () async {
    await controller.loadFollowing();
    catalog.owner = '901';
    await controller.loadFollowing(page: 2);
    expect(controller.followed, isEmpty);
    expect(controller.followingError!.key, MessageKey.followingAccountChanged);
    await controller.loadFollowing();
    expect(controller.followed, hasLength(50));
  });

  test(
    'duplicate sync is single flight and disposal cancels without notification',
    () async {
      final waiting = Completer<FollowingPage>();
      catalog.delayedFollowing = (_) => waiting.future;
      final pending = controller.loadFollowing();
      await controller.loadFollowing();
      expect(catalog.followingPages, [1]);
      final separate = FollowingController(
        following: catalog,
        creators: catalog,
        account: account,
      );
      final other = separate.loadFollowing();
      final token = catalog.requests.last!;
      separate.dispose();
      expect(token.isCancelled, isTrue);
      waiting.complete(
        const FollowingPage([], accountId: '900', page: 1, total: 0),
      );
      await Future.wait([pending, other]);
    },
  );

  test(
    'real session invalidates account data before slow logout completes',
    () async {
      final gateway = DelayedLogout();
      final session = SessionController(gateway);
      await session.restore();
      final scoped = FollowingController(
        following: catalog,
        creators: catalog,
        account: session,
      );
      await scoped.loadFollowing();
      final logout = session.logout();
      expect(scoped.followed, isEmpty);
      expect(scoped.signedIn, isFalse);
      gateway.loggedOut.complete();
      await logout;
      scoped.dispose();
      session.dispose();
    },
  );
}
