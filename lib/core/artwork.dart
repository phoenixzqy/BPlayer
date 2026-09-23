import 'package:flutter/painting.dart';

/// An allowlisted public image, never an account or playback capability.
class CoverUri {
  const CoverUri._(this.uri);
  final Uri uri;
  static const hosts = {
    'i0.hdslb.com',
    'i1.hdslb.com',
    'i2.hdslb.com',
    'archive.biliimg.com',
  };

  static CoverUri? parse(Object? value) {
    if (value is! String || value.length > 2048) return null;
    var uri = Uri.tryParse(value.startsWith('//') ? 'https:$value' : value);
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        !hosts.contains(uri.host) ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        !uri.path.startsWith('/bfs/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    uri = uri.replace(scheme: 'https');
    return CoverUri._(uri);
  }

  @override
  String toString() => uri.toString();
  @override
  bool operator ==(Object other) => other is CoverUri && other.uri == uri;
  @override
  int get hashCode => uri.hashCode;
}

abstract interface class ArtworkProvider {
  ImageProvider image(CoverUri cover, {required int pixels});
}

/// Filesystem work was rejected because the artwork store is shutting down.
///
/// Queued maintenance must never start after disposal begins: a late sweep can
/// otherwise delete files owned by a store reopened on the same directory.
class ArtworkStoreDisposed implements Exception {
  const ArtworkStoreDisposed();
  @override
  String toString() => 'Album artwork store is shutting down';
}

/// Operations fail with [ArtworkStoreDisposed] once disposal begins.
abstract interface class AlbumArtworkStore {
  Future<void> synchronizeAlbums(Map<String, CoverUri?> covers);
  Future<void> upsertAlbum(String albumId, CoverUri? cover);
  Future<void> removeAlbum(String albumId);
}
