import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../core/contracts.dart';
import '../../core/diagnostics.dart';
import '../../core/network_failure.dart';
import '../../core/history.dart';
import '../../core/models.dart';
import '../../core/mobile_audio.dart';
import '../../core/media.dart';
import '../../core/video_output.dart';
import 'stream_mirror_cursor.dart';

part 'player_controller_opening.dart';
part 'player_controller_queue.dart';
part 'player_controller_recovery.dart';
part 'player_controller_session.dart';
part 'player_controller_stream_mirrors.dart';

enum PlaybackLocation { offline, streaming }

class PlayerController extends ChangeNotifier implements MobileMediaPlayer {
  PlayerController(
    this.engine,
    this.resolver,
    this.repository, {
    HistoryRepository? history,
    Random? random,
    DateTime Function()? clock,
    this.audioFocus,
    this.videoOutput,
    this.diagnostics,
    StreamProbe? streamProbe,
  }) : history =
           history ??
           (repository is HistoryRepository
               ? repository as HistoryRepository
               : null),
       _streamProbe = streamProbe,
       _random = random ?? Random(),
       _clock = clock ?? DateTime.now {
    _subscriptions.addAll([
      engine.positions.listen(_position),
      engine.durations.listen((v) {
        if (!_closed && !_openFailed && v > Duration.zero) duration.value = v;
      }),
      engine.playing.listen((v) {
        if (_closed) return;
        if (!v) _healthyStreamSince = null;
        isPlaying = v && _loaded && !_openFailed;
        notifyListeners();
      }),
      engine.buffering.listen((value) {
        if (buffering == value || _closed) return;
        if (value) _healthyStreamSince = null;
        buffering = value;
        notifyListeners();
      }),
      engine.completed.listen((v) {
        if (!v || !_loaded || _closed) return;
        if (_lastPlayPauseGeneration != _pauseGeneration) return;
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
  final DiagnosticSink? diagnostics;
  final PlaybackAudioFocus? audioFocus;
  final VideoOutput? videoOutput;
  final _videoFullscreen = ValueNotifier(false);
  ValueListenable<bool> get videoFullscreen => _videoFullscreen;
  void markVideoFullscreen(bool value) {
    if (!_closed) _videoFullscreen.value = value;
  }

  MediaMode _mediaMode = MediaMode.audio;
  MediaMode get mediaMode => _mediaMode;
  double volume = 1;
  double _unmutedVolume = 1;
  int _mediaModeRequest = 0;
  MediaMode? _requestedMediaMode;
  bool get supportsVideo =>
      engine is VideoPlaybackEngine && resolver is ModePlaybackResolver;

  Future<void> toggleMedium(MediaMode value) =>
      value == mediaMode ? toggle() : setMediaMode(value, autoplay: true);

  Future<void> setMediaMode(MediaMode value, {bool autoplay = false}) async {
    if (value == _mediaMode && _requestedMediaMode == null) return;
    final request = ++_mediaModeRequest;
    _requestedMediaMode = value;
    try {
      while (_transitionDone != null) {
        await _transitionDone!.future;
      }
      if (_closed || request != _mediaModeRequest || value == _mediaMode) {
        return;
      }
      if (value == MediaMode.video && !supportsVideo) {
        throw const AppFailure.localized(MessageKey.videoUnavailable);
      }
      await _transition(() async {
        final track = current;
        if (track == null) return;
        final saved = position.value;
        final resume =
            autoplay ||
            (_loaded && _lastPlayPauseGeneration == _pauseGeneration);
        await persist();
        if (_closed || request != _mediaModeRequest) return;
        _mediaMode = value;
        _pendingSeek = (albumId: albumId, track: track, position: saved);
        _streamRetryAttempts = 0;
        await _open(retry: true, playAfter: resume, preservePosition: true);
      });
    } finally {
      if (request == _mediaModeRequest) _requestedMediaMode = null;
    }
  }

  Future<void> setVolume(double value) async {
    if (_closed || !value.isFinite) return;
    final output = engine;
    if (output is! VideoPlaybackEngine) return;
    final bounded = value.clamp(0.0, 1.0);
    await output.setVolume(bounded);
    if (_closed) return;
    volume = bounded;
    if (bounded > 0) _unmutedVolume = bounded;
    notifyListeners();
  }

  Future<void> toggleMute() => setVolume(volume == 0 ? _unmutedVolume : 0);

  int _playbackRevision = 0;
  @override
  int get playbackRevision => _playbackRevision;
  int _pauseGeneration = 0;
  int _transitionPauseGeneration = 0;
  int _lastPlayPauseGeneration = -1;
  final PlaybackResolver resolver;
  final LibraryRepository repository;
  final HistoryRepository? history;
  final Random _random;
  final DateTime Function() _clock;
  final historyRevision = ValueNotifier(0);
  Album? _album;
  @override
  Album? get album => _album;
  String? get albumId => _album?.id;
  bool _retainingAlbumSnapshot = false;
  bool get retainingAlbumSnapshot => _retainingAlbumSnapshot;

  /// A committed source refresh must not replace the active listening session.
  /// Explicit replay selects fresh data; explicit deletion still stops playback.
  void retainAlbumSnapshot(String id) {
    if (_closed || _album?.id != id || _retainingAlbumSnapshot) return;
    _album = _album!.copyWith(tracks: queue);
    _retainingAlbumSnapshot = true;
    notifyListeners();
  }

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
  bool _ephemeral = false;
  bool get previewing => _ephemeral;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  @override
  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);
  @override
  final ValueNotifier<Duration> duration = ValueNotifier(Duration.zero);
  List<Track> queue = [];
  int index = 0;
  @override
  Track? get current => queue.isEmpty ? null : queue[index];
  @override
  bool isPlaying = false;
  @override
  bool buffering = false;
  bool _opening = false;
  Completer<void>? _transitionDone;
  Future<void>? _albumActionDone;
  PlaybackLocation? playbackLocation;
  @override
  bool get isStreaming => playbackLocation == PlaybackLocation.streaming;
  @override
  bool get loading => _opening;
  @override
  double rate = 1;
  String? error;
  @override
  AppMessage? errorMessage;
  void _notify() => notifyListeners();

  void _setError(MessageKey key) {
    errorMessage = AppMessage(key);
    error = errorMessage!.message;
  }

  void _setException(
    Object value,
    MessageKey fallback, {
    DiagnosticStage? stage,
  }) {
    errorMessage = value is AppFailure
        ? value.presentation
        : AppMessage(fallback);
    error = value is AppFailure ? value.message : errorMessage!.message;
    diagnostics?.record(
      DiagnosticEvent(
        DiagnosticOperation.streaming,
        DiagnosticPhase.failure,
        reason: errorMessage!.key,
        httpStatus: value is NetworkFailure ? value.httpStatus : null,
        providerCode: value is NetworkFailure ? value.providerCode : null,
        position: position.value,
        mediaMode: _mediaMode,
        stage: stage,
      ),
    );
  }

  Timer? _sleep;
  DateTime? sleepUntil;
  int _lastSavedSecond = -1;
  int _generation = 0;
  bool _closed = false;
  final Completer<void> _closing = Completer<void>();
  int _streamRetryAttempts = 0;
  Timer? _streamRetryTimer;
  Completer<bool>? _streamRetryWait;
  DateTime? _healthyStreamSince;
  DateTime? _lastHealthyProgress;
  bool _retryAfterOpen = false;
  final StreamProbe? _streamProbe;
  StreamMirrorCursor? _streamMirrors;
  Completer<void>? _cancelProbe;
  bool _retryMirror = false;
  bool _awaitingRetryProgress = false;
  Duration? _previousRetryProgress;
  ({String uri, String? audio})? _diagnosticSource;
  DiagnosticStage _diagnosticStage = DiagnosticStage.playback;
  bool _openFailed = false;
  // Queue selection can change before an asynchronous open acquires a position.
  String? _positionTrackId;
  String? _completedTrackId;

  Future<void> persist() async {
    if (_ephemeral) return;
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
        await audioFocus?.deactivate();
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

  Future<void> startPreview(
    Track track, {
    MediaMode mode = MediaMode.audio,
  }) async {
    if (mode == MediaMode.video && !supportsVideo) {
      throw const AppFailure.localized(MessageKey.videoUnavailable);
    }
    await _transition(() async {
      await persist();
      if (_closed) return;
      _selectQueue([track], 0, ephemeral: true, mediaMode: mode);
      await _open();
    });
  }

  Future<void> startAlbum(Album album, {int at = 0, PlaybackMode? mode}) async {
    if (album.tracks.isEmpty) {
      throw const AppFailure.localized(MessageKey.albumEmpty);
    }
    RangeError.checkValidIndex(at, album.tracks, 'at');
    final selected = album.tracks[at];
    await _queueAlbumAction(() async {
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
      final fresh = _album == null
          ? null
          : _retainingAlbumSnapshot
          ? _album
          : await _existingAlbum(_album!, allowRetainedSnapshot: true);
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

  Future<void> resumeAlbum(Album album) => _queueAlbumAction(() async {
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

  Future<void> setMode(PlaybackMode value) =>
      _setAlbumMode(albumId, value, refreshHistory: true);

  Future<void> setAlbumMode(String albumId, PlaybackMode value) =>
      _setAlbumMode(albumId, value);

  Future<void> toggle() {
    if (_opening || _closed) return Future.value();
    return isPlaying ? pause() : play();
  }

  @override
  Future<void> play({int? expectedRevision, Set<String>? expectedRoute}) {
    if (expectedRevision != null && expectedRevision != playbackRevision) {
      return Future.value();
    }
    if (expectedRevision != null && !_loaded) return Future.value();
    return _transition(() async {
      if (current == null) return;
      final pauseGeneration = _pauseGeneration;
      if ((!_loaded || !isPlaying) && !await _refreshAlbumQueue()) return;
      if (!_loaded) {
        await _open();
        return;
      }
      if (!isPlaying) {
        final played = await _playWithFocus(
          pauseGeneration,
          expectedRoute: expectedRoute,
        );
        if (played && !_openFailed && !_closed) {
          if (!_openSequencePlayed) {
            _markHeard();
            _openSequencePlayed = true;
          }
          await _recordPlay();
        }
      }
    });
  }

  @override
  Future<void> pause({bool releaseFocus = true}) async {
    if (_closed) return;
    final revision = ++_playbackRevision;
    ++_pauseGeneration;
    _cancelStreamRetry();
    _healthyStreamSince = null;
    // Cancel pending play before waiting for a load/seek or focus acquisition.
    await engine.pause();
    while (_transitionDone != null) {
      await _transitionDone!.future;
    }
    if (_closed || revision != _playbackRevision) return;
    await engine.pause();
    isPlaying = false;
    if (releaseFocus) await audioFocus?.deactivate();
    await persist();
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    final pending = pause();
    final revision = playbackRevision;
    await pending;
    if (_closed || revision != playbackRevision) return;
    await engine.stop();
    _loaded = false;
    notifyListeners();
  }

  @override
  void reportMobileAudioFailure() {
    if (_closed) return;
    ++_playbackRevision;
    ++_pauseGeneration;
    _cancelStreamRetry();
    _loaded = false;
    _openFailed = true;
    _setError(MessageKey.mobileAudioFailed);
    notifyListeners();
    if (!_opening) {
      unawaited(_transition(persist).catchError(_playbackError));
    }
  }

  @override
  Future<void> seek(Duration value) => _transition(() => _seek(value));

  @override
  Future<void> skip(int seconds) =>
      seek(position.value + Duration(seconds: seconds));
  @override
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
      await audioFocus?.deactivate();
      await persist();
      _loaded = false;
    }
  });

  @override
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

  @override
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
      await pause();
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

  Future<List<Bookmark>> bookmarks(String trackId) =>
      repository.bookmarks(trackId);

  Future<void> deleteBookmark(Bookmark bookmark) =>
      repository.deleteBookmark(bookmark);

  Future<void> shutdown() => _shutdownOperation ??= _shutdown();

  Future<void>? _shutdownOperation;

  Future<void> _shutdown() async {
    _closed = true;
    ++_playbackRevision;
    ++_pauseGeneration;
    ++_generation;
    _cancelStreamRetry();
    _sleep?.cancel();
    if (!_closing.isCompleted) _closing.complete();
    try {
      // Cancel the native operation the engine is executing so an in-flight
      // open or seek observes the closed generation and completes its barrier
      // instead of racing engine disposal.
      await engine.stop();
    } catch (value) {
      // A broken engine can refuse to stop. Record that failure and continue:
      // teardown must still drain and release every resource.
      _setException(value, MessageKey.playbackFailed);
    }
    try {
      await _drainTransition();
    } finally {
      try {
        for (final s in _subscriptions) {
          await s.cancel();
        }
      } finally {
        try {
          await engine.dispose();
          await persist();
        } finally {
          await audioFocus?.deactivate();
        }
      }
    }
  }

  /// Waits for the active transition to finish. Closure already invalidated
  /// every generation, so no further transition can start and the wait is
  /// bounded by the running transition's completion or cancellation.
  Future<void> _drainTransition() async {
    final self = Zone.current[#bplayerTransition];
    var pending = _transitionDone;
    while (pending != null && !identical(pending, self)) {
      await pending.future;
      final next = _transitionDone;
      if (identical(next, pending)) break;
      pending = next;
    }
  }

  @override
  void dispose() {
    _cancelStreamRetry();
    _sleep?.cancel();
    position.dispose();
    duration.dispose();
    historyRevision.dispose();
    _videoFullscreen.dispose();
    super.dispose();
  }
}
