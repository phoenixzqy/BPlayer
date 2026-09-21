class CacheUsage {
  const CacheUsage({
    this.artworkBytes = 0,
    this.artworkEntries = 0,
    this.incompleteBytes = 0,
    this.offlineBytes = 0,
  });
  final int artworkBytes;
  final int artworkEntries;
  final int incompleteBytes;
  final int offlineBytes;
}

abstract interface class ArtworkCache {
  int get cachedBytes;
  int get cachedEntries;
  void clearCachedArtwork();
}
