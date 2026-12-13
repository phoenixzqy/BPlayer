import 'package:flutter/foundation.dart';
import 'artwork.dart';
import 'catalog.dart';
import 'models.dart';
import 'catalog_request.dart';
export 'catalog_request.dart';

const followingPageSize = 50;
const creatorVideoPageSize = 30;
const favoriteCreatorLimit = 200;
const followingCacheLimit = 5000;

typedef FollowingSnapshot = ({
  List<FollowedCreator> creators,
  int page,
  int total,
  DateTime syncedAt,
});

abstract interface class FollowingCache {
  String get accountId;
  Future<FollowingSnapshot?> read();
  Future<void> write(FollowingSnapshot snapshot);
}

/// Explicit device-local bookmarks, independent of account-scoped following pages.
abstract interface class FavoriteCreatorRepository {
  Future<List<FollowedCreator>> loadFavoriteCreators();
  Future<void> saveFavoriteCreator(FollowedCreator creator);
  Future<void> removeFavoriteCreator(String id);
}

abstract interface class AccountScope implements Listenable {
  bool get signedIn;
  int get accountRevision;
}

class FollowedCreator {
  const FollowedCreator({required this.id, required this.name, this.avatar});
  final String id;
  final String name;
  final CoverUri? avatar;
}

class FollowingPage {
  const FollowingPage(
    this.creators, {
    required this.accountId,
    required this.page,
    required this.total,
  });
  final List<FollowedCreator> creators;

  /// Public account identity, memory-only; never a cookie or credential.
  final String accountId;
  final int page;
  final int total;
  bool get hasMore => page * followingPageSize < total;
}

class CreatorVideoPage {
  const CreatorVideoPage(
    this.videos, {
    required this.page,
    required this.total,
  });
  final List<Track> videos;
  final int page;
  final int total;
  bool get hasMore => page * creatorVideoPageSize < total;
}

enum CreatorRelation {
  notFollowing,
  following,
  blocked;

  bool get isFollowing => this == CreatorRelation.following;
}

abstract interface class CreatorRelationCatalog {
  Future<CreatorRelation> creatorRelation(
    String creatorId, {
    CatalogRequest? request,
  });

  Future<void> setCreatorFollowed(
    String creatorId, {
    required bool followed,
    CatalogRequest? request,
  });
}

abstract interface class FollowingCatalog {
  Future<FollowingPage> followings({
    int page = 1,
    String? expectedAccountId,
    CatalogRequest? request,
  });
}

abstract interface class CreatorVideoCatalog {
  Future<CreatorVideoPage> creatorVideos(
    String creatorId, {
    int page = 1,
    CatalogRequest? request,
  });
}

abstract interface class CreatorCatalog implements CreatorVideoCatalog {
  Future<CollectionPage> creatorCollections(
    String creatorId, {
    int page = 1,
    CatalogRequest? request,
  });
}
