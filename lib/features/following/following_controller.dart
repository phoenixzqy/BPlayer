import 'package:flutter/foundation.dart';

import '../../core/catalog.dart';
import '../../core/following.dart';
import '../../core/models.dart';

enum CreatorContent { videos, collections }

typedef _CreatorSnapshot = ({
  DateTime checkedAt,
  int page,
  bool hasMore,
  List<String> firstPage,
  List<Track> videos,
  List<CatalogCollection> collections,
});

class FollowingController extends ChangeNotifier {
  FollowingController({
    required this.following,
    required this.creators,
    required this.account,
    this.favorites,
    this.relations,
    this.cache,
    this.cacheAuthorized,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _revision = account.accountRevision;
    _signedIn = account.signedIn;
    account.addListener(_accountChanged);
  }
  final FollowingCatalog following;
  final CreatorCatalog creators;
  final AccountScope account;
  final FavoriteCreatorRepository? favorites;
  final CreatorRelationCatalog? relations;
  final FollowingCache? cache;
  final bool Function()? cacheAuthorized;
  final DateTime Function() _now;
  static const _syncInterval = Duration(minutes: 5);
  static const _creatorPageLimit = 25;
  static const _creatorResultLimit = 500;
  final _creatorCache = <(String, CreatorContent), _CreatorSnapshot>{};
  DateTime? _lastSync;
  DateTime? _lastAttempt;
  bool _cacheChecked = false;
  bool _activating = false;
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
  bool _loadingCreatorPage = false;
  bool get loadingMoreCreator => loadingCreator && _loadingCreatorPage;
  AppMessage? get creatorPageError => _loadingCreatorPage ? creatorError : null;
  AppMessage? followingError;
  AppMessage? creatorError;
  AppMessage? relationError;
  CreatorRelation? relation;
  bool get signedIn =>
      _signedIn && !_authorizationLost && (cacheAuthorized?.call() ?? true);
  bool get loadingFollowing => _followingRequest != null;
  bool _loadingFollowingPage = false;
  bool get loadingMoreFollowing => loadingFollowing && _loadingFollowingPage;
  AppMessage? get followingPageError =>
      _loadingFollowingPage ? followingError : null;
  bool syncingFollowing = false;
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
    _creatorCache.clear();
    _relationMutationRequest?.cancel();
    _relationMutationRequest = null;
    _followingRequest?.cancel();
    _followingRequest = null;
    _accountId = null;
    syncingFollowing = false;
    _loadingFollowingPage = false;
    _lastSync = null;
    _lastAttempt = null;
    _cacheChecked = false;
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
    _loadingCreatorPage = false;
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

  Future<void> activate() async {
    if (_disposed || _activating || !signedIn) return;
    _activating = true;
    final revision = scopeRevision;
    try {
      if (!_cacheChecked) {
        _cacheChecked = true;
        try {
          final saved = await cache?.read();
          if (_disposed || revision != scopeRevision || !signedIn) return;
          if (saved != null && !followingLoaded && !loadingFollowing) {
            _accountId = cache!.accountId;
            _lastSync = saved.syncedAt;
            _lastAttempt = saved.syncedAt;
            followed = saved.creators;
            followingPage = saved.page;
            followingTotal = saved.total;
            followingHasMore = _canPage;
            followingLoaded = true;
            notifyListeners();
          }
        } catch (error) {
          if (_disposed || revision != scopeRevision) return;
          followingError = _message(error);
        }
      }
      final attempt = _lastAttempt;
      if (attempt == null || _now().difference(attempt) >= _syncInterval) {
        await syncFollowing();
      } else if (!favoritesLoaded) {
        await loadFavorites();
      }
    } finally {
      _activating = false;
    }
  }

  bool get _canPage =>
      followingPage * followingPageSize < followingTotal &&
      followingPage < followingCacheLimit ~/ followingPageSize;

  Future<void> syncFollowing() => loadFollowing(reconcile: true);

  Future<void> loadNextFollowing({bool retry = false}) async {
    if (followingLoaded &&
        followingHasMore &&
        (followingError == null || retry)) {
      await loadFollowing(page: followingPage + 1, append: true);
    }
  }

  Future<void> _writeCache() async {
    final syncedAt = _lastSync;
    if (syncedAt == null || cache == null || _accountId != cache!.accountId) {
      return;
    }
    await cache!.write((
      creators: List.unmodifiable(followed),
      page: followingPage,
      total: followingTotal,
      syncedAt: syncedAt,
    ));
  }

  Future<void> loadFollowing({
    int page = 1,
    bool append = false,
    bool reconcile = false,
  }) async {
    if (_disposed || loadingFollowing || changingRelation || page < 1) return;
    if (!signedIn) {
      followingError = const AppMessage(MessageKey.loginRequired);
      notifyListeners();
      return;
    }
    final request = CatalogRequest();
    _followingRequest = request;
    _loadingFollowingPage = append;
    syncingFollowing = page == 1;
    if (page == 1) _lastAttempt = _now();
    followingError = null;
    notifyListeners();
    try {
      if (!favoritesLoaded && favorites != null) await loadFavorites();
      if (_disposed || request.isCancelled || !signedIn) return;
      final result = await following.followings(
        page: page,
        expectedAccountId: cache?.accountId ?? _accountId,
        request: request,
      );
      if (_disposed || request.isCancelled) return;
      final expected = cache?.accountId ?? _accountId;
      if (expected != null && expected != result.accountId) {
        throw const AppFailure.localized(MessageKey.followingAccountChanged);
      }
      if (result.page != page || result.creators.length > followingPageSize) {
        throw const AppFailure.localized(MessageKey.unexpectedResponse);
      }
      _accountId = result.accountId;
      final keepTail =
          reconcile &&
          followingPage > 1 &&
          followingTotal == result.total &&
          listEquals(
            followed
                .take(result.creators.length)
                .map((item) => item.id)
                .toList(),
            result.creators.map((item) => item.id).toList(),
          );
      final combined = append
          ? [...followed, ...result.creators]
          : [
              ...result.creators,
              if (keepTail) ...followed.skip(result.creators.length),
            ];
      final seen = <String>{};
      followed = List.unmodifiable(
        combined.where((item) => seen.add(item.id)).take(followingCacheLimit),
      );
      if (!keepTail) followingPage = page;
      followingTotal = result.total;
      followingHasMore = _canPage;
      followingLoaded = true;
      if (page == 1) _lastSync = _now();
      await _writeCache();
    } catch (error) {
      if (_disposed || request.isCancelled) return;
      final message = _message(error);
      if (!_accountFailure(message)) followingError = message;
    } finally {
      if (identical(request, _followingRequest)) {
        _followingRequest = null;
        syncingFollowing = false;
      }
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
      activateCreator(),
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
    creatorError = null;
    _loadingCreatorPage = false;
    await activateCreator();
  }

  Future<void> activateCreator() async {
    final creator = selected;
    if (_disposed || creator == null || loadingCreator) return;
    final key = (creator.id, content);
    final saved = _creatorCache.remove(key);
    if (saved != null) {
      _creatorCache[key] = saved;
      videos = saved.videos;
      collections = saved.collections;
      creatorPage = saved.page;
      creatorHasMore = saved.hasMore;
      creatorLoaded = true;
      if (_now().difference(saved.checkedAt) < _syncInterval) {
        notifyListeners();
        return;
      }
    }
    await _loadCreator(page: 1);
  }

  Future<void> loadNextCreator({bool retry = false}) async {
    if (creatorLoaded && creatorHasMore && (creatorError == null || retry)) {
      await _loadCreator(page: creatorPage + 1);
    }
  }

  Future<void> loadCreator() => _loadCreator(page: 1);

  Future<void> _loadCreator({required int page}) async {
    final creator = selected;
    if (_disposed ||
        loadingCreator ||
        (page > 1 && changingRelation) ||
        creator == null ||
        (!signedIn && !favoritesOnly && !_publicCreator)) {
      return;
    }
    final request = CatalogRequest();
    final key = (creator.id, content);
    final saved = _creatorCache[key];
    final checkedAt = page == 1 ? _now() : saved?.checkedAt ?? _now();
    _creatorRequest = request;
    _loadingCreatorPage = page > 1;
    creatorError = null;
    notifyListeners();
    try {
      List<String> firstPage;
      bool keepTail;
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
        firstPage = result.videos.map((track) => track.id).toList();
        keepTail =
            page == 1 &&
            creatorPage > 1 &&
            listEquals(saved?.firstPage, firstPage) &&
            result.hasMore;
        videos = _appendCreatorPage(
          page > 1 ? videos : const [],
          keepTail
              ? [...result.videos, ...videos.skip(firstPage.length)]
              : result.videos,
          (track) => track.id,
        );
        if (!keepTail) {
          creatorHasMore =
              result.hasMore && videos.length < _creatorResultLimit;
        }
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
        firstPage = result.collections.map((item) => item.source).toList();
        keepTail =
            page == 1 &&
            creatorPage > 1 &&
            listEquals(saved?.firstPage, firstPage) &&
            result.hasMore;
        collections = _appendCreatorPage(
          page > 1 ? collections : const [],
          keepTail
              ? [...result.collections, ...collections.skip(firstPage.length)]
              : result.collections,
          (item) => item.source,
        );
        if (!keepTail) {
          creatorHasMore =
              result.hasMore && collections.length < _creatorResultLimit;
        }
      }
      if (!keepTail) creatorPage = page;
      creatorHasMore = creatorHasMore && creatorPage < _creatorPageLimit;
      creatorLoaded = true;
      _creatorCache.remove(key);
      _creatorCache[key] = (
        checkedAt: checkedAt,
        page: creatorPage,
        hasMore: creatorHasMore,
        firstPage: page == 1 ? firstPage : saved?.firstPage ?? const [],
        videos: videos,
        collections: collections,
      );
      if (_creatorCache.length > 8) {
        _creatorCache.remove(_creatorCache.keys.first);
      }
    } catch (error) {
      if (_disposed || request.isCancelled) return;
      if (page == 1 && saved != null) {
        _creatorCache[key] = (
          checkedAt: checkedAt,
          page: saved.page,
          hasMore: saved.hasMore,
          firstPage: saved.firstPage,
          videos: saved.videos,
          collections: saved.collections,
        );
      }
      final message = _message(error);
      if (!_accountFailure(message)) creatorError = message;
    } finally {
      if (identical(request, _creatorRequest)) _creatorRequest = null;
      if (!_disposed) notifyListeners();
    }
  }

  List<Item> _appendCreatorPage<Item>(
    List<Item> existing,
    List<Item> next,
    String Function(Item) identity,
  ) {
    final seen = existing.map(identity).toSet();
    return List.unmodifiable(
      [
        ...existing,
        ...next.where((item) => seen.add(identity(item))),
      ].take(_creatorResultLimit),
    );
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
        if (followedState &&
            !contained &&
            (followingPage == 1 || cache != null)) {
          followed = [creator, ...followed]
              .take(cache == null ? followingPageSize : followingCacheLimit)
              .toList();
          followingTotal++;
        } else if (!followedState && contained) {
          followed = followed.where((item) => item.id != creator.id).toList();
          if (followingTotal > 0) followingTotal--;
        }
        followingHasMore = _canPage;
        await _writeCache();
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
