import 'messages.dart';
import 'artwork.dart';
export 'messages.dart';

enum SourceKind { demo, local, bilibili }

enum DownloadPermission { allowed, unsupported }

Duration resumablePosition(Duration saved, Duration duration) =>
    duration > Duration.zero && saved >= duration - const Duration(seconds: 1)
    ? Duration.zero
    : saved;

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
    this.cover,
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
  final CoverUri? cover;
  Track withDuration(Duration value) => Track(
    id: id,
    title: title,
    kind: kind,
    source: source,
    cid: cid,
    page: page,
    duration: value,
    author: author,
    cover: cover,
  );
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
    'cover': cover?.toString(),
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
    cover: CoverUri.parse(data['cover']),
  );
}

class Album {
  const Album({
    required this.id,
    required this.title,
    this.tracks = const [],
    this.cover,
  });
  final String id;
  final String title;
  final List<Track> tracks;
  final CoverUri? cover;
  CoverUri? get artwork =>
      cover ?? (tracks.isEmpty ? null : tracks.first.cover);
  Album copyWith({String? title, List<Track>? tracks, CoverUri? cover}) =>
      Album(
        id: id,
        title: title ?? this.title,
        tracks: tracks ?? this.tracks,
        cover: cover ?? this.cover,
      );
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
  const AppFailure(String message)
    : _diagnostic = message,
      _key = MessageKey.operationFailed,
      _arguments = const {},
      _presentation = null;
  const AppFailure.localized(
    MessageKey key, {
    Map<String, Object> arguments = const {},
  }) : _key = key,
       _arguments = arguments,
       _presentation = null,
       _diagnostic = null;
  const AppFailure.fromMessage(AppMessage presentation)
    : _presentation = presentation,
      _key = MessageKey.operationFailed,
      _arguments = const {},
      _diagnostic = null;
  final MessageKey _key;
  final Map<String, Object> _arguments;
  final AppMessage? _presentation;
  AppMessage get presentation =>
      _presentation ?? AppMessage(_key, arguments: _arguments);
  final String? _diagnostic;
  String get message => _diagnostic ?? presentation.message;
  @override
  String toString() => message;
}

class Bookmark {
  const Bookmark(this.trackId, this.position, this.label);
  final String trackId;
  final Duration position;
  final String label;
}
