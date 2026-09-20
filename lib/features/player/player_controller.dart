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
        if (v && !_opening) unawaited(next());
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
  bool _expiryShaped(String message) =>
      RegExp(r'\b(403|410)\b|expired', caseSensitive: false).hasMatch(message);

  void _engineError(String message) {
    if (_closed) return;
    if (current?.kind == SourceKind.bilibili &&
        _expiryShaped(message) &&
        !_expiryRetryUsed) {
      _expiryRetryUsed = true;
      if (_opening) {
        _retryAfterOpen = true;
      } else {
        unawaited(_open(retry: true));
      }
      return;
    }
    _loaded = false;
    error = message.toLowerCase().contains('audio device')
        ? 'No audio output device is available. Connect speakers or enable '
              'audio in your remote desktop session, then try again.'
        : 'Audio could not be decoded or the stream is unavailable. Try this chapter again.';
    notifyListeners();
  }

  void _position(Duration value) {
    if (_opening) return;
    if ((value.inMilliseconds - position.value.inMilliseconds).abs() >= 250) {
      position.value = value;
    }
    if (current != null && value.inSeconds ~/ 5 != _lastSavedSecond) {
      _lastSavedSecond = value.inSeconds ~/ 5;
      unawaited(
        persist().catchError((Object _) {
          error = 'Listening progress could not be saved.';
          notifyListeners();
        }),
      );
    }
  }

  Future<void> persist() async {
    final track = current;
    if (track != null) await repository.savePosition(track.id, position.value);
  }

  Future<void> restore(List<Album> albums) async {
    final id = await repository.loadLastTrack();
    for (final album in albums) {
      final found = album.tracks.indexWhere((t) => t.id == id);
      if (found >= 0) {
        queue = album.tracks;
        index = found;
        position.value = await repository.loadPosition(id!);
        duration.value = current!.duration;
        notifyListeners();
        return;
      }
    }
  }

  bool _loaded = false;
  Future<void> start(List<Track> tracks, int at) async {
    if (_opening || tracks.isEmpty) return;
    await persist();
    queue = List.unmodifiable(tracks);
    index = at;
    await _open();
  }

  Future<void> _open({bool retry = false}) async {
    final track = current;
    if (track == null || _closed) return;
    if (!retry) _expiryRetryUsed = false;
    _retryAfterOpen = false;
    final generation = ++_generation;
    _opening = true;
    _loaded = false;
    error = null;
    duration.value = track.duration;
    notifyListeners();
    try {
      await engine.pause();
      final source = await resolver.resolve(track);
      if (generation != _generation) return;
      await engine.open(source);
      if (generation != _generation) return;
      final saved = await repository.loadPosition(track.id);
      final resume =
          track.duration > Duration.zero &&
              saved >= track.duration - const Duration(seconds: 1)
          ? Duration.zero
          : saved;
      await engine.seek(resume);
      position.value = resume;
      await engine.setRate(rate);
      await repository.saveLastTrack(track.id);
      _loaded = true;
      await engine.play();
    } catch (e) {
      if (current?.kind == SourceKind.bilibili &&
          _expiryShaped('$e') &&
          !_expiryRetryUsed) {
        _expiryRetryUsed = true;
        _retryAfterOpen = true;
      }
      error = e is AppFailure
          ? e.message
          : 'Unable to play this chapter. Check the source or your connection.';
    } finally {
      _opening = false;
      _lastSavedSecond = -1;
      if (!_closed) notifyListeners();
    }
    if (_retryAfterOpen && !_closed) await _open(retry: true);
  }

  Future<void> toggle() async {
    if (_opening || current == null) return;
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
  }

  Future<void> seek(Duration value) async {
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
    position.value = bounded;
    await persist();
  }

  Future<void> skip(int seconds) =>
      seek(position.value + Duration(seconds: seconds));
  Future<void> next() async {
    if (_opening) return;
    if (index + 1 < queue.length) {
      await persist();
      index++;
      await _open();
    } else {
      await engine.pause();
      await persist();
    }
  }

  Future<void> previous() async {
    if (_opening) return;
    if (position.value.inSeconds > 3 || index == 0) {
      await seek(Duration.zero);
    } else {
      await persist();
      index--;
      await _open();
    }
  }

  Future<void> setRate(double value) async {
    await engine.setRate(value);
    rate = value;
    notifyListeners();
  }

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
    if (current != null) {
      await repository.addBookmark(
        Bookmark(
          current!.id,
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
