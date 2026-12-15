import 'package:flutter/foundation.dart';

import '../../core/contracts.dart';
import '../../core/artwork.dart';
import '../../core/catalog.dart';
import '../../core/models.dart';
import '../../core/catalog_request.dart';

enum DiscoveryMode { videos, collections }

typedef _SearchState = ({
  DateTime expires,
  List<Track> videos,
  List<CatalogCollection> collections,
  int nextPage,
  bool hasMore,
});

class DiscoveryController extends ChangeNotifier {
  DiscoveryController({
    required this.live,
    this.demo,
    this.store,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;
  final Catalog live;
  final CategoryStore? store;
  DiscoveryCategory category = DiscoveryCategory.recommended;
  (bool, String, DiscoveryCategory?) _source(String keyword) =>
      (useDemo, keyword.toLowerCase(), keyword.isEmpty ? category : null);
  final Catalog? demo;
  final DateTime Function() _now;
  static const _cacheLifetime = Duration(minutes: 5);
  final _searchCache =
      <((bool, String, DiscoveryCategory?), DiscoveryMode), _SearchState>{};
  final _videoPages =
      <((bool, String, DiscoveryCategory?), int), (DateTime, SearchPage)>{};
  bool get canUseDemo => demo != null;
  bool useDemo = false;
  DiscoveryMode mode = DiscoveryMode.videos;
  bool busy = false;
  bool _paging = false;
  bool get loadingMore => busy && _paging;
  AppMessage? get pageError => _paging ? errorMessage : null;
  AppMessage? errorMessage;
  String? get error => errorMessage?.message;
  List<Track> results = [];
  List<CatalogCollection> collectionResults = [];
  List<Track> preview = [];
  CoverUri? previewCover;
  String? previewTitle;
  AlbumProvenance? previewProvenance;
  bool searched = false;
  bool _disposed = false;
  CatalogRequest? _previewRequest;
  final Set<String> selected = {};
  int _page = 1;
  String _query = '';
  bool hasMore = false;
  Catalog get _catalog => useDemo ? demo! : live;
  bool get canBrowseCollections =>
      _catalog is RelatedCollectionCatalog || _catalog is CollectionCatalog;
  String get query => _query;
  bool get supportsFeed => _catalog is DiscoveryFeed;
  bool _activated = false;
  List<String> keywords = const [];
  AppMessage? keywordFailure;
  bool loadingKeywords = false;
  int _generation = 0;

  Future<void> activate() async {
    if (_disposed || _activated || !supportsFeed) return;
    _activated = true;
    if (!busy && _query.isEmpty && preview.isEmpty && !searched) {
      await _run(() async {
        category = await store?.readCategory() ?? DiscoveryCategory.recommended;
        if (!_disposed) await _search('', more: false);
      });
    }
  }

  Future<void> selectCategory(DiscoveryCategory value) async {
    if (!supportsFeed || busy || _disposed) return;
    await _run(() async {
      if (category != value) await store?.writeCategory(value);
      if (_disposed) return;
      category = value;
      await _search('', more: false);
    });
  }

  Future<void> loadKeywords() async {
    if (_disposed || loadingKeywords || !supportsFeed) return;
    final generation = _generation;
    loadingKeywords = true;
    keywordFailure = null;
    notifyListeners();
    try {
      final words = await (_catalog as DiscoveryFeed).trendingKeywords();
      if (!_disposed && generation == _generation) keywords = words;
    } catch (error) {
      if (!_disposed && generation == _generation) {
        keywordFailure = error is AppFailure
            ? error.presentation
            : const AppMessage(MessageKey.providerUnavailable);
      }
    } finally {
      if (!_disposed && generation == _generation) {
        loadingKeywords = false;
        notifyListeners();
      }
    }
  }

  void setMode(DiscoveryMode value) {
    if (busy || (value == DiscoveryMode.collections && !canBrowseCollections)) {
      return;
    }
    mode = value;
    _reset();
    notifyListeners();
  }

  Future<void> selectResults(DiscoveryMode value) async {
    if (busy || mode == value || !canBrowseCollections) return;
    setMode(value);
    await search(_query);
  }

  Future<void> submit(String keyword) async {
    if (busy) return;
    if (_query.toLowerCase() != keyword.trim().toLowerCase()) {
      mode = DiscoveryMode.videos;
    }
    await search(keyword);
  }

  void _reset() {
    results = [];
    collectionResults = [];
    preview = [];
    previewCover = null;
    previewTitle = null;
    previewProvenance = null;
    selected.clear();
    errorMessage = null;
    hasMore = false;
    searched = false;
    _page = 1;
  }

  void provider(bool demo) {
    if (busy || (demo && !canUseDemo)) return;
    useDemo = demo;
    _generation++;
    _activated = false;
    keywords = const [];
    keywordFailure = null;
    loadingKeywords = false;
    mode = DiscoveryMode.videos;
    _query = '';
    _reset();
    notifyListeners();
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool paging = false,
  }) async {
    if (busy || _disposed) return;
    busy = true;
    _paging = paging;
    errorMessage = null;
    notifyListeners();
    try {
      await action();
    } catch (e) {
      errorMessage = e is AppFailure
          ? e.presentation
          : const AppMessage(MessageKey.providerUnavailable);
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> search(String query, {bool more = false}) async {
    if (more && !hasMore) return;
    await _run(() => _search(query, more: more), paging: more);
  }

  Future<void> _search(String query, {required bool more}) async {
    final now = _now();
    _searchCache.removeWhere((_, value) => !value.expires.isAfter(now));
    final keyword = more ? _query : query.trim();
    if (keyword.isEmpty && !supportsFeed) return;
    final key = (_source(keyword), mode);
    final cached = _searchCache.remove(key);
    if (cached != null) _searchCache[key] = cached;
    if (!more) {
      _reset();
      _query = keyword;
      if (cached != null) {
        results = cached.videos;
        collectionResults = cached.collections;
        _page = cached.nextPage;
        hasMore = cached.hasMore;
        searched = true;
        return;
      }
    }
    if (mode == DiscoveryMode.collections) {
      final catalog = _catalog;
      final CollectionPage page;
      if (catalog is RelatedCollectionCatalog) {
        final batches =
            keyword.isEmpty && category == DiscoveryCategory.recommended
            ? 2
            : 4;
        final videos = await _videoPage(keyword, (_page - 1) ~/ batches + 1);
        final offset = ((_page - 1) % batches) * 5;
        final found = <CatalogCollection>[];
        for (final track in videos.tracks.skip(offset).take(5)) {
          if (_disposed) return;
          final item = await (catalog as RelatedCollectionCatalog)
              .relatedCollection(track);
          if (item != null) found.add(item);
        }
        page = CollectionPage(
          found,
          hasMore: videos.tracks.length > offset + 5 || videos.hasMore,
        );
        if (videos.tracks.length <= offset + 5) {
          _page = ((_page - 1) ~/ batches + 1) * batches;
        }
      } else if (catalog is CollectionCatalog) {
        page = await (catalog as CollectionCatalog).collections(
          keyword,
          page: _page,
        );
      } else {
        throw const AppFailure.localized(MessageKey.unsupportedSource);
      }
      final seen = collectionResults.map((item) => item.source).toSet();
      collectionResults = [
        ...collectionResults,
        ...page.collections.where((item) => seen.add(item.source)),
      ].take(500).toList();
      hasMore = page.hasMore && collectionResults.length < 500;
    } else {
      final page = await _videoPage(keyword, _page);
      final seen = results.map((track) => track.id).toSet();
      results = [
        ...results,
        ...page.tracks.where((track) => seen.add(track.id)),
      ].take(500).toList();
      hasMore = page.hasMore && results.length < 500;
    }
    searched = true;
    _page++;
    if (!more || cached != null) {
      _searchCache[key] = (
        expires: cached?.expires ?? _now().add(_cacheLifetime),
        videos: List.unmodifiable(results),
        collections: List.unmodifiable(collectionResults),
        nextPage: _page,
        hasMore: hasMore,
      );
      if (_searchCache.length > 8) _searchCache.remove(_searchCache.keys.first);
    }
  }

  Future<SearchPage> _videoPage(String keyword, int page) async {
    final key = (_source(keyword), page);
    final cached = _videoPages.remove(key);
    if (cached != null && cached.$1.isAfter(_now())) {
      _videoPages[key] = cached;
      return cached.$2;
    }
    final result = keyword.isEmpty
        ? await (_catalog as DiscoveryFeed).recommendations(page, category)
        : await _catalog.search(keyword, page: page);
    _videoPages[key] = (_now().add(_cacheLifetime), result);
    if (_videoPages.length > 48) _videoPages.remove(_videoPages.keys.first);
    return result;
  }

  Future<void> import(String source, {CoverUri? cover, String? title}) =>
      _run(() async {
        preview = [];
        previewCover = null;
        previewTitle = null;
        previewProvenance = null;
        selected.clear();
        final catalog = _catalog;
        final request = CatalogRequest();
        _previewRequest = request;
        late SourcePreview snapshot;
        try {
          snapshot = catalog is CancellableSourcePreviewCatalog
              ? await (catalog as CancellableSourcePreviewCatalog)
                    .previewSource(source, request: request)
              : catalog is SourcePreviewCatalog
              ? await (catalog as SourcePreviewCatalog).previewSource(source)
              : SourcePreview(await catalog.importSource(source));
        } finally {
          request.cancel();
          _previewRequest = null;
        }
        if (_disposed) return;
        preview = snapshot.tracks;
        previewCover =
            snapshot.cover ??
            cover ??
            (preview.isEmpty ? null : preview.first.cover);
        previewTitle = snapshot.title ?? title;
        previewProvenance = snapshot.provenance;
        selected.addAll(preview.map((t) => t.id));
      });

  void clearPreview() {
    if (preview.isEmpty &&
        previewCover == null &&
        previewTitle == null &&
        previewProvenance == null) {
      return;
    }

    preview = [];
    previewCover = null;
    previewTitle = null;
    previewProvenance = null;
    selected.clear();
    errorMessage = null;
    notifyListeners();
  }

  Future<Track?> audioToLike(Track track) async {
    if (busy || _disposed) {
      throw const AppFailure.localized(MessageKey.likeBusy);
    }
    await import(track.source);
    if (_disposed) {
      throw const AppFailure.localized(MessageKey.sessionExpired);
    }
    if (preview.length != 1) return null;
    final audio = preview.single;
    results = results
        .map(
          (result) => result.id == track.id
              ? Track(
                  id: audio.id,
                  title: result.title,
                  kind: audio.kind,
                  source: audio.source,
                  cid: audio.cid,
                  page: audio.page,
                  duration: audio.duration,
                  author: result.author,
                  creatorId: result.creatorId,
                  cover: result.cover ?? audio.cover,
                  popularity: result.popularity,
                )
              : result,
        )
        .toList();
    clearPreview();
    return audio;
  }

  void toggle(String id, bool value) {
    if (value) {
      selected.add(id);
    } else {
      selected.remove(id);
    }
    notifyListeners();
  }

  List<Track> get selectedTracks =>
      preview.where((t) => selected.contains(t.id)).toList();

  @override
  void dispose() {
    _disposed = true;
    _previewRequest?.cancel();
    super.dispose();
  }
}
