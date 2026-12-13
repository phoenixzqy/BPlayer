part of 'player_controller.dart';

extension _PlayerControllerSessionOperations on PlayerController {
  void _engineError(String message) {
    if (_closed || _openFailed) return;
    ++_playbackRevision;
    final pauseGeneration = _pauseGeneration;
    final resumePlaying = _lastPlayPauseGeneration == _pauseGeneration;
    _lastPlayPauseGeneration = -1;
    _loaded = false;
    _openFailed = true;
    _awaitingRetryProgress = false;
    _setError(_engineFailureKey(message));
    final status = RegExp(
      r'\bHTTP(?:\s+error)?\s+([1-5][0-9]{2})\b',
      caseSensitive: false,
    ).firstMatch(message);
    diagnostics?.record(
      DiagnosticEvent(
        DiagnosticOperation.streaming,
        DiagnosticPhase.failure,
        reason: errorMessage!.key,
        httpStatus: status == null ? null : int.tryParse(status[1]!),
        position: position.value,
        mediaMode: _mediaMode,
        stage: _diagnosticStage,
      ),
    );
    if (_queueStreamRetry(message)) {
      if (!_opening) {
        unawaited(
          _transition(() async {
            await persist();
            await _retryStream(
              playAfter: resumePlaying && pauseGeneration == _pauseGeneration,
              pauseGeneration: pauseGeneration,
            );
          }).catchError(_playbackError),
        );
      }
      return;
    }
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
    _observeStreamProgress(value);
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
      _diagnosticStage = DiagnosticStage.playback;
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
