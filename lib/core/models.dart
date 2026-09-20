enum SourceKind { demo, local, bilibili }

enum DownloadPermission { allowed, unsupported }

class Track {
  const Track({
    required this.id,
    required this.title,
    required this.kind,
    required this.source,
    this.cid,
    this.page = 1,
    this.duration = Duration.zero,
    this.author = '',
  });
  final String id;
  final String title;
  final SourceKind kind;

  /// Stable BV identity, asset name, or user-selected local file. Never a CDN URL.
  final String source;
  final int? cid;
  final int page;
  final Duration duration;
  final String author;
  DownloadPermission get downloadPermission => kind == SourceKind.bilibili
      ? DownloadPermission.unsupported
      : DownloadPermission.allowed;
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'kind': kind.name,
    'source': source,
    'cid': cid,
    'page': page,
    'duration': duration.inMilliseconds,
    'author': author,
  };
  factory Track.fromJson(Map<String, dynamic> data) => Track(
    id: data['id'] as String,
    title: data['title'] as String,
    kind: SourceKind.values.byName(data['kind'] as String),
    source: data['source'] as String,
    cid: data['cid'] as int?,
    page: data['page'] as int? ?? 1,
    duration: Duration(milliseconds: data['duration'] as int? ?? 0),
    author: data['author'] as String? ?? '',
  );
}

class Album {
  const Album({required this.id, required this.title, this.tracks = const []});
  final String id;
  final String title;
  final List<Track> tracks;
  Album copyWith({String? title, List<Track>? tracks}) =>
      Album(id: id, title: title ?? this.title, tracks: tracks ?? this.tracks);
}

/// Issued only when the provider has established offline rights for this media.
class RemoteDownloadGrant {
  const RemoteDownloadGrant({
    required this.sha256,
    required this.bytes,
    required this.extension,
    required this.permission,
  });
  final String sha256;
  final int bytes;
  final String extension;
  final String permission;
}

class PlaybackSource {
  const PlaybackSource(this.uri, {this.headers = const {}, this.downloadGrant});
  final String uri;
  final Map<String, String> headers;
  final RemoteDownloadGrant? downloadGrant;
}

class SearchPage {
  const SearchPage(this.tracks, {this.hasMore = false});
  final List<Track> tracks;
  final bool hasMore;
}

class AppFailure implements Exception {
  const AppFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class Bookmark {
  const Bookmark(this.trackId, this.position, this.label);
  final String trackId;
  final Duration position;
  final String label;
}
