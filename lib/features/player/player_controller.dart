import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../../core/contracts.dart';
import '../../core/history.dart';
import '../../core/models.dart';
import '../../core/mobile_audio.dart';
import '../../core/media.dart';
import '../../core/video_output.dart';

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

  Future<void> setMediaMode(MediaMode value) async {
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
        final resume = _loaded && _lastPlayPauseGeneration == _pauseGeneration;
        await persist();
        if (_closed || request != _mediaModeRequest) return;
        _mediaMode = value;
        _pendingSeek = (albumId: albumId, track: track, position: saved);
        _streamRetryUsed = false;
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
  final Completer<void> _closing = Completer<void>();
  bool _streamRetryUsed = false;
  bool _retryAfterOpen = false;
  bool _openFailed = false;
  // Queue selection can change before an asynchronous open acquires a position.
  String? _positionTrackId;
  String? _completedTrackId;
  bool _refreshableStreamFailure(String message) => RegExp(
    r'\b(403|408|410|500|502|503|504)\b|expired|tcp:|https?:|connection|timed out|timeout|network is unreachable|broken pipe|reset by peer|host is (?:down|unreachable)',
    caseSensitive: false,
  ).hasMatch(message);

  void _engineError(String message) {
    if (_closed) return;
    ++_playbackRevision;
    final pauseGeneration = _pauseGeneration;
    final resumePlaying = _lastPlayPauseGeneration == _pauseGeneration;
    _lastPlayPauseGeneration = -1;
    _loaded = false;
    _openFailed = true;
    if (current?.kind == SourceKind.bilibili &&
        _refreshableStreamFailure(message) &&
        !_streamRetryUsed) {
      _streamRetryUsed = true;
      if (_opening) {
        _retryAfterOpen = true;
      } else {
        unawaited(
          _transition(() async {
            await persist();
            await _open(
              retry: true,
              playAfter: resumePlaying && pauseGeneration == _pauseGeneration,
            );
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
    ++_playbackRevision;
    _transitionPauseGeneration = _pauseGeneration;
    _opening = true;
    final done = _transitionDone = Completer<void>();
    notifyListeners();
    try {
      // Mark the transition on its own zone so work running inside it can tell
      // that awaiting this barrier would deadlock on itself.
      await runZoned(action, zoneValues: {#bplayerTransition: done});
    } finally {
      if (_openFailed && !_closed) {
        try {
          await engine.stop();
          await audioFocus?.deactivate();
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
        if (completed != null &&
            completed == _positionTrackId &&
            _loaded &&
            _transitionPauseGeneration == _pauseGeneration) {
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
      notifyListeners();
    }
  }

  void _checkOpen(int generation) {
    if (_closed || generation != _generation) throw const _OpenCancelled();
    if (_openFailed) throw const _EngineOpenFailed();
  }

  /// Stops waiting for a provider request that closure cannot abort, so a
  /// transition drains on shutdown instead of outliving the workspace. A late
  /// reply is discarded; it can no longer reach the engine.
  Future<PlaybackSource> _untilClosed(Future<PlaybackSource> request) {
    if (_closed) {
      request.ignore();
      return Future.error(const _OpenCancelled());
    }
    final result = Completer<PlaybackSource>();
    request.then(
      (value) {
        if (!result.isCompleted) result.complete(value);
      },
      onError: (Object error, StackTrace trace) {
        if (!result.isCompleted) result.completeError(error, trace);
      },
    );
    _closing.future.then((_) {
      if (!result.isCompleted) result.completeError(const _OpenCancelled());
    });
    return result.future;
  }

  Future<void> _open({
    bool retry = false,
    bool playAfter = true,
    bool preservePosition = false,
  }) async {
    final track = current;
    if (track == null || _closed) return;
    if (!retry) {
      _streamRetryUsed = false;
      _openSequencePlayed = false;
    }
    final previousOwner = _historyOwner;
    final pendingSeek = _pendingSeek;
    _retryAfterOpen = false;
    _openFailed = false;
    _completedTrackId = null;
    final generation = ++_generation;
    final pauseGeneration = _transitionPauseGeneration;
    _lastPlayPauseGeneration = -1;
    _loaded = false;
    error = null;
    errorMessage = null;
    _positionTrackId = null;
    _historyOwner = null;
    position.value = Duration.zero;
    duration.value = track.duration;
    playbackLocation = null;
    notifyListeners();
    try {
      await engine.pause();
      _checkOpen(generation);
      final output = engine;
      if (output is VideoPlaybackEngine) {
        await output.setMediaMode(_mediaMode);
        _checkOpen(generation);
      }
      final saved =
          (pendingSeek?.albumId == albumId &&
                  pendingSeek != null &&
                  sameTrackIdentity(pendingSeek.track, track)
              ? pendingSeek.position
              : null) ??
          _resumeOverride ??
          (_ephemeral
              ? Duration.zero
              : albumId == null
              ? await repository.loadPosition(track.id)
              : await history?.loadAlbumPosition(albumId!, track) ??
                    Duration.zero);
      _checkOpen(generation);
      final resume = preservePosition
          ? saved
          : resumablePosition(saved, track.duration);
      _positionTrackId = track.id;
      _historyOwner = _ephemeral
          ? null
          : (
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
      final provider = resolver;
      final source = await _untilClosed(
        provider is ModePlaybackResolver
            ? provider.resolveForMode(track, _mediaMode)
            : resolver.resolve(track),
      );
      _checkOpen(generation);
      await engine.open(source, initialPosition: resume);
      _checkOpen(generation);
      playbackLocation = switch (Uri.tryParse(source.uri)?.scheme) {
        'http' || 'https' => PlaybackLocation.streaming,
        _ => PlaybackLocation.offline,
      };
      notifyListeners();
      await engine.setRate(rate);
      _checkOpen(generation);
      _loaded = true;
      final played = playAfter && await _playWithFocus(pauseGeneration);
      _checkOpen(generation);
      if (!_ephemeral && history == null) {
        await repository.saveLastTrack(track.id);
      }
      _checkOpen(generation);
      _resumeOverride = null;
      _pendingSeek = null;
      if (played && !_openSequencePlayed) {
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
            _refreshableStreamFailure('$e') &&
            !_streamRetryUsed) {
          _streamRetryUsed = true;
          _retryAfterOpen = true;
        }
        _setException(e, MessageKey.playbackFailed);
      }
      _openFailed = true;
    }
    if (_retryAfterOpen && !_closed) {
      await _open(
        retry: true,
        playAfter: playAfter && pauseGeneration == _pauseGeneration,
        preservePosition: preservePosition,
      );
    }
    if (!_retryAfterOpen) _heardTarget = null;
  }

  Future<bool> _playWithFocus(
    int pauseGeneration, {
    Set<String>? expectedRoute,
  }) async {
    if (_closed || _openFailed || pauseGeneration != _pauseGeneration) {
      return false;
    }
    final bool granted;
    try {
      granted =
          await audioFocus?.activate(expectedRoute: expectedRoute) ?? true;
    } catch (_) {
      _setError(MessageKey.mobileAudioFailed);
      notifyListeners();
      throw const AppFailure.localized(MessageKey.mobileAudioFailed);
    }
    if (_closed || _openFailed || pauseGeneration != _pauseGeneration) {
      await audioFocus?.deactivate();
      return false;
    }
    if (!granted) {
      _setError(MessageKey.mobileAudioFocusDenied);
      notifyListeners();
      throw const AppFailure.localized(MessageKey.mobileAudioFocusDenied);
    }
    if (errorMessage?.key == MessageKey.mobileAudioFocusDenied ||
        errorMessage?.key == MessageKey.mobileAudioFailed) {
      errorMessage = null;
      error = null;
    }
    _lastPlayPauseGeneration = pauseGeneration;
    try {
      await engine.play();
    } catch (_) {
      _lastPlayPauseGeneration = -1;
      await engine.pause();
      await audioFocus?.deactivate();
      rethrow;
    }
    if (_closed || pauseGeneration != _pauseGeneration) {
      await engine.pause();
      return false;
    }
    return true;
  }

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

  Future<void> _seek(Duration value) async {
    if (current == null) return;
    // Native play replies can arrive before the public playing event. Preserve
    // the accepted play intent across our temporary pause, not a lagging event.
    final resumePlaying = _lastPlayPauseGeneration == _pauseGeneration;
    final pauseGeneration = _transitionPauseGeneration;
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
      // The engine's native seek can resume itself. Pause first so every resume
      // passes through focus and cancellation checks, including route loss
      // while libmpv is waiting for a remote seek to become ready.
      await engine.pause();
      await engine.seek(bounded);
      if (_closed) return;
      if (!_openFailed) {
        _pendingSeek = null;
        if (resumePlaying) await _playWithFocus(pauseGeneration);
      }
    } catch (value) {
      _loaded = false;
      if (!_openFailed) {
        if (current?.kind == SourceKind.bilibili &&
            _refreshableStreamFailure('$value') &&
            !_streamRetryUsed) {
          _streamRetryUsed = true;
          _retryAfterOpen = true;
        }
        _setException(value, MessageKey.playbackFailed);
      }
      _openFailed = true;
    }
    if (_closed) return;
    await persist();
    if (_retryAfterOpen) {
      await _open(
        retry: true,
        playAfter: resumePlaying && pauseGeneration == _pauseGeneration,
      );
    }
  }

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

  Future<void> shutdown() => _shutdownOperation ??= _shutdown();

  Future<void>? _shutdownOperation;

  Future<void> _shutdown() async {
    _closed = true;
    ++_playbackRevision;
    ++_pauseGeneration;
    ++_generation;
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
    _sleep?.cancel();
    position.dispose();
    duration.dispose();
    historyRevision.dispose();
    _videoFullscreen.dispose();
    super.dispose();
  }
}

class _OpenCancelled implements Exception {
  const _OpenCancelled();
}

class _EngineOpenFailed implements Exception {
  const _EngineOpenFailed();
}
