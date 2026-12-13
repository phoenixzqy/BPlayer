import 'dart:async';
import 'dart:io';

import 'package:bplayer/core/following.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/following/following_controller.dart';
import 'package:bplayer/infrastructure/storage/file_following_cache.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/following_fixture.dart';

void main() {
  test(
    'restores account pages, filters the cache, throttles and refreshes',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'following-cache-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/following.json');
      final store = FileFollowingCache(file, accountId: '900');
      final account = FixtureAccount();
      addTearDown(account.dispose);
      final catalog = FollowingFixtureCatalog();
      var now = DateTime.utc(2026);
      var authorized = true;
      FollowingController open() => FollowingController(
        following: catalog,
        creators: catalog,
        account: account,
        cache: store,
        cacheAuthorized: () => authorized,
        now: () => now,
      );

      final first = open();
      await first.activate();
      await first.loadNextFollowing();
      expect(first.followed, hasLength(53));
      expect(catalog.followingPages, [1, 2]);
      first.dispose();

      await expectLater(
        FileFollowingCache(file, accountId: '100').read(),
        throwsFormatException,
      );
      final restored = open();
      addTearDown(restored.dispose);
      await restored.activate();
      expect(catalog.followingPages, [1, 2]);
      expect(restored.followingPage, 2);
      restored.setFilter('reader 51');
      expect(restored.filteredCreators.single.id, '51');

      now = now.add(const Duration(minutes: 5));
      final pending = Completer<FollowingPage>();
      catalog.delayedFollowing = (_) => pending.future;
      final refresh = restored.activate();
      expect(restored.syncingFollowing, isTrue);
      expect(restored.followed, hasLength(53));
      pending.completeError(
        const AppFailure.localized(MessageKey.riskRejected),
      );
      await refresh;
      expect(restored.followingError?.key, MessageKey.riskRejected);
      await restored.activate();
      expect(catalog.followingPages, [1, 2, 1]);

      catalog.delayedFollowing = null;
      catalog.total = 49;
      await restored.syncFollowing();
      expect(catalog.followingPages, [1, 2, 1, 1]);
      expect(restored.followed, hasLength(49));
      expect((await store.read())?.total, 49);
      authorized = false;
      account.change(true);
      await restored.activate();
      expect(restored.followed, isEmpty);
      expect(catalog.followingPages, [1, 2, 1, 1]);
    },
  );
}
