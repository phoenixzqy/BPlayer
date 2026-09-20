import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../core/contracts.dart';
import '../../core/models.dart';

class PlayerController extends ChangeNotifier {
  PlayerController(this.engine, this.resolver, this.repository) {
    _subscriptions.addAll([
      engine.positions.listen(_position),
      engine.durations.listen((v) {
        duration.value = v;
      }),
      engine.playing.listen((v) {
        isPlaying = v;
        notifyListeners();
      }),
      engine.completed.listen((v) {
        if (!v || !_loaded || _closed) return;
        if (_opening) {
          _completedTrackId = _positionTrackId;
        } else {
          unawaited(next());
        }
      }),
      engine.errors.listen(_engineError),
    ]);
  }
  final AudioEngine engine;
  final PlaybackResolver resolver;
  final LibraryRepository repository;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final position = ValueNotifier(Duration.zero);
  final duration = ValueNotifier(Duration.zero);
  List<Track> queue = [];
  int index = 0;
  Track? get current => queue.isEmpty ? null : queue[index];
  bool isPlaying = false;
  bool _opening = false;
  bool get loading => _opening;
  double rate = 1;
  String? error;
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
            await _open(retry: true);
          }).catchError(_persistenceError),
        );
      }
      return;
    }
    error = message.toLowerCase().contains('audio device')
        ? 'No audio output device is available. Connect speakers or enable '
              'audio in your remote desktop session, then try again.'
        : 'Audio could not be decoded or the stream is unavailable. Try this chapter again.';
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
    if (owner != null) await repository.savePosition(owner, saved);
  }

  void _persistenceError(Object _) {
    if (_closed) return;
    error = 'Listening progress could not be saved.';
    notifyListeners();
  }

  Future<void> _transition(Future<void> Function() action) async {
    if (_opening || _closed) return;
    _opening = true;
    notifyListeners();
    try {
      await action();
    } finally {
      _opening = false;
      _lastSavedSecond = -1;
      final completed = _completedTrackId;
      _completedTrackId = null;
      if (!_closed) {
        notifyListeners();
        if (completed != null && completed == _positionTrackId && _loaded) {
          unawaited(next());
        }
      }
    }
  }

  Future<void> restore(List<Album> albums) => _transition(() async {
    final id = await repository.loadLastTrack();
    if (_closed) return;
    for (final album in albums) {
      final found = album.tracks.indexWhere((t) => t.id == id);
      if (found >= 0) {
        final saved = await repository.loadPosition(id!);
        if (_closed) return;
        queue = album.tracks;
        index = found;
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
      queue = List.unmodifiable(tracks);
      index = at;
      await _open();
    });
  }

  void _checkOpen(int generation) {
    if (_closed || generation != _generation) throw const _OpenCancelled();
    if (_openFailed) throw const _EngineOpenFailed();
  }

  Future<void> _open({bool retry = false}) async {
    final track = current;
    if (track == null || _closed) return;
    if (!retry) _expiryRetryUsed = false;
    _retryAfterOpen = false;
    _openFailed = false;
    _completedTrackId = null;
    final generation = ++_generation;
    _loaded = false;
    error = null;
    _positionTrackId = null;
    position.value = Duration.zero;
    duration.value = track.duration;
    notifyListeners();
    try {
      await engine.pause();
      _checkOpen(generation);
      final saved = await repository.loadPosition(track.id);
      _checkOpen(generation);
      final resume =
          track.duration > Duration.zero &&
              saved >= track.duration - const Duration(seconds: 1)
          ? Duration.zero
          : saved;
      _positionTrackId = track.id;
      position.value = resume;
      final source = await resolver.resolve(track);
      _checkOpen(generation);
      await engine.open(source);
      _checkOpen(generation);
      await engine.seek(resume);
      _checkOpen(generation);
      await engine.setRate(rate);
      _checkOpen(generation);
      await repository.saveLastTrack(track.id);
      _checkOpen(generation);
      _loaded = true;
      await engine.play();
      _checkOpen(generation);
    } on _OpenCancelled {
      return;
    } on _EngineOpenFailed {
      // The stream error already owns the actionable message and retry decision.
    } catch (e) {
      _loaded = false;
      if (current?.kind == SourceKind.bilibili &&
          _expiryShaped('$e') &&
          !_expiryRetryUsed) {
        _expiryRetryUsed = true;
        _retryAfterOpen = true;
      }
      error = e is AppFailure
          ? e.message
          : 'Unable to play this chapter. Check the source or your connection.';
    }
    if (_retryAfterOpen && !_closed) await _open(retry: true);
  }

  Future<void> toggle() => _transition(() async {
    if (current == null) return;
    if (!_loaded) {
      await _open();
      return;
    }
    if (isPlaying) {
      await engine.pause();
      await persist();
    } else {
      await engine.play();
    }
  });

  Future<void> seek(Duration value) => _transition(() => _seek(value));

  Future<void> _seek(Duration value) async {
    if (!_loaded) return;
    final bounded = Duration(
      milliseconds: value.inMilliseconds.clamp(
        0,
        duration.value.inMilliseconds > 0
            ? duration.value.inMilliseconds
            : value.inMilliseconds.clamp(0, 1 << 31),
      ),
    );
    await engine.seek(bounded);
    if (_closed) return;
    position.value = bounded;
    await persist();
  }

  Future<void> skip(int seconds) =>
      seek(position.value + Duration(seconds: seconds));
  Future<void> next() => _transition(() async {
    if (index + 1 < queue.length) {
      await persist();
      if (_closed) return;
      index++;
      await _open();
    } else {
      await engine.pause();
      await persist();
    }
  });

  Future<void> previous() => _transition(() async {
    if (position.value.inSeconds > 3 || index == 0) {
      await _seek(Duration.zero);
    } else {
      await persist();
      if (_closed) return;
      index--;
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
    _sleep?.cancel();
    sleepUntil = after == null ? null : DateTime.now().add(after);
    if (after != null) {
      _sleep = Timer(after, () {
        sleepUntil = null;
        unawaited(engine.pause());
        unawaited(persist());
        notifyListeners();
      });
    }
    notifyListeners();
  }

  Future<void> bookmark() async {
    final owner = _positionTrackId;
    if (!_opening && owner != null && owner == current?.id) {
      await repository.addBookmark(
        Bookmark(
          owner,
          position.value,
          'Bookmark at ${position.value.inSeconds}s',
        ),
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
    super.dispose();
  }
}

class _OpenCancelled implements Exception {
  const _OpenCancelled();
}

class _EngineOpenFailed implements Exception {
  const _EngineOpenFailed();
}
