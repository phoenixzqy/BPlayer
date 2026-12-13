import 'messages.dart';
import 'artwork.dart';
export 'messages.dart';

enum SourceKind { demo, local, bilibili }

enum DownloadPermission { allowed, unsupported }

enum AlbumSourceKind { video, favorites, season, series }

/// Only canonical identities can be constructed; input queries are never saved.
class AlbumSourceIdentity {
  AlbumSourceIdentity({
    required this.kind,
    required this.id,
    this.creatorId,
    this.page,
  }) {
    final numeric = RegExp(r'^[1-9]\d*$');
    if ((kind == AlbumSourceKind.video
            ? !RegExp(r'^BV[0-9A-Za-z]{10}$').hasMatch(id)
            : !numeric.hasMatch(id)) ||
        (creatorId != null && !numeric.hasMatch(creatorId!)) ||
        ((kind == AlbumSourceKind.season || kind == AlbumSourceKind.series) &&
            creatorId == null) ||
        (page != null && (kind != AlbumSourceKind.video || page! < 1))) {
      throw const AppFailure.localized(MessageKey.invalidSource);
    }
  }
  final AlbumSourceKind kind;
  final String id;
  final String? creatorId;
  final int? page;
  String get canonicalUrl => switch (kind) {
    AlbumSourceKind.video =>
      'https://www.bilibili.com/video/$id${page == null ? '' : '?p=$page'}',
    AlbumSourceKind.favorites =>
      'https://www.bilibili.com/medialist/detail/ml$id?fid=$id',
    AlbumSourceKind.season || AlbumSourceKind.series =>
      'https://space.bilibili.com/$creatorId/lists/$id?type=${kind.name}',
  };
  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'id': id,
    'creatorId': creatorId,
    'page': page,
  };
  factory AlbumSourceIdentity.fromJson(Map<String, dynamic> json) =>
      AlbumSourceIdentity(
        kind: AlbumSourceKind.values.byName(json['kind'] as String),
        id: json['id'] as String,
        creatorId: json['creatorId'] as String?,
        page: json['page'] as int?,
      );
}

String sourceTrackIdentity(Track track) =>
    '${track.kind.name}:${track.source}:${track.cid ?? 'page:${track.page}'}';

/// Full last-confirmed upstream baseline, not the user's selected subset.
class AlbumProvenance {
  AlbumProvenance({
    required this.source,
    required List<Track> tracks,
    this.title,
    this.cover,
    Set<String> excluded = const {},
  }) : tracks = List.unmodifiable(tracks),
       excluded = Set.unmodifiable(excluded) {
    if (tracks.length > 500 || excluded.length > 5000) {
      throw const AppFailure.localized(MessageKey.sourceSyncHistoryLimit);
    }
    if (tracks.any(
          (track) =>
              track.kind != SourceKind.bilibili ||
              !RegExp(r'^BV[0-9A-Za-z]{10}$').hasMatch(track.source) ||
              track.cid == null ||
              track.cid! <= 0,
        ) ||
        tracks.map(sourceTrackIdentity).toSet().length != tracks.length) {
      throw const AppFailure.localized(MessageKey.sourceSyncIncomplete);
    }
  }
  final AlbumSourceIdentity source;
  final List<Track> tracks;
  final String? title;
  final CoverUri? cover;
  final Set<String> excluded;
  CoverUri? get artwork =>
      cover ?? (tracks.isEmpty ? null : tracks.first.cover);
  AlbumProvenance excluding(Iterable<String> identities) => AlbumProvenance(
    source: source,
    tracks: tracks,
    title: title,
    cover: cover,
    excluded: {...excluded, ...identities},
  );
  Map<String, Object?> toJson() => {
    'source': source.toJson(),
    'tracks': tracks.map((t) => t.toJson()).toList(),
    'title': title,
    'cover': cover?.toString(),
    'excluded': excluded.toList()..sort(),
  };
  factory AlbumProvenance.fromJson(Map<String, dynamic> json) =>
      AlbumProvenance(
        source: AlbumSourceIdentity.fromJson(
          Map<String, dynamic>.from(json['source'] as Map),
        ),
        tracks: (json['tracks'] as List)
            .map((t) => Track.fromJson(Map<String, dynamic>.from(t as Map)))
            .toList(),
        title: json['title'] as String?,
        cover: CoverUri.parse(json['cover']),
        excluded: (json['excluded'] as List? ?? []).cast<String>().toSet(),
      );
}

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
    this.creatorId,
    this.cover,
    this.popularity,
  });
  final String id;
  final String title;
  final SourceKind kind;

  /// Stable BV identity, asset name, or user-selected local file. Never a CDN URL.
  final String source;
  final int? cid;
  final int? page;
  final Duration duration;
  final String author;
  final String? creatorId;
  final CoverUri? cover;

  /// Ephemeral counters supplied with a discovery result; never persisted.
  final SourcePopularity? popularity;
  Track withDuration(Duration value) => Track(
    id: id,
    title: title,
    kind: kind,
    source: source,
    cid: cid,
    page: page,
    duration: value,
    author: author,
    creatorId: creatorId,
    cover: cover,
    popularity: popularity,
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
    'page': page ?? 1,
    'duration': duration.inMilliseconds,
    'author': author,
    'creatorId': creatorId,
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
    creatorId: data['creatorId'] as String?,
    cover: CoverUri.parse(data['cover']),
  );
}

class SourcePopularity {
  const SourcePopularity({
    this.plays,
    this.favorites,
    this.danmaku,
    this.comments,
  });
  final int? plays;
  final int? favorites;
  final int? danmaku;
  final int? comments;
  bool get isEmpty =>
      plays == null && favorites == null && danmaku == null && comments == null;
}

class Album {
  static const likeId = 'bplayer:like';
  static const like = Album(id: likeId, title: 'like');
  const Album({
    required this.id,
    required this.title,
    this.tracks = const [],
    this.cover,
    this.provenance,
  });
  final String id;
  bool get isLike => id == likeId;
  final String title;
  final List<Track> tracks;
  final CoverUri? cover;
  final AlbumProvenance? provenance;
  CoverUri? get artwork =>
      cover ?? (tracks.isEmpty ? null : tracks.first.cover);
  Album copyWith({
    String? title,
    List<Track>? tracks,
    CoverUri? cover,
    AlbumProvenance? provenance,
  }) => Album(
    id: id,
    title: title ?? this.title,
    tracks: tracks ?? this.tracks,
    cover: cover ?? this.cover,
    provenance: provenance ?? this.provenance,
  );
}

/// Issued only when the provider has established offline rights for this media.
class RemoteDownloadGrant {
  const RemoteDownloadGrant({
    this.sha256,
    this.bytes,
    required this.extension,
    required this.permission,
    this.representation,
    this.alternateUris = const [],
  });

  /// Optional provider digest, never fabricated from an unrelated response.
  final String? sha256;

  /// Optional provider length; otherwise transport must establish an exact bound.
  final int? bytes;
  final String extension;
  final String permission;

  /// Stable representation identity without a URL, credential or signature.
  final String? representation;

  /// Ephemeral provider-returned mirrors for this exact representation.
  final List<String> alternateUris;
}

class StreamMirrors {
  const StreamMirrors({this.primary = const [], this.externalAudio = const []});

  final List<String> primary;
  final List<String> externalAudio;
}

class PlaybackSource {
  const PlaybackSource(
    this.uri, {
    this.headers = const {},
    this.downloadGrant,
    this.externalAudioUri,
    this.streamMirrors,
  });
  final String uri;
  final Map<String, String> headers;
  final RemoteDownloadGrant? downloadGrant;
  final String? externalAudioUri;
  final StreamMirrors? streamMirrors;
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
  const Bookmark(this.trackId, this.position, this.label, {this.id});
  final int? id;
  final String trackId;
  final Duration position;
  final String label;
}
