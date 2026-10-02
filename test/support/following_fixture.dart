import 'dart:async';

import 'package:bplayer/core/artwork.dart';
import 'package:bplayer/core/catalog.dart';
import 'package:bplayer/core/following.dart';
import 'package:bplayer/core/models.dart';
import 'package:flutter/foundation.dart';

class FixtureAccount extends ChangeNotifier implements AccountScope {
  FixtureAccount({this.signedIn = true});
  @override
  bool signedIn;
  @override
  int accountRevision = 0;
  void change(bool value) {
    signedIn = value;
    accountRevision++;
    notifyListeners();
  }
}

class FollowingFavoriteFixture implements FavoriteCreatorRepository {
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

class FollowingFixtureCatalog
    implements FollowingCatalog, CreatorCatalog, CreatorRelationCatalog {
  FollowingFixtureCatalog({this.covers = const [], this.total = 53});
  final List<CoverUri> covers;
  int total;
  String owner = '900';
  AppFailure? followingFailure;
  AppFailure? creatorFailure;
  AppFailure? relationFailure;
  CreatorRelation relation = CreatorRelation.notFollowing;
  final relationReads = <String>[];
  final relationWrites = <(String, bool)>[];
  Completer<void>? delayedRelationWrite;
  final followingPages = <int>[];
  final expectedAccounts = <String?>[];
  final videoPages = <(String, int)>[];
  final collectionPages = <(String, int)>[];
  final requests = <CatalogRequest?>[];
  Future<FollowingPage> Function(int page)? delayedFollowing;
  Future<CreatorVideoPage> Function(String id, int page)? delayedVideos;
  Future<CollectionPage> Function(String id, int page)? delayedCollections;
  Future<CreatorRelation> Function(String id)? delayedRelation;
  CoverUri? cover(int index) =>
      covers.isEmpty ? null : covers[index % covers.length];
  @override
  Future<FollowingPage> followings({
    int page = 1,
    String? expectedAccountId,
    CatalogRequest? request,
  }) async {
    followingPages.add(page);
    expectedAccounts.add(expectedAccountId);
    requests.add(request);
    if (followingFailure != null) throw followingFailure!;
    if (delayedFollowing != null) return delayedFollowing!(page);
    final start = (page - 1) * followingPageSize;
    final length = (total - start).clamp(0, followingPageSize);
    return FollowingPage(
      List.generate(
        length,
        (i) => FollowedCreator(
          id: '${start + i + 1}',
          name: 'Reader ${start + i + 1} · 原创有声读物',
          avatar: cover(i),
        ),
      ),
      accountId: owner,
      page: page,
      total: total,
    );
  }

  @override
  Future<CreatorVideoPage> creatorVideos(
    String creatorId, {
    int page = 1,
    CatalogRequest? request,
  }) async {
    videoPages.add((creatorId, page));
    requests.add(request);
    if (creatorFailure != null) throw creatorFailure!;
    if (delayedVideos != null) return delayedVideos!(creatorId, page);
    return CreatorVideoPage(
      List.generate(
        page == 1 ? 30 : 1,
        (index) => Track(
          id: 'video:$creatorId:$page:$index',
          title: 'Narrated chapter $page-${index + 1} · 原创章节',
          kind: SourceKind.bilibili,
          source: 'BV1xx411c7mD',
          author: 'Reader $creatorId',
          creatorId: creatorId,
          cover: cover(index),
        ),
      ),
      page: page,
      total: 31,
    );
  }

  @override
  Future<CollectionPage> creatorCollections(
    String creatorId, {
    int page = 1,
    CatalogRequest? request,
  }) async {
    collectionPages.add((creatorId, page));
    requests.add(request);
    if (creatorFailure != null) throw creatorFailure!;
    if (delayedCollections != null) return delayedCollections!(creatorId, page);
    return CollectionPage(
      List.generate(
        page == 1 ? 20 : 1,
        (index) => CatalogCollection(
          id: '${page * 20 + index}',
          creatorId: creatorId,
          title: 'Original playlist $page-${index + 1} · 原创合集',
          kind: index.isEven ? CollectionKind.season : CollectionKind.series,
          videoCount: 3,
          cover: cover(index),
        ),
      ),
      hasMore: page == 1,
    );
  }

  @override
  Future<CreatorRelation> creatorRelation(
    String creatorId, {
    CatalogRequest? request,
  }) async {
    relationReads.add(creatorId);
    requests.add(request);
    if (relationFailure != null) throw relationFailure!;
    if (delayedRelation != null) return delayedRelation!(creatorId);
    return relation;
  }

  @override
  Future<void> setCreatorFollowed(
    String creatorId, {
    required bool followed,
    CatalogRequest? request,
  }) async {
    relationWrites.add((creatorId, followed));
    requests.add(request);
    if (relationFailure != null) throw relationFailure!;
    await delayedRelationWrite?.future;
    relation = followed
        ? CreatorRelation.following
        : CreatorRelation.notFollowing;
  }
}
