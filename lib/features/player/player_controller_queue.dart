part of 'player_controller.dart';

extension _PlayerControllerQueueOperations on PlayerController {
  Future<void> _queueAlbumAction(Future<void> Function() action) {
    final previous = _albumActionDone;
    final done = Completer<void>();
    _albumActionDone = done.future;
    return () async {
      try {
        if (previous != null) await previous;
        while (_transitionDone != null && !_closed) {
          await _transitionDone!.future;
        }
        if (!_closed) await _transition(action);
      } finally {
        if (identical(_albumActionDone, done.future)) _albumActionDone = null;
        done.complete();
      }
    }();
  }

  Future<void> _setAlbumMode(
    String? owner,
    PlaybackMode value, {
    bool refreshHistory = false,
  }) => _queueAlbumAction(() async {
    if (owner != null) await history?.saveAlbumMode(owner, value);
    if (_closed || owner != albumId) return;
    _mode = value;
    if (_heardCursor + 1 < _heard.length) {
      _heard.removeRange(_heardCursor + 1, _heard.length);
    }
    _resetShuffle();
    if (owner != null && refreshHistory) historyRevision.value++;
  });

  void _selectQueue(
    List<Track> tracks,
    int at, {
    Album? album,
    PlaybackMode mode = PlaybackMode.sequential,
    Duration? resume,
    bool ephemeral = false,
    MediaMode mediaMode = MediaMode.audio,
  }) {
    queue = List.unmodifiable(tracks);
    index = at;
    _album = album;
    _mediaMode = mediaMode;
    _ephemeral = ephemeral;
    _retainingAlbumSnapshot = false;
    _mode = mode;
    _resumeOverride = resume;
    _pendingSeek = null;
    _historyOwner = null;
    _positionTrackId = null;
    _heard.clear();
    _heardCursor = -1;
    _heardTarget = null;
    _resetShuffle();
  }

  void _resetShuffle() {
    _shuffleVisited.clear();
    if (current != null) _shuffleVisited.add(current!.id);
    _shuffleBag
      ..clear()
      ..addAll(
        queue
            .where((track) => track.id != current?.id)
            .map((track) => track.id),
      )
      ..shuffle(_random);
  }

  Future<Album> _existingAlbum(
    Album requested, {
    bool allowRetainedSnapshot = false,
  }) async {
    final existing = history == null
        ? requested
        : await history!.historyAlbum(requested.id);
    if (allowRetainedSnapshot &&
        _retainingAlbumSnapshot &&
        requested.id == albumId) {
      return _album!;
    }
    if (existing == null) {
      throw const AppFailure.localized(MessageKey.albumMissing);
    }
    if (existing.tracks.isEmpty) {
      throw const AppFailure.localized(MessageKey.albumEmpty);
    }
    return existing;
  }

  Future<bool> _refreshAlbumQueue() async {
    if (_album == null || history == null || _retainingAlbumSnapshot) {
      return true;
    }
    final selected = current;
    final fresh = await history!.historyAlbum(_album!.id);
    if (_closed) return false;
    if (_retainingAlbumSnapshot) return true;
    final at = selected == null || fresh == null
        ? -1
        : fresh.tracks.indexWhere(
            (track) => sameTrackIdentity(track, selected),
          );
    if (fresh == null || at < 0) {
      await engine.pause();
      await audioFocus?.deactivate();
      _loaded = false;
      _setError(
        fresh == null ? MessageKey.albumMissing : MessageKey.chapterMissing,
      );
      return false;
    }
    _adoptAlbumQueue(fresh, at);
    return true;
  }

  void _adoptAlbumQueue(Album fresh, int at) {
    _album = fresh;
    queue = List.unmodifiable(fresh.tracks);
    index = at;
    final ids = queue.map((track) => track.id).toSet();
    final prefix = _heard.take(_heardCursor + 1).where(ids.contains).length;
    _heard.removeWhere((id) => !ids.contains(id));
    _heardCursor = prefix - 1;
    _shuffleVisited.retainAll(ids);
    _shuffleBag.removeWhere((id) => !ids.contains(id));
    _shuffleBag.addAll(
      ids.where(
        (id) => !_shuffleVisited.contains(id) && !_shuffleBag.contains(id),
      ),
    );
  }

  void _markHeard() {
    final target = _heardTarget;
    if (target != null &&
        target >= 0 &&
        target < _heard.length &&
        _heard[target] == current!.id) {
      _heardCursor = target;
    } else {
      if (_heardCursor + 1 < _heard.length) {
        _heard.removeRange(_heardCursor + 1, _heard.length);
      }
      _heard.add(current!.id);
      if (_heard.length > maxTimelineEntries) _heard.removeAt(0);
      _heardCursor = _heard.length - 1;
    }
    _heardTarget = null;
  }

  Future<void> _recordPlay() async {
    final owner = _historyOwner;
    if (history == null || owner == null || _closed || _openFailed) return;
    try {
      final session = await history!.recordPlayback(
        track: owner.track,
        albumId: owner.albumId,
        albumTitle: _album?.title,
        position: position.value,
        playedAt: _clock().toUtc(),
      );
      if (_closed) return;
      _historyOwner = (
        albumId: owner.albumId,
        track: owner.track,
        sessionId: session,
      );
      historyRevision.value++;
    } catch (_) {
      if (_closed) return;
      _setError(MessageKey.historySaveFailed);
      _notify();
    }
  }
}
