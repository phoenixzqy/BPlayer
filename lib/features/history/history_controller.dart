import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/history.dart';
import '../../core/models.dart';
import '../player/player_controller.dart';

class HistoryController extends ChangeNotifier {
  HistoryController(this.repository, this.player) {
    player.historyRevision.addListener(_changed);
  }
  final HistoryRepository repository;
  final PlayerController player;
  List<AlbumHistoryEntry> albums = const [];
  List<PlaybackHistoryEntry> timeline = const [];
  bool loading = false;
  bool _paging = false;
  bool get loadingMore => loading && _paging;
  bool get pageFailed => _paging && errorMessage != null;
  bool hasMore = false;
  String? error;
  AppMessage? errorMessage;
  bool _closed = false;
  bool _reload = false;

  void _changed() => unawaited(load());
  void _setError(Object value, MessageKey fallback) {
    errorMessage = value is AppFailure
        ? value.presentation
        : AppMessage(fallback);
    error = value is AppFailure ? value.message : errorMessage!.message;
  }

  Future<void> load() async {
    if (_closed) return;
    if (loading) {
      _reload = true;
      return;
    }
    loading = true;
    _paging = false;
    error = null;
    errorMessage = null;
    notifyListeners();
    try {
      do {
        _reload = false;
        final recentAlbums = await repository.loadAlbumHistory();
        if (_closed) return;
        final recentTimeline = await repository.loadTimeline();
        if (_closed) return;
        albums = List.unmodifiable(recentAlbums);
        timeline = List.unmodifiable(recentTimeline);
        hasMore = recentTimeline.length == 100;
      } while (_reload && !_closed);
    } catch (value) {
      if (!_closed) {
        _setError(value, MessageKey.historyLoadFailed);
      }
    } finally {
      loading = false;
      if (!_closed) {
        notifyListeners();
        if (_reload) unawaited(load());
      }
    }
  }

  Future<void> loadMore() async {
    if (_closed ||
        loading ||
        !hasMore ||
        timeline.length >= maxTimelineEntries) {
      return;
    }
    loading = true;
    _paging = true;
    error = null;
    errorMessage = null;
    notifyListeners();
    try {
      final next = await repository.loadTimeline(offset: timeline.length);
      if (_closed) return;
      final ids = timeline.map((entry) => entry.id).toSet();
      timeline = List.unmodifiable(
        [
          ...timeline,
          ...next.where((entry) => ids.add(entry.id)),
        ].take(maxTimelineEntries),
      );
      hasMore = next.length == 100 && timeline.length < maxTimelineEntries;
    } catch (value) {
      if (!_closed) {
        _setError(value, MessageKey.historyMoreFailed);
      }
    } finally {
      loading = false;
      if (!_closed) {
        notifyListeners();
        if (_reload) unawaited(load());
      }
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    if (_closed) return;
    error = null;
    errorMessage = null;
    try {
      await action();
      await load();
    } catch (value) {
      if (_closed) return;
      _setError(value, MessageKey.historyUpdateFailed);
      notifyListeners();
    }
  }

  Future<void> resumeAlbum(AlbumHistoryEntry entry) => _act(() async {
    final album = await repository.historyAlbum(entry.albumId);
    if (album == null) {
      throw const AppFailure.localized(MessageKey.albumMissing);
    }
    await player.resumeAlbum(album);
  });
  Future<void> replay(PlaybackHistoryEntry entry) =>
      _act(() => player.replayTimeline(entry));
  Future<void> setMode(AlbumHistoryEntry entry, PlaybackMode mode) =>
      _act(() => player.setAlbumMode(entry.albumId, mode));
  Future<void> removeAlbum(String albumId) =>
      _act(() => repository.removeAlbumHistory(albumId));
  Future<void> removeTimeline(int id) =>
      _act(() => repository.removeTimelineEntry(id));
  Future<void> clearAlbums() => _act(repository.clearAlbumHistory);
  Future<void> clearTimeline() => _act(repository.clearTimeline);
  Future<void> clearAll() => _act(repository.clearHistory);

  @override
  void dispose() {
    _closed = true;
    player.historyRevision.removeListener(_changed);
    super.dispose();
  }
}
