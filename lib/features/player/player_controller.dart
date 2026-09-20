import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../../core/contracts.dart';
import '../../core/history.dart';
import '../../core/models.dart';

class PlayerController extends ChangeNotifier {
  PlayerController(
    this.engine,
    this.resolver,
    this.repository, {
    HistoryRepository? history,
    Random? random,
    DateTime Function()? clock,
  }) : history =
           history ??
           (repository is HistoryRepository
               ? repository as HistoryRepository
               : null),
       _random = random ?? Random(),
       _clock = clock ?? DateTime.now {
    _subscriptions.addAll([
      engine.positions.listen(_position),
      engine.durations.listen((v) {
        if (!_closed && !_openFailed && v > Duration.zero) duration.value = v;
      }),
      engine.playing.listen((v) {
        if (_closed) return;
        isPlaying = v && _loaded && !_openFailed;
        notifyListeners();
      }),
      engine.buffering.listen((value) {
        if (buffering == value || _closed) return;
        buffering = value;
        notifyListeners();
      }),
      engine.completed.listen((v) {
        if (!v || !_loaded || _closed) return;
        if (_opening) {
          _completedTrackId = _positionTrackId;
        } else {
          unawaited(next().catchError(_navigationError));
        }
      }),
      engine.errors.listen(_engineError),
    ]);
  }
  final AudioEngine engine;
  final PlaybackResolver resolver;
  final LibraryRepository repository;
  final HistoryRepository? history;
  final Random _random;
  final DateTime Function() _clock;
  final historyRevision = ValueNotifier(0);
  Album? _album;
  Album? get album => _album;
  String? get albumId => _album?.id;
  PlaybackMode _mode = PlaybackMode.sequential;
  PlaybackMode get mode => _mode;
  final List<String> _heard = [];
  int _heardCursor = -1;
  int? _heardTarget;
  final List<String> _shuffleBag = [];
  final Set<String> _shuffleVisited = {};
  Duration? _resumeOverride;
  ({String? albumId, Track track, Duration position})? _pendingSeek;
  bool _openSequencePlayed = false;
  ({String? albumId, Track track, int? sessionId})? _historyOwner;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final position = ValueNotifier(Duration.zero);
  final duration = ValueNotifier(Duration.zero);
  List<Track> queue = [];
  int index = 0;
  Track? get current => queue.isEmpty ? null : queue[index];
  bool isPlaying = false;
  bool buffering = false;
  bool _opening = false;
  Completer<void>? _transitionDone;
  bool get loading => _opening;
  double rate = 1;
  String? error;
  AppMessage? errorMessage;
  void _setError(MessageKey key) {
    errorMessage = AppMessage(key);
    error = errorMessage!.message;
  }

  void _setException(Object value, MessageKey fallback) {
    errorMessage = value is AppFailure
        ? value.presentation
        : AppMessage(fallback);
    error = value is AppFailure ? value.message : errorMessage!.message;
  }

  Timer? _sleep;
  DateTime? sleepUntil;
  int _lastSavedSecond = -1;
  int _generation = 0;
  bool _closed = false;
  bool _expiryRetryUsed = false;
  bool _retryAfterOpen = false;
  bool _openFailed = false;
  // Queue selection can change before an asynchronous open acquires a position.
  String? _positionTrackId;
  String? _completedTrackId;
  bool _expiryShaped(String message) =>
      RegExp(r'\b(403|410)\b|expired', caseSensitive: false).hasMatch(message);

  void _engineError(String message) {
    if (_closed) return;
    final resumePlaying = isPlaying;
    _loaded = false;
    _openFailed = true;
    if (current?.kind == SourceKind.bilibili &&
        _expiryShaped(message) &&
        !_expiryRetryUsed) {
      _expiryRetryUsed = true;
      if (_opening) {
        _retryAfterOpen = true;
      } else {
        unawaited(
          _transition(() async {
            await persist();
            await _open(retry: true, playAfter: resumePlaying);
          }).catchError(_playbackError),
        );
      }
      return;
    }
    _setError(
      message.toLowerCase().contains('audio device')
          ? MessageKey.noAudioDevice
          : RegExp(
              r'tcp:|https?:|HTTP|connection|timed out',
              caseSensitive: false,
            ).hasMatch(message)
          ? MessageKey.networkFailed
          : MessageKey.decodeFailed,
    );
    notifyListeners();
    if (!_opening) {
      unawaited(_transition(persist).catchError(_playbackError));
    }
  }

  void _playbackError(Object value) {
    if (_closed) return;
    _setException(value, MessageKey.playbackFailed);
    notifyListeners();
  }

  void _position(Duration value) {
    if (_opening || _closed || !_loaded || _positionTrackId == null) return;
    if ((value.inMilliseconds - position.value.inMilliseconds).abs() >= 250) {
      position.value = value;
    }
    if (current != null && value.inSeconds ~/ 5 != _lastSavedSecond) {
      _lastSavedSecond = value.inSeconds ~/ 5;
      unawaited(persist().catchError(_persistenceError));
    }
  }

  Future<void> persist() async {
    final owner = _positionTrackId;
    final saved = position.value;
    final historyOwner = _historyOwner;
    final knownDuration = duration.value;
    if (owner == null) return;
    if (historyOwner?.albumId == null) {
      await repository.savePosition(
        owner,
        resumablePosition(saved, knownDuration),
      );
    }
    if (historyOwner?.sessionId != null && history != null) {
      await history!.updateHistoryPosition(
        sessionId: historyOwner!.sessionId!,
        track: knownDuration > Duration.zero
            ? historyOwner.track.withDuration(knownDuration)
            : historyOwner.track,
        albumId: historyOwner.albumId,
        position: saved,
      );
    }
  }

  void _persistenceError(Object _) {
    if (_closed) return;
    _setError(MessageKey.progressSaveFailed);
    notifyListeners();
  }

  void _navigationError(Object value) {
    if (_closed) return;
    _setException(value, MessageKey.nextChapterFailed);
    notifyListeners();
  }

  Future<void> _transition(Future<void> Function() action) async {
    if (_opening || _closed) return;
    _opening = true;
    final done = _transitionDone = Completer<void>();
    notifyListeners();
    try {
      await action();
    } finally {
      if (_openFailed && !_closed) {
        try {
          await engine.stop();
          isPlaying = false;
          buffering = false;
        } catch (value) {
          _playbackError(value);
        }
      }
      _opening = false;
      _transitionDone = null;
      done.complete();
      _lastSavedSecond = -1;
      final completed = _completedTrackId;
      _completedTrackId = null;
      if (!_closed) {
        notifyListeners();
        if (completed != null && completed == _positionTrackId && _loaded) {
          unawaited(next().catchError(_navigationError));
        }
      }
    }
  }

  Future<void> removeAlbum(String id, Future<void> Function() remove) async {
    while (_transitionDone != null) {
      await _transitionDone!.future;
    }
    if (_closed) {
      throw const AppFailure.localized(MessageKey.playbackFailed);
    }
    await _transition(() async {
      if (albumId == id) {
        await persist();
        _loaded = false;
        await engine.stop();
        _selectQueue(const [], 0);
        _openFailed = false;
        _retryAfterOpen = false;
        isPlaying = false;
        buffering = false;
        position.value = Duration.zero;
        duration.value = Duration.zero;
        error = null;
        errorMessage = null;
      }
      await remove();
      if (!_closed) historyRevision.value++;
    });
  }

  Future<void> restore(List<Album> albums) => _transition(() async {
    if (history != null) {
      final recentAlbums = await history!.loadAlbumHistory(limit: 1);
      final timeline = await history!.loadTimeline(limit: 1);
      if (_closed) return;
      final recentAlbum = recentAlbums.firstOrNull;
      final recentPlay = timeline.firstOrNull;
      if (recentAlbum != null &&
          (recentPlay == null ||
              recentAlbum.lastPlayedAt.isAfter(recentPlay.playedAt) ||
              (recentAlbum.lastPlayedAt == recentPlay.playedAt &&
                  recentAlbum.sessionId >= recentPlay.id))) {
        final savedAlbum = await history!.historyAlbum(recentAlbum.albumId);
        if (_closed) return;
        if (savedAlbum == null || !recentAlbum.canResume) return;
        final at = savedAlbum.tracks.indexWhere(
          (track) => sameTrackIdentity(track, recentAlbum.track),
        );
        if (at < 0) return;
        _selectQueue(
          savedAlbum.tracks,
          at,
          album: savedAlbum,
          mode: recentAlbum.mode,
          resume: resumablePosition(
            recentAlbum.position,
            recentAlbum.track.duration,
          ),
        );
        _positionTrackId = recentAlbum.track.id;
        _historyOwner = (
          albumId: savedAlbum.id,
          track: savedAlbum.tracks[at],
          sessionId: recentAlbum.sessionId,
        );
        position.value = recentAlbum.position;
        duration.value = current!.duration;
        return;
      }
      if (recentPlay != null) {
        if (recentPlay.albumId != null) return;
        _selectQueue([recentPlay.track], 0, resume: recentPlay.position);
        _positionTrackId = recentPlay.track.id;
        _historyOwner = (
          albumId: null,
          track: recentPlay.track,
          sessionId: recentPlay.id,
        );
        position.value = recentPlay.position;
        duration.value = recentPlay.track.duration;
        return;
      }
    }
    final id = await repository.loadLastTrack();
    if (_closed) return;
    final matches = albums
        .where((album) => album.tracks.any((track) => track.id == id))
        .toList();
    for (final album in albums) {
      final found = album.tracks.indexWhere((t) => t.id == id);
      if (found >= 0) {
        final saved = await repository.loadPosition(id!);
        if (_closed) return;
        _selectQueue(
          matches.length > 1 ? [album.tracks[found]] : album.tracks,
          matches.length > 1 ? 0 : found,
        );
        _positionTrackId = id;
        position.value = saved;
        duration.value = current!.duration;
        return;
      }
    }
  });

  bool _loaded = false;
  Future<void> start(List<Track> tracks, int at) async {
    if (tracks.isEmpty) return;
    RangeError.checkValidIndex(at, tracks, 'at');
    await _transition(() async {
      await persist();
      if (_closed) return;
      _selectQueue(tracks, at);
      await _open();
    });
  }

  void _selectQueue(
    List<Track> tracks,
    int at, {
    Album? album,
    PlaybackMode mode = PlaybackMode.sequential,
    Duration? resume,
  }) {
    queue = List.unmodifiable(tracks);
    index = at;
    _album = album;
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

  Future<Album> _existingAlbum(Album requested) async {
    final existing = history == null
        ? requested
        : await history!.historyAlbum(requested.id);
    if (existing == null) {
      throw const AppFailure.localized(MessageKey.albumMissing);
    }
    if (existing.tracks.isEmpty) {
      throw const AppFailure.localized(MessageKey.albumEmpty);
    }
    return existing;
  }

  Future<void> startAlbum(Album album, {int at = 0, PlaybackMode? mode}) async {
    if (album.tracks.isEmpty) {
      throw const AppFailure.localized(MessageKey.albumEmpty);
    }
    RangeError.checkValidIndex(at, album.tracks, 'at');
    final selected = album.tracks[at];
    await _transition(() async {
      await persist();
      final existing = await _existingAlbum(album);
      if (_closed) return;
      final selectedIndex = existing.tracks.indexWhere(
        (track) => sameTrackIdentity(track, selected),
      );
      if (selectedIndex < 0) {
        throw const AppFailure.localized(MessageKey.chapterMissing);
      }
      final selectedMode =
          mode ??
          await history?.loadAlbumMode(existing.id) ??
          PlaybackMode.sequential;
      if (mode != null) await history?.saveAlbumMode(existing.id, mode);
      if (_closed) return;
      _selectQueue(
        existing.tracks,
        selectedIndex,
        album: existing,
        mode: selectedMode,
      );
      await _open();
    });
  }

  Future<void> selectChapter(int at) async {
    if (queue.isEmpty) return;
    RangeError.checkValidIndex(at, queue, 'at');
    final selected = queue[at];
    await _transition(() async {
      await persist();
      if (_closed) return;
      final fresh = _album == null ? null : await _existingAlbum(_album!);
      if (_closed) return;
      final tracks = fresh?.tracks ?? queue;
      final selectedIndex = tracks.indexWhere(
        (track) => sameTrackIdentity(track, selected),
      );
      if (selectedIndex < 0) {
        throw const AppFailure.localized(MessageKey.chapterMissing);
      }
      if (fresh == null) {
        index = selectedIndex;
      } else {
        _adoptAlbumQueue(fresh, selectedIndex);
      }
      _heardTarget = null;
      _resumeOverride = null;
      _pendingSeek = null;
      _resetShuffle();
      await _open();
    });
  }

  Future<void> resumeAlbum(Album album) => _transition(() async {
    await persist();
    final existing = await _existingAlbum(album);
    final resume = await history?.albumHistory(existing.id);
    if (_closed) return;
    final at = resume == null
        ? 0
        : existing.tracks.indexWhere(
            (track) => sameTrackIdentity(track, resume.track),
          );
    if (at < 0 || resume?.canResume == false) {
      throw const AppFailure.localized(MessageKey.resumeUnavailable);
    }
    final savedMode =
        await history?.loadAlbumMode(existing.id) ?? PlaybackMode.sequential;
    if (_closed) return;
    _selectQueue(
      existing.tracks,
      at,
      album: existing,
      mode: savedMode,
      resume: resume == null
          ? null
          : resumablePosition(resume.position, resume.track.duration),
    );
    await _open();
  });

  /// Replays the chronological snapshot independently of its former album.
  Future<void> replayTimeline(PlaybackHistoryEntry entry) =>
      _transition(() async {
        await persist();
        if (_closed) return;
        _selectQueue([entry.track], 0, resume: entry.position);
        await _open();
      });

  Future<void> setMode(PlaybackMode value) => _transition(() async {
    if (albumId != null) await history?.saveAlbumMode(albumId!, value);
    if (_closed) return;
    _mode = value;
    if (_heardCursor + 1 < _heard.length) {
      _heard.removeRange(_heardCursor + 1, _heard.length);
    }
    _resetShuffle();
    historyRevision.value++;
  });

  Future<bool> _refreshAlbumQueue() async {
    if (_album == null || history == null) return true;
    final selected = current;
    final fresh = await history!.historyAlbum(_album!.id);
    if (_closed) return false;
    final at = selected == null || fresh == null
        ? -1
        : fresh.tracks.indexWhere(
            (track) => sameTrackIdentity(track, selected),
          );
    if (fresh == null || at < 0) {
      await engine.pause();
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
      notifyListeners();
    }
  }

  void _checkOpen(int generation) {
    if (_closed || generation != _generation) throw const _OpenCancelled();
    if (_openFailed) throw const _EngineOpenFailed();
  }

  Future<void> _open({bool retry = false, bool playAfter = true}) async {
    final track = current;
    if (track == null || _closed) return;
    if (!retry) {
      _expiryRetryUsed = false;
      _openSequencePlayed = false;
    }
    final previousOwner = _historyOwner;
    final pendingSeek = _pendingSeek;
    _retryAfterOpen = false;
    _openFailed = false;
    _completedTrackId = null;
    final generation = ++_generation;
    _loaded = false;
    error = null;
    errorMessage = null;
    _positionTrackId = null;
    _historyOwner = null;
    position.value = Duration.zero;
    duration.value = track.duration;
    notifyListeners();
    try {
      await engine.pause();
      _checkOpen(generation);
      final saved =
          (pendingSeek?.albumId == albumId &&
                  pendingSeek != null &&
                  sameTrackIdentity(pendingSeek.track, track)
              ? pendingSeek.position
              : null) ??
          _resumeOverride ??
          (albumId == null
              ? await repository.loadPosition(track.id)
              : await history?.loadAlbumPosition(albumId!, track) ??
                    Duration.zero);
      _checkOpen(generation);
      final resume = resumablePosition(saved, track.duration);
      _positionTrackId = track.id;
      _historyOwner = (
        albumId: albumId,
        track: track,
        sessionId:
            (retry || !playAfter) &&
                previousOwner?.albumId == albumId &&
                previousOwner != null &&
                sameTrackIdentity(previousOwner.track, track)
            ? previousOwner.sessionId
            : null,
      );
      position.value = resume;
      final source = await resolver.resolve(track);
      _checkOpen(generation);
      await engine.open(source, initialPosition: resume);
      _checkOpen(generation);
      await engine.setRate(rate);
      _checkOpen(generation);
      _loaded = true;
      if (playAfter) await engine.play();
      _checkOpen(generation);
      if (history == null) await repository.saveLastTrack(track.id);
      _checkOpen(generation);
      _resumeOverride = null;
      _pendingSeek = null;
      if (playAfter && !_openSequencePlayed) {
        _markHeard();
        _openSequencePlayed = true;
        await _recordPlay();
      }
    } on _OpenCancelled {
      return;
    } on _EngineOpenFailed {
      // The stream error already owns the actionable message and retry decision.
    } catch (e) {
      _loaded = false;
      if (!_openFailed) {
        if (current?.kind == SourceKind.bilibili &&
            _expiryShaped('$e') &&
            !_expiryRetryUsed) {
          _expiryRetryUsed = true;
          _retryAfterOpen = true;
        }
        _setException(e, MessageKey.playbackFailed);
      }
      _openFailed = true;
    }
    if (_retryAfterOpen && !_closed) {
      await _open(retry: true, playAfter: playAfter);
    }
    if (!_retryAfterOpen) _heardTarget = null;
  }

  Future<void> toggle() => _transition(() async {
    if (current == null) return;
    if ((!_loaded || !isPlaying) && !await _refreshAlbumQueue()) return;
    if (!_loaded) {
      await _open();
      return;
    }
    if (isPlaying) {
      await engine.pause();
      await persist();
    } else {
      await engine.play();
      if (!_openFailed && !_closed) {
        if (!_openSequencePlayed) {
          _markHeard();
          _openSequencePlayed = true;
        }
        await _recordPlay();
      }
    }
  });

  Future<void> seek(Duration value) => _transition(() => _seek(value));

  Future<void> _seek(Duration value) async {
    if (current == null) return;
    final resumePlaying = isPlaying;
    final bounded = Duration(
      milliseconds: value.inMilliseconds.clamp(
        0,
        duration.value.inMilliseconds > 0
            ? duration.value.inMilliseconds
            : value.inMilliseconds.clamp(0, 1 << 31),
      ),
    );
    position.value = bounded;
    _pendingSeek = (albumId: albumId, track: current!, position: bounded);
    if (!_loaded) {
      await _open(playAfter: false);
      await persist();
      return;
    }
    _retryAfterOpen = false;
    try {
      await engine.seek(bounded);
      if (_closed) return;
      if (!_openFailed) _pendingSeek = null;
    } catch (value) {
      _loaded = false;
      if (!_openFailed) {
        if (current?.kind == SourceKind.bilibili &&
            _expiryShaped('$value') &&
            !_expiryRetryUsed) {
          _expiryRetryUsed = true;
          _retryAfterOpen = true;
        }
        _setException(value, MessageKey.playbackFailed);
      }
      _openFailed = true;
    }
    if (_closed) return;
    await persist();
    if (_retryAfterOpen) {
      await _open(retry: true, playAfter: resumePlaying);
    }
  }

  Future<void> skip(int seconds) =>
      seek(position.value + Duration(seconds: seconds));
  Future<void> next() => _transition(() async {
    await persist();
    if (_closed || !await _refreshAlbumQueue()) return;
    String? nextId;
    if (_heardCursor + 1 < _heard.length) {
      _heardTarget = _heardCursor + 1;
      nextId = _heard[_heardTarget!];
    } else if (_mode == PlaybackMode.shuffle && queue.isNotEmpty) {
      if (_shuffleBag.isEmpty) {
        _shuffleVisited.clear();
        _shuffleBag.addAll(queue.map((track) => track.id));
        _shuffleBag.shuffle(_random);
        if (_shuffleBag.length > 1 && _shuffleBag.last == current?.id) {
          final last = _shuffleBag.length - 1;
          final replacement = _shuffleBag.first;
          _shuffleBag[0] = _shuffleBag[last];
          _shuffleBag[last] = replacement;
        }
      }
      nextId = _shuffleBag.removeLast();
      _shuffleVisited.add(nextId);
    } else if (index + 1 < queue.length) {
      nextId = queue[index + 1].id;
    } else if (_mode == PlaybackMode.listLoop && queue.isNotEmpty) {
      nextId = queue.first.id;
    }
    if (nextId != null) {
      _pendingSeek = null;
      _resumeOverride = null;
      index = queue.indexWhere((track) => track.id == nextId);
      await _open();
    } else {
      await engine.pause();
      await persist();
      _loaded = false;
    }
  });

  Future<void> previous() => _transition(() async {
    if (queue.isEmpty) return;
    if (!await _refreshAlbumQueue()) return;
    if (_loaded && position.value.inSeconds > 3) {
      await _seek(Duration.zero);
    } else {
      await persist();
      if (_closed) return;
      if (_heardCursor >= 0 && _heard[_heardCursor] != current?.id) {
        _heardTarget = _heardCursor;
      } else if (_heardCursor > 0) {
        _heardTarget = _heardCursor - 1;
      } else if (_mode == PlaybackMode.shuffle ||
          (index == 0 && _mode == PlaybackMode.sequential)) {
        await _seek(Duration.zero);
        return;
      }
      index = _heardTarget != null
          ? queue.indexWhere((track) => track.id == _heard[_heardTarget!])
          : (index - 1 + queue.length) % queue.length;
      _pendingSeek = null;
      _resumeOverride = null;
      await _open();
    }
  });

  Future<void> setRate(double value) => _transition(() async {
    await engine.setRate(value);
    if (_closed) return;
    rate = value;
    notifyListeners();
  });

  void sleep(Duration? after) {
    if (_closed) return;
    _sleep?.cancel();
    sleepUntil = after == null ? null : DateTime.now().add(after);
    if (after != null) {
      _sleep = Timer(after, () {
        sleepUntil = null;
        unawaited(_stopForSleep());
        notifyListeners();
      });
    }
    notifyListeners();
  }

  Future<void> _stopForSleep() async {
    try {
      await engine.pause();
    } catch (value) {
      if (_closed) return;
      _setException(value, MessageKey.playbackFailed);
      notifyListeners();
    }
    if (_closed) return;
    try {
      await persist();
    } catch (value) {
      _persistenceError(value);
    }
  }

  Future<void> bookmark({String? label}) async {
    final owner = _positionTrackId;
    if (!_opening && owner != null && owner == current?.id) {
      await repository.addBookmark(
        Bookmark(owner, position.value, label ?? ''),
      );
    }
  }

  Future<void> shutdown() async {
    _closed = true;
    ++_generation;
    _sleep?.cancel();
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await persist();
    await engine.dispose();
  }

  @override
  void dispose() {
    _sleep?.cancel();
    position.dispose();
    duration.dispose();
    historyRevision.dispose();
    super.dispose();
  }
}

class _OpenCancelled implements Exception {
  const _OpenCancelled();
}

class _EngineOpenFailed implements Exception {
  const _EngineOpenFailed();
}
