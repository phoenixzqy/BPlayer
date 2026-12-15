import 'artwork.dart';
import 'models.dart';
import 'catalog_request.dart';

enum CollectionKind { season, series }

enum DiscoveryCategory {
  recommended,
  novels,
  music,
  film,
  crosstalk,
  storytelling,
  podcasts,
  history,
  knowledge,
  sleep,
}

abstract interface class CategoryStore {
  Future<DiscoveryCategory> readCategory();
  Future<void> writeCategory(DiscoveryCategory category);
}

abstract interface class DiscoveryFeed {
  Future<SearchPage> recommendations(int page, DiscoveryCategory category);
  Future<List<String>> trendingKeywords();
}

class CatalogCollection {
  const CatalogCollection({
    required this.id,
    required this.creatorId,
    required this.title,
    required this.kind,
    required this.videoCount,
    this.cover,
  });
  final String id;
  final String creatorId;
  final String title;
  final CollectionKind kind;
  final int videoCount;
  final CoverUri? cover;
  String get source =>
      'https://space.bilibili.com/$creatorId/lists/$id?type=${kind.name}';
}

class CollectionPage {
  const CollectionPage(this.collections, {this.hasMore = false});
  final List<CatalogCollection> collections;
  final bool hasMore;
}

/// Lists a creator's collections. This is not a global keyword search.
abstract interface class CollectionCatalog {
  Future<CollectionPage> collections(String creator, {int page = 1});
}

/// Resolves an actual UGC collection linked in a video's metadata, if present.
abstract interface class RelatedCollectionCatalog {
  Future<CatalogCollection?> relatedCollection(Track video);
}

class SourcePreview {
  const SourcePreview(
    this.tracks, {
    this.title,
    this.cover,
    this.source,
    this.isComplete = false,
  });
  final List<Track> tracks;
  final String? title;
  final CoverUri? cover;
  final AlbumSourceIdentity? source;
  final bool isComplete;
  AlbumProvenance? get provenance => !isComplete || source == null
      ? null
      : AlbumProvenance(
          source: source!,
          tracks: tracks,
          title: title,
          cover: cover,
        );
}

abstract interface class SourcePreviewCatalog {
  Future<SourcePreview> previewSource(String source);
}

abstract interface class CancellableSourcePreviewCatalog
    implements SourcePreviewCatalog {
  @override
  Future<SourcePreview> previewSource(String source, {CatalogRequest? request});
}
