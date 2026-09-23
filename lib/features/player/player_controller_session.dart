part of 'player_controller.dart';

extension _PlayerControllerSessionOperations on PlayerController {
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
    _notify();
    if (!_opening) {
      unawaited(_transition(persist).catchError(_playbackError));
    }
  }

  void _playbackError(Object value) {
    if (_closed) return;
    _setException(value, MessageKey.playbackFailed);
    _notify();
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

  void _persistenceError(Object _) {
    if (_closed) return;
    _setError(MessageKey.progressSaveFailed);
    _notify();
  }

  void _navigationError(Object value) {
    if (_closed) return;
    _setException(value, MessageKey.nextChapterFailed);
    _notify();
  }

  Future<void> _transition(Future<void> Function() action) async {
    if (_opening || _closed) return;
    ++_playbackRevision;
    _transitionPauseGeneration = _pauseGeneration;
    _opening = true;
    final done = _transitionDone = Completer<void>();
    _notify();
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
        _notify();
        if (completed != null &&
            completed == _positionTrackId &&
            _loaded &&
            _transitionPauseGeneration == _pauseGeneration) {
          unawaited(next().catchError(_navigationError));
        }
      }
    }
  }
}
