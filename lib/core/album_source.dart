import 'dart:convert';
import 'models.dart';

String albumSnapshot(Album album) => jsonEncode({
  'id': album.id,
  'title': album.title,
  'cover': album.cover?.toString(),
  'tracks': album.tracks.map((t) => t.toJson()).toList(),
  'provenance': album.provenance?.toJson(),
});

/// A transactional compare-and-set prevents stale previews resurrecting albums.
abstract interface class SourceSyncRepository {
  Future<void> applySourceSync(Album expected, Album replacement);
}

String _identity(Track track) => sourceTrackIdentity(track);
bool _same(Object? a, Object? b) => '$a' == '$b';

class SourceSyncPreview {
  SourceSyncPreview(this.album, this.upstream) {
    if (album.provenance == null ||
        album.provenance!.source.canonicalUrl != upstream.source.canonicalUrl) {
      throw const AppFailure.localized(MessageKey.sourceSyncUnavailable);
    }
  }
  final Album album;
  final AlbumProvenance upstream;
  AlbumProvenance get baseline => album.provenance!;
  Map<String, Track> get _before => {
    for (final track in baseline.tracks) _identity(track): track,
  };
  Map<String, Track> get _after => {
    for (final track in upstream.tracks) _identity(track): track,
  };
  List<Track> get additions {
    final before = _before;
    return upstream.tracks
        .where((t) => !before.containsKey(_identity(t)))
        .toList();
  }

  List<Track> get removals {
    final after = _after;
    return baseline.tracks
        .where((t) => !after.containsKey(_identity(t)))
        .toList();
  }

  List<Track> get metadataChanges {
    final before = _before;
    return upstream.tracks.where((t) {
      final old = before[_identity(t)];
      return old != null &&
          (old.title != t.title ||
              old.author != t.author ||
              old.duration != t.duration ||
              !_same(old.cover, t.cover));
    }).toList();
  }

  bool get albumMetadataChanged =>
      baseline.title != upstream.title ||
      !_same(baseline.cover, upstream.cover);
  bool get orderChanged {
    final before = _before;
    final after = _after;
    return baseline.tracks
            .where((t) => after.containsKey(_identity(t)))
            .map(_identity)
            .join('|') !=
        upstream.tracks
            .where((t) => before.containsKey(_identity(t)))
            .map(_identity)
            .join('|');
  }

  Album apply({bool removeMissing = false, bool useSourceOrder = false}) {
    final before = _before;
    final after = _after;
    final localIdentities = album.tracks.map(_identity).toSet();
    final excluded = {
      ...baseline.excluded,
      ...before.keys.where((identity) => !localIdentities.contains(identity)),
      if (removeMissing)
        ...before.keys.where((identity) => !after.containsKey(identity)),
    };
    final ids = album.tracks.map((t) => t.id).toSet();
    final merged = <Track>[];
    for (final local in album.tracks) {
      final identity = _identity(local);
      final old = before[identity];
      final next = after[identity];
      if (old != null && next == null && removeMissing) continue;
      if (old == null || next == null) {
        merged.add(local);
        continue;
      }
      merged.add(
        Track(
          id: local.id,
          kind: local.kind,
          source: local.source,
          cid: local.cid,
          page: local.page,
          title: local.title == old.title ? next.title : local.title,
          author: local.author == old.author ? next.author : local.author,
          duration: local.duration == old.duration
              ? next.duration
              : local.duration,
          cover: _same(local.cover, old.cover) ? next.cover : local.cover,
        ),
      );
    }
    for (final incoming in upstream.tracks) {
      final identity = _identity(incoming);
      if (!before.containsKey(identity) &&
          !excluded.contains(identity) &&
          localIdentities.add(identity)) {
        if (!ids.add(incoming.id)) {
          throw const AppFailure.localized(MessageKey.sourceSyncConflict);
        }
        merged.add(incoming);
      }
    }
    if (merged.length > 500) {
      throw const AppFailure.localized(MessageKey.chapterLimit);
    }
    if (useSourceOrder) {
      final byIdentity = {for (final track in merged) _identity(track): track};
      final ordered = <Track>[
        for (final track in upstream.tracks)
          if (byIdentity.containsKey(_identity(track)))
            byIdentity.remove(_identity(track))!,
      ];
      ordered.addAll(merged.where((t) => byIdentity.containsKey(_identity(t))));
      merged
        ..clear()
        ..addAll(ordered);
    }
    return Album(
      id: album.id,
      title: album.title == baseline.title
          ? upstream.title ?? album.title
          : album.title,
      cover:
          (_same(album.cover, baseline.cover) ||
              _same(album.cover, baseline.artwork))
          ? upstream.artwork
          : album.cover,
      tracks: List.unmodifiable(merged),
      provenance: upstream.excluding(excluded),
    );
  }
}
