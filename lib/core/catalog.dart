import 'artwork.dart';
import 'models.dart';

enum CollectionKind { season, series }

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
  const SourcePreview(this.tracks, {this.title, this.cover});
  final List<Track> tracks;
  final String? title;
  final CoverUri? cover;
}

abstract interface class SourcePreviewCatalog {
  Future<SourcePreview> previewSource(String source);
}
