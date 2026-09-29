import 'package:flutter/foundation.dart';

import '../../core/contracts.dart';
import '../../core/artwork.dart';
import '../../core/catalog.dart';
import '../../core/models.dart';
import '../../core/catalog_request.dart';

enum DiscoveryMode { videos, collections }

class DiscoveryController extends ChangeNotifier {
  DiscoveryController({required this.live, this.demo});
  final Catalog live;
  final Catalog? demo;
  bool get canUseDemo => demo != null;
  bool useDemo = false;
  DiscoveryMode mode = DiscoveryMode.videos;
  bool busy = false;
  AppMessage? errorMessage;
  String? get error => errorMessage?.message;
  List<Track> results = [];
  List<CatalogCollection> collectionResults = [];
  List<CatalogCollection> relatedCollections = [];
  int relatedChecked = 0;
  List<Track> preview = [];
  CoverUri? previewCover;
  String? previewTitle;
  AlbumProvenance? previewProvenance;
  bool searched = false;
  bool _disposed = false;
  CatalogRequest? _previewRequest;
  String filter = '';
  final Set<String> selected = {};
  int _page = 1;
  String _query = '';
  bool hasMore = false;
  Catalog get _catalog => useDemo ? demo! : live;
  bool get canBrowseCollections => _catalog is CollectionCatalog;
  bool get canFindRelatedCollections =>
      _catalog is RelatedCollectionCatalog &&
      mode == DiscoveryMode.videos &&
      results.isNotEmpty;
  bool get hasRelatedVideos => relatedChecked < results.length;
  List<CatalogCollection> get visibleCollections => collectionResults
      .where(
        (item) =>
            item.title.toLowerCase().contains(filter.toLowerCase().trim()),
      )
      .toList();
  void setFilter(String value) {
    filter = value;
    notifyListeners();
  }

  void setMode(DiscoveryMode value) {
    if (busy || (value == DiscoveryMode.collections && !canBrowseCollections)) {
      return;
    }
    mode = value;
    filter = '';
    _reset();
    notifyListeners();
  }

  void _reset() {
    results = [];
    collectionResults = [];
    relatedCollections = [];
    relatedChecked = 0;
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
    mode = DiscoveryMode.videos;
    filter = '';
    _reset();
    notifyListeners();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy || _disposed) return;
    busy = true;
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

  Future<void> search(String query, {bool more = false}) => _run(() async {
    if (more && !hasMore) return;
    if (!more) {
      _reset();
      _query = query;
    }
    if (mode == DiscoveryMode.collections) {
      final catalog = _catalog;
      if (catalog is! CollectionCatalog) {
        throw const AppFailure.localized(MessageKey.unsupportedSource);
      }
      final page = await (catalog as CollectionCatalog).collections(
        _query,
        page: _page,
      );
      final seen = collectionResults.map((item) => item.source).toSet();
      collectionResults = [
        ...collectionResults,
        ...page.collections.where((item) => seen.add(item.source)),
      ].take(500).toList();
      hasMore = page.hasMore && collectionResults.length < 500;
    } else {
      final page = await _catalog.search(_query, page: _page);
      final seen = results.map((track) => track.id).toSet();
      results = [
        ...results,
        ...page.tracks.where((track) => seen.add(track.id)),
      ].take(500).toList();
      hasMore = page.hasMore && results.length < 500;
    }
    searched = true;
    _page++;
  });

  Future<void> findRelatedCollections() => _run(() async {
    if (!canFindRelatedCollections) return;
    final catalog = _catalog as RelatedCollectionCatalog;
    final end = (relatedChecked + 5).clamp(0, results.length);
    final seen = relatedCollections.map((item) => item.source).toSet();
    while (relatedChecked < end) {
      final collection = await catalog.relatedCollection(
        results[relatedChecked],
      );
      if (_disposed) return;
      if (collection != null && seen.add(collection.source)) {
        relatedCollections = [...relatedCollections, collection];
      }
      relatedChecked++;
    }
  });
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
