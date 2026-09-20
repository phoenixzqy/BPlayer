import 'dart:async';
import 'package:flutter/foundation.dart';
import 'artwork.dart';
import 'catalog.dart';
import 'models.dart';

const followingPageSize = 50;
const creatorVideoPageSize = 30;

abstract interface class AccountScope implements Listenable {
  bool get signedIn;
  int get accountRevision;
}

/// Per-operation cancellation, independent of provider or HTTP libraries.
class CatalogRequest {
  final _cancelled = Completer<void>();
  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;
  void cancel() {
    if (!isCancelled) _cancelled.complete();
  }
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
