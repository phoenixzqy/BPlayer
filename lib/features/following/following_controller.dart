import 'package:flutter/foundation.dart';

import '../../core/catalog.dart';
import '../../core/following.dart';
import '../../core/models.dart';

enum CreatorContent { videos, collections }

/// Only one page per list is retained; every later provider page remains reachable.
class FollowingController extends ChangeNotifier {
  FollowingController({
    required this.following,
    required this.creators,
    required this.account,
    this.favorites,
    this.relations,
  }) {
    _revision = account.accountRevision;
    _signedIn = account.signedIn;
    account.addListener(_accountChanged);
  }
  final FollowingCatalog following;
  final CreatorCatalog creators;
  final AccountScope account;
  final FavoriteCreatorRepository? favorites;
  final CreatorRelationCatalog? relations;
  List<FollowedCreator> favoriteCreators = [];
  bool favoritesOnly = false;
  bool favoritesLoaded = false;
  bool loadingFavorites = false;
  bool savingFavorite = false;
  AppMessage? favoriteError;
  bool isFavorite(String id) => favoriteCreators.any((item) => item.id == id);
  Future<void> showFavorites(bool value) async {
    favoritesOnly = value;
    filter = '';
    backToFollowing(notify: false);
    notifyListeners();
    if (value) await loadFavorites();
  }

  Future<void> loadFavorites() async {
    if (_disposed || loadingFavorites || savingFavorite || favorites == null) {
      return;
    }
    loadingFavorites = true;
    favoriteError = null;
    notifyListeners();
    try {
      final result = await favorites!.loadFavoriteCreators();
      if (_disposed) return;
      favoriteCreators = List.unmodifiable(result.take(favoriteCreatorLimit));
      favoritesLoaded = true;
    } catch (error) {
      if (!_disposed) favoriteError = _message(error);
    } finally {
      loadingFavorites = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> toggleFavorite(FollowedCreator creator) async {
    if (_disposed || savingFavorite || loadingFavorites || favorites == null) {
      return;
    }
    if (!favoritesLoaded) {
      await loadFavorites();
      if (_disposed || !favoritesLoaded) return;
    }
    savingFavorite = true;
    favoriteError = null;
    notifyListeners();
    try {
      if (isFavorite(creator.id)) {
        await favorites!.removeFavoriteCreator(creator.id);
        if (_disposed) return;
        favoriteCreators = favoriteCreators
            .where((c) => c.id != creator.id)
            .toList();
      } else {
        if (favoriteCreators.length >= favoriteCreatorLimit) {
          throw const AppFailure.localized(MessageKey.favoriteLimit);
        }
        await favorites!.saveFavoriteCreator(creator);
        if (_disposed) return;
        favoriteCreators = [creator, ...favoriteCreators];
      }
    } catch (error) {
      if (!_disposed) favoriteError = _message(error);
    } finally {
      savingFavorite = false;
      if (!_disposed) notifyListeners();
    }
  }

  late int _revision;
  late bool _signedIn;
  bool _authorizationLost = false;
  bool _disposed = false;
  String? _accountId;
  int scopeRevision = 0;
  CatalogRequest? _followingRequest;
  CatalogRequest? _creatorRequest;
  CatalogRequest? _relationRequest;
  CatalogRequest? _relationMutationRequest;
  bool _publicCreator = false;
  List<FollowedCreator> followed = [];
  List<Track> videos = [];
  List<CatalogCollection> collections = [];
  FollowedCreator? selected;
  CreatorContent content = CreatorContent.videos;
  String filter = '';
  int followingPage = 1;
  int followingTotal = 0;
  bool followingHasMore = false;
  bool followingLoaded = false;
  int creatorPage = 1;
  bool creatorHasMore = false;
  bool creatorLoaded = false;
  AppMessage? followingError;
  AppMessage? creatorError;
  AppMessage? relationError;
  CreatorRelation? relation;
  bool get signedIn => _signedIn && !_authorizationLost;
  bool get loadingFollowing => _followingRequest != null;
  bool get loadingCreator => _creatorRequest != null;
  bool get loadingRelation =>
      _relationRequest != null || _relationMutationRequest != null;
  bool get changingRelation => _relationMutationRequest != null;
  bool get canUnfollowFromList =>
      signedIn && canManageRelation && !loadingFollowing && !loadingRelation;
  bool get canManageRelation => relations != null;
  List<FollowedCreator> get filteredCreators {
    final needle = filter.trim().toLowerCase();
    return (favoritesOnly ? favoriteCreators : followed)
        .where((item) => item.name.toLowerCase().contains(needle))
        .toList();
  }

  void setFilter(String value) {
    filter = value;
    notifyListeners();
  }

  void _accountChanged() {
    if (_revision == account.accountRevision && _signedIn == account.signedIn) {
      return;
    }
    _revision = account.accountRevision;
    _signedIn = account.signedIn;
    _authorizationLost = false;
    _clear();
    notifyListeners();
  }

  void _clear() {
    scopeRevision++;
    _relationMutationRequest?.cancel();
    _relationMutationRequest = null;
    _followingRequest?.cancel();
    _followingRequest = null;
    _accountId = null;
    followed = [];
    filter = '';
    followingPage = 1;
    followingTotal = 0;
    followingHasMore = false;
    followingLoaded = false;
    followingError = null;
    backToFollowing(notify: false);
  }

  void backToFollowing({bool notify = true}) {
    _creatorRequest?.cancel();
    _creatorRequest = null;
    _relationRequest?.cancel();
    _relationRequest = null;
    _publicCreator = false;
    selected = null;
    videos = [];
    collections = [];
    creatorPage = 1;
    creatorHasMore = false;
    creatorLoaded = false;
    creatorError = null;
    relation = null;
    relationError = null;
    if (notify) notifyListeners();
  }

  AppMessage _message(Object error) => error is AppFailure
      ? error.presentation
      : const AppMessage(MessageKey.providerUnavailable);
  bool _accountFailure(AppMessage message) {
    if (message.key != MessageKey.loginRequired &&
        message.key != MessageKey.followingAccountChanged) {
      return false;
    }
    _clear();
    _authorizationLost = message.key == MessageKey.loginRequired;
    followingError = message;
    if (favoritesOnly) favoriteError = message;
    return true;
  }

  Future<void> loadFollowing({int page = 1}) async {
    if (_disposed || loadingFollowing || changingRelation || page < 1) return;
    if (!signedIn) {
      followingError = const AppMessage(MessageKey.loginRequired);
      notifyListeners();
      return;
    }
    final request = CatalogRequest();
    _followingRequest = request;
    followingError = null;
    notifyListeners();
    try {
      if (!favoritesLoaded && favorites != null) await loadFavorites();
      if (_disposed || request.isCancelled || !signedIn) return;
      final result = await following.followings(
        page: page,
        expectedAccountId: _accountId,
        request: request,
      );
      if (_disposed || request.isCancelled) return;
      if (_accountId != null && _accountId != result.accountId) {
        throw const AppFailure.localized(MessageKey.followingAccountChanged);
      }
      if (result.page != page || result.creators.length > followingPageSize) {
        throw const AppFailure.localized(MessageKey.unexpectedResponse);
      }
      _accountId = result.accountId;
      followed = result.creators;
      followingPage = page;
      followingTotal = result.total;
      followingHasMore = result.hasMore;
      followingLoaded = true;
    } catch (error) {
      if (_disposed || request.isCancelled) return;
      final message = _message(error);
      if (!_accountFailure(message)) followingError = message;
    } finally {
      if (identical(request, _followingRequest)) _followingRequest = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> openCreator(
    FollowedCreator creator, {
    bool allowAnonymous = false,
  }) async {
    if ((!signedIn && !favoritesOnly && !allowAnonymous) || _disposed) return;
    backToFollowing(notify: false);
    _publicCreator = allowAnonymous;
    selected = creator;
    content = CreatorContent.videos;
    await Future.wait([
      loadCreator(),
      if (signedIn && relations != null) loadRelation(),
    ]);
  }

  Future<void> setContent(CreatorContent value) async {
    if (content == value ||
        selected == null ||
        (!signedIn && !favoritesOnly && !_publicCreator) ||
        _disposed) {
      return;
    }
    _creatorRequest?.cancel();
    _creatorRequest = null;
    content = value;
    videos = [];
    collections = [];
    creatorPage = 1;
    creatorHasMore = false;
    creatorLoaded = false;
    await loadCreator();
  }

  Future<void> loadCreator({int page = 1}) async {
    final creator = selected;
    if (_disposed ||
        loadingCreator ||
        creator == null ||
        (!signedIn && !favoritesOnly && !_publicCreator) ||
        page < 1) {
      return;
    }
    final request = CatalogRequest();
    _creatorRequest = request;
    creatorError = null;
    notifyListeners();
    try {
      if (content == CreatorContent.videos) {
        final result = await creators.creatorVideos(
          creator.id,
          page: page,
          request: request,
        );
        if (_disposed || request.isCancelled) return;
        if (result.page != page ||
            result.videos.length > creatorVideoPageSize) {
          throw const AppFailure.localized(MessageKey.unexpectedResponse);
        }
        videos = result.videos;
        creatorHasMore = result.hasMore;
      } else {
        final result = await creators.creatorCollections(
          creator.id,
          page: page,
          request: request,
        );
        if (_disposed || request.isCancelled) return;
        if (result.collections.length > 40) {
          throw const AppFailure.localized(MessageKey.unexpectedResponse);
        }
        collections = result.collections;
        creatorHasMore = result.hasMore;
      }
      creatorPage = page;
      creatorLoaded = true;
    } catch (error) {
      if (_disposed || request.isCancelled) return;
      final message = _message(error);
      if (!_accountFailure(message)) creatorError = message;
    } finally {
      if (identical(request, _creatorRequest)) _creatorRequest = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> loadRelation() async {
    final creator = selected;
    if (_disposed ||
        _relationRequest != null ||
        creator == null ||
        !signedIn ||
        relations == null) {
      return;
    }
    final request = CatalogRequest();
    _relationRequest = request;
    relation = null;
    relationError = null;
    notifyListeners();
    try {
      final result = await relations!.creatorRelation(
        creator.id,
        request: request,
      );
      if (_disposed || request.isCancelled) return;
      relation = result;
    } catch (error) {
      if (_disposed || request.isCancelled) return;
      final message = _message(error);
      if (!_accountFailure(message)) relationError = message;
    } finally {
      if (identical(request, _relationRequest)) _relationRequest = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> setCreatorFollowed(bool followedState) async {
    final creator = selected;
    if (_disposed ||
        loadingRelation ||
        loadingFollowing ||
        creator == null ||
        !signedIn ||
        relations == null ||
        relation == CreatorRelation.blocked) {
      return;
    }
    await _setCreatorFollowed(creator, followedState);
  }

  Future<void> unfollowCreator(
    FollowedCreator creator, {
    required int expectedScopeRevision,
  }) async {
    if (_disposed ||
        expectedScopeRevision != scopeRevision ||
        !canUnfollowFromList ||
        !followed.any((item) => item.id == creator.id)) {
      return;
    }
    await _setCreatorFollowed(creator, false);
  }

  Future<void> _setCreatorFollowed(
    FollowedCreator creator,
    bool followedState,
  ) async {
    final request = CatalogRequest();
    _relationMutationRequest = request;
    relationError = null;
    notifyListeners();
    try {
      await relations!.setCreatorFollowed(
        creator.id,
        followed: followedState,
        request: request,
      );
      if (_disposed || request.isCancelled) return;
      if (selected?.id == creator.id) {
        _relationRequest?.cancel();
        _relationRequest = null;
        relationError = null;
        relation = followedState
            ? CreatorRelation.following
            : CreatorRelation.notFollowing;
      }
      if (followingLoaded) {
        final contained = followed.any((item) => item.id == creator.id);
        if (followedState && !contained && followingPage == 1) {
          followed = [creator, ...followed].take(followingPageSize).toList();
          followingTotal++;
        } else if (!followedState && contained) {
          followed = followed.where((item) => item.id != creator.id).toList();
          if (followingTotal > 0) followingTotal--;
        }
        followingHasMore = followingPage * followingPageSize < followingTotal;
      }
    } catch (error) {
      if (_disposed || request.isCancelled) return;
      final message = _message(error);
      if (!_accountFailure(message)) relationError = message;
    } finally {
      if (identical(request, _relationMutationRequest)) {
        _relationMutationRequest = null;
      }
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    account.removeListener(_accountChanged);
    _clear();
    super.dispose();
  }
}
