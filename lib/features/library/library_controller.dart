import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/contracts.dart';
import '../../core/models.dart';
import '../../core/artwork.dart';
import '../../core/album_source.dart';
import '../../core/catalog.dart';
import '../../core/catalog_request.dart';

class LibraryController extends ChangeNotifier {
  LibraryController(
    this.repository,
    this.picker, [
    this.demo,
    this.sourceCatalog,
    this.artwork,
  ]);
  final LibraryRepository repository;
  final LocalAudioPicker picker;
  final Catalog? demo;
  final SourcePreviewCatalog? sourceCatalog;
  final AlbumArtworkStore? artwork;

  /// Composition can retain a running queue without coupling imports to playback.
  void Function(String albumId)? onSourceSyncApplied;
  bool get canSyncSource =>
      sourceCatalog != null && repository is SourceSyncRepository;
  bool syncingSource = false;
  bool _disposed = false;
  CatalogRequest? _sourceRequest;

  Future<SourceSyncPreview> previewSourceSync(Album album) async {
    if (_disposed || !canSyncSource || album.provenance == null) {
      throw const AppFailure.localized(MessageKey.sourceSyncUnavailable);
    }
    if (syncingSource) {
      throw const AppFailure.localized(MessageKey.sourceSyncConflict);
    }
    syncingSource = true;
    final request = CatalogRequest();
    _sourceRequest = request;
    notifyListeners();
    try {
      final catalog = sourceCatalog!;
      final url = album.provenance!.source.canonicalUrl;
      final snapshot = catalog is CancellableSourcePreviewCatalog
          ? await catalog.previewSource(url, request: request)
          : await catalog.previewSource(url);
      if (_disposed || request.isCancelled) {
        throw const AppFailure.localized(MessageKey.sourceSyncConflict);
      }
      final upstream = snapshot.provenance;
      if (upstream == null) {
        throw const AppFailure.localized(MessageKey.sourceSyncIncomplete);
      }
      final current = (await repository.loadAlbums())
          .where((a) => a.id == album.id)
          .firstOrNull;
      if (current == null || albumSnapshot(current) != albumSnapshot(album)) {
        throw const AppFailure.localized(MessageKey.sourceSyncConflict);
      }
      return SourceSyncPreview(album, upstream);
    } finally {
      request.cancel();
      _sourceRequest = null;
      syncingSource = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> applySourceSync(
    SourceSyncPreview preview, {
    bool removeMissing = false,
    bool useSourceOrder = false,
  }) async {
    final repo = repository;
    if (repo is! SourceSyncRepository) {
      throw const AppFailure.localized(MessageKey.sourceSyncUnavailable);
    }
    final replacement = preview.apply(
      removeMissing: removeMissing,
      useSourceOrder: useSourceOrder,
    );
    await (repo as SourceSyncRepository).applySourceSync(
      preview.album,
      replacement,
    );
    if (!_disposed) onSourceSyncApplied?.call(replacement.id);
    albums = albums
        .map((a) => a.id == replacement.id ? replacement : a)
        .toList();
    if (selected?.id == replacement.id) selected = replacement;
    if (!_disposed) notifyListeners();
    _maintainArtwork(
      'updating source-synchronized album artwork',
      () => artwork!.upsertAlbum(replacement.id, replacement.artwork),
    );
  }

  bool get canUseDemo => demo != null;
  List<Album> albums = [Album.like];
  final Set<String> _liked = {};
  final Set<String> _likedPages = {};
  ({String key, Track track})? _resolvedSummaryLike;
  bool changingLike = false;
  static String _likeIdentity(Track track) =>
      track.kind == SourceKind.bilibili || track.source.isNotEmpty
      ? sourceTrackIdentity(track)
      : '${track.kind.name}:${track.id}';
  static String _summaryLikeKey(Track track) =>
      '${track.kind.name}:${track.source}';
  bool isLiked(Track track) =>
      _liked.contains(_likeIdentity(track)) ||
      (track.kind == SourceKind.bilibili &&
          track.cid == null &&
          (track.page == null
              ? _resolvedSummaryLike?.key == _summaryLikeKey(track) &&
                    _liked.contains(_likeIdentity(_resolvedSummaryLike!.track))
              : _likedPages.contains('${track.source}:${track.page}')));
  Album get likeAlbum => albums.firstWhere((album) => album.isLike);
  int get regularAlbumCount => albums.where((album) => !album.isLike).length;
  bool get hasRegularAlbums => regularAlbumCount > 0;
  Album? selected;
  Future<void> load() async {
    final loaded = await repository.loadAlbums();
    final like = loaded.where((album) => album.isLike).firstOrNull;
    if (like == null) await repository.saveAlbum(Album.like);
    albums = [like ?? Album.like, ...loaded.where((album) => !album.isLike)];
    _resolvedSummaryLike = null;
    _indexLikes();
    if (selected != null) {
      selected = albums.where((album) => album.id == selected!.id).firstOrNull;
    }
    if (!_disposed) notifyListeners();
    _maintainArtwork(
      'reconciling loaded album artwork',
      () => artwork!.synchronizeAlbums({
        for (final album in albums) album.id: album.artwork,
      }),
    );
  }

  void select(Album? album) {
    selected = album;
    notifyListeners();
  }

  Future<Album> create(
    String title, [
    List<Track> tracks = const [],
    CoverUri? cover,
    AlbumProvenance? provenance,
  ]) async {
    if (_disposed) throw const AppFailure.localized(MessageKey.sessionExpired);
    if (albums.where((album) => !album.isLike).length >= 200) {
      throw const AppFailure.localized(MessageKey.albumLimit);
    }
    final album = Album(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: title.trim().isEmpty
          ? MessageKey.untitledAlbum.diagnostic
          : title.trim(),
      tracks: List.unmodifiable(tracks),
      cover: cover,
      provenance: provenance,
    );
    await repository.saveAlbum(album);
    albums = [likeAlbum, album, ...albums.where((album) => !album.isLike)];
    selected = album;
    if (!_disposed) notifyListeners();
    _maintainArtwork(
      'registering created album artwork',
      () => artwork!.upsertAlbum(album.id, album.artwork),
    );
    return album;
  }

  Future<void> update(Album album) async {
    if (_disposed) throw const AppFailure.localized(MessageKey.sessionExpired);
    if (album.isLike) {
      if (album.title != Album.like.title || album.provenance != null) {
        throw const AppFailure.localized(MessageKey.likeAlbumProtected);
      }
      final identities = <String>{};
      final tracks = album.tracks
          .where((track) => identities.add(_likeIdentity(track)))
          .toList(growable: false);
      if (tracks.any(
        (track) => track.kind == SourceKind.bilibili && (track.cid ?? 0) <= 0,
      )) {
        throw const AppFailure.localized(MessageKey.noChapters);
      }
      await _changeLike(() => _update(album.copyWith(tracks: tracks)));
      return;
    }
    await _update(album);
  }

  void _indexLikes() {
    _liked
      ..clear()
      ..addAll(likeAlbum.tracks.map(_likeIdentity));
    _likedPages
      ..clear()
      ..addAll(
        likeAlbum.tracks
            .where((track) => track.kind == SourceKind.bilibili)
            .map((track) => '${track.source}:${track.page}'),
      );
  }

  Future<void> _changeLike(Future<void> Function() change) async {
    if (_disposed) throw const AppFailure.localized(MessageKey.sessionExpired);
    if (changingLike) throw const AppFailure.localized(MessageKey.likeBusy);
    changingLike = true;
    notifyListeners();
    try {
      await change();
      _indexLikes();
    } finally {
      changingLike = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> toggleLike(Track track) => _changeLike(() async {
    final summaryKey = track.page == null ? _summaryLikeKey(track) : null;
    final cachedSummary =
        summaryKey != null && _resolvedSummaryLike?.key == summaryKey
        ? _resolvedSummaryLike!.track
        : null;
    Track? newlyResolvedSummary;
    if (track.kind == SourceKind.bilibili && track.cid == null) {
      final existing = track.page == null
          ? const <Track>[]
          : likeAlbum.tracks
                .where(
                  (item) =>
                      item.kind == track.kind &&
                      item.source == track.source &&
                      item.page == track.page,
                )
                .toList(growable: false);
      if (cachedSummary != null) {
        track = cachedSummary;
      } else if (existing.length == 1) {
        track = existing.single;
      } else {
        final catalog = sourceCatalog;
        if (catalog == null) {
          throw const AppFailure.localized(MessageKey.noChapters);
        }
        final request = CatalogRequest();
        _likeRequest = request;
        try {
          final source = AlbumSourceIdentity(
            kind: AlbumSourceKind.video,
            id: track.source,
            page: track.page,
          ).canonicalUrl;
          final preview = catalog is CancellableSourcePreviewCatalog
              ? await catalog.previewSource(source, request: request)
              : await catalog.previewSource(source);
          final matches = preview.tracks
              .where(
                (item) =>
                    item.kind == track.kind &&
                    item.source == track.source &&
                    (track.page == null || item.page == track.page) &&
                    (item.cid ?? 0) > 0,
              )
              .toList(growable: false);
          if (matches.length != 1) {
            throw const AppFailure.localized(MessageKey.noChapters);
          }
          track = matches.single;
          if (summaryKey != null) newlyResolvedSummary = track;
        } finally {
          request.cancel();
          _likeRequest = null;
        }
      }
    }
    if (_disposed) throw const AppFailure.localized(MessageKey.sessionExpired);
    if (newlyResolvedSummary != null) {
      _resolvedSummaryLike = (key: summaryKey!, track: newlyResolvedSummary);
      if (isLiked(track)) return;
    }
    final identity = _likeIdentity(track);
    final current = likeAlbum;
    await _update(
      current.copyWith(
        tracks: isLiked(track)
            ? current.tracks
                  .where((item) => _likeIdentity(item) != identity)
                  .toList()
            : [...current.tracks, track],
      ),
    );
  });

  CatalogRequest? _likeRequest;

  Future<void> _update(Album album) async {
    if (album.tracks.length > 500) {
      throw const AppFailure.localized(MessageKey.chapterLimit);
    }
    final previous = albums.where((a) => a.id == album.id).firstOrNull;
    if (previous?.provenance != null && album.provenance != null) {
      final current = album.tracks.map(sourceTrackIdentity).toSet();
      album = album.copyWith(
        provenance: album.provenance!.excluding(
          previous!.tracks
              .map(sourceTrackIdentity)
              .where((id) => !current.contains(id)),
        ),
      );
    }
    await repository.saveAlbum(album);
    albums = albums.map((a) => a.id == album.id ? album : a).toList();
    if (selected?.id == album.id) selected = album;
    if (!_disposed) notifyListeners();
    _maintainArtwork(
      'updating edited album artwork',
      () => artwork!.upsertAlbum(album.id, album.artwork),
    );
  }

  Future<void> merge(Album album, List<Track> incoming) async {
    album = albums.firstWhere((current) => current.id == album.id);
    if (album.isLike) {
      await update(album.copyWith(tracks: [...album.tracks, ...incoming]));
      return;
    }
    final ids = album.tracks.map((t) => t.id).toSet();
    await update(
      album.copyWith(
        tracks: [...album.tracks, ...incoming.where((t) => ids.add(t.id))],
      ),
    );
  }

  Future<void> remove(Album album) async {
    if (album.isLike) {
      throw const AppFailure.localized(MessageKey.likeAlbumProtected);
    }
    await repository.deleteAlbum(album.id);
    albums = albums.where((a) => a.id != album.id).toList();
    if (selected?.id == album.id) selected = null;
    if (!_disposed) notifyListeners();
    _maintainArtwork(
      'removing deleted album artwork',
      () => artwork!.removeAlbum(album.id),
    );
  }

  void _maintainArtwork(String context, Future<void> Function() operation) {
    if (artwork == null) return;
    unawaited(
      Future<void>.sync(operation).catchError((Object error, StackTrace stack) {
        if (error is ArtworkStoreDisposed) return;
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'BPlayer album artwork cache',
            context: ErrorDescription(context),
          ),
        );
      }),
    );
  }

  Future<void> importFiles({String? title}) async {
    final tracks = await picker.pick();
    if (_disposed) throw const AppFailure.localized(MessageKey.sessionExpired);
    if (tracks.isNotEmpty) {
      await create(title ?? MessageKey.localListening.diagnostic, tracks);
    }
  }

  Future<void> openDemo({String? title}) async {
    final catalog = demo;
    if (catalog == null) {
      throw const AppFailure.localized(MessageKey.unknownDemo);
    }

    final tracks = await catalog.importSource('demo');
    final ids = tracks.map((track) => track.id).toSet();
    final existing = albums
        .where((a) => !a.isLike && a.tracks.any((t) => ids.contains(t.id)))
        .firstOrNull;
    if (existing != null) {
      select(existing);
    } else {
      await create(title ?? MessageKey.demoAlbum.diagnostic, tracks);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    onSourceSyncApplied = null;
    _sourceRequest?.cancel();
    _likeRequest?.cancel();
    super.dispose();
  }
}
