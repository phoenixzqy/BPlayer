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
  }) {
    _revision = account.accountRevision;
    _signedIn = account.signedIn;
    account.addListener(_accountChanged);
  }
  final FollowingCatalog following;
  final CreatorCatalog creators;
  final AccountScope account;
  late int _revision;
  late bool _signedIn;
  bool _authorizationLost = false;
  bool _disposed = false;
  String? _accountId;
  int scopeRevision = 0;
  CatalogRequest? _followingRequest;
  CatalogRequest? _creatorRequest;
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
  bool get signedIn => _signedIn && !_authorizationLost;
  bool get loadingFollowing => _followingRequest != null;
  bool get loadingCreator => _creatorRequest != null;
  List<FollowedCreator> get filteredCreators {
    final needle = filter.trim().toLowerCase();
    return followed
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
    selected = null;
    videos = [];
    collections = [];
    creatorPage = 1;
    creatorHasMore = false;
    creatorLoaded = false;
    creatorError = null;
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
    return true;
  }

  Future<void> loadFollowing({int page = 1}) async {
    if (_disposed || loadingFollowing || page < 1) return;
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

  Future<void> openCreator(FollowedCreator creator) async {
    if (!signedIn || _disposed) return;
    backToFollowing(notify: false);
    selected = creator;
    content = CreatorContent.videos;
    await loadCreator();
  }

  Future<void> setContent(CreatorContent value) async {
    if (content == value || selected == null || !signedIn || _disposed) return;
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
        !signedIn ||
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

  @override
  void dispose() {
    _disposed = true;
    account.removeListener(_accountChanged);
    _clear();
    super.dispose();
  }
}
