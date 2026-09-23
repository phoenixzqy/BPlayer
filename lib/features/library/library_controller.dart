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
  List<Album> albums = [];
  Album? selected;
  Future<void> load() async {
    final loaded = await repository.loadAlbums();
    albums = loaded;
    if (!_disposed) notifyListeners();
    _maintainArtwork(
      'reconciling loaded album artwork',
      () => artwork!.synchronizeAlbums({
        for (final album in loaded) album.id: album.artwork,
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
    if (albums.length >= 200) {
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
    albums = [album, ...albums];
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
    final ids = album.tracks.map((t) => t.id).toSet();
    await update(
      album.copyWith(
        tracks: [...album.tracks, ...incoming.where((t) => ids.add(t.id))],
      ),
    );
  }

  Future<void> remove(Album album) async {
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
        .where((a) => a.tracks.any((t) => ids.contains(t.id)))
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
    super.dispose();
  }
}
