part of 'player_controller.dart';

extension _PlayerControllerRecoveryOperations on PlayerController {
  MessageKey _engineFailureKey(String message) {
    if (message.toLowerCase().contains('audio device')) {
      return MessageKey.noAudioDevice;
    }
    if (RegExp(
      r'\bHTTP(?:\s+error)?\s+401\b',
      caseSensitive: false,
    ).hasMatch(message)) {
      return MessageKey.loginRequired;
    }
    if (RegExp(
      r'\bHTTP(?:\s+error)?\s+(412|429)\b',
      caseSensitive: false,
    ).hasMatch(message)) {
      return MessageKey.riskControl;
    }
    // Native HTTP errors describe a CDN capability, not account entitlement.
    // A fresh provider resolution still fails terminally on typed restrictions.
    if (current?.kind == SourceKind.bilibili &&
        playbackLocation == PlaybackLocation.streaming &&
        RegExp(
          r'\bHTTP(?:\s+error)?\s+(403|404|410)\b|\b(?:Failed|Unable) to open (?:https?://|file\b|stream\b)|\bCannot open (?:file|stream)\b',
          caseSensitive: false,
        ).hasMatch(message)) {
      return MessageKey.networkFailed;
    }
    final expired = RegExp(
      r'\bexpired\b',
      caseSensitive: false,
    ).hasMatch(message);
    if (RegExp(
          r'\bHTTP(?:\s+error)?\s+403\b',
          caseSensitive: false,
        ).hasMatch(message) &&
        !expired) {
      return MessageKey.restrictedContent;
    }
    if (RegExp(
          r'\bHTTP(?:\s+error)?\s+(404|410)\b',
          caseSensitive: false,
        ).hasMatch(message) &&
        !expired) {
      return MessageKey.itemUnavailable;
    }
    if (RegExp(
      r'\bHTTP(?:\s+error)?\s+(408|500|502|503|504)\b|\bexpired\b|tcp:|connection|timed out|timeout|network is unreachable|broken pipe|reset by peer|host is (?:down|unreachable)',
      caseSensitive: false,
    ).hasMatch(message)) {
      return MessageKey.networkFailed;
    }
    return MessageKey.decodeFailed;
  }

  bool _queueStreamRetry(Object failure) {
    final refreshable = failure is AppFailure
        ? switch (failure.presentation.key) {
            MessageKey.networkFailed || MessageKey.playbackTimedOut => true,
            _ => false,
          }
        : _engineFailureKey('$failure') == MessageKey.networkFailed;
    if (current?.kind != SourceKind.bilibili || !refreshable) return false;
    if (_retryAfterOpen) return true;
    if (_streamRetryAttempts >= 3) return false;
    _streamRetryAttempts++;
    diagnostics?.record(
      DiagnosticEvent(
        DiagnosticOperation.streaming,
        DiagnosticPhase.retry,
        reason: MessageKey.networkFailed,
        attempt: _streamRetryAttempts,
        position: position.value,
        delay: Duration(seconds: 1 << _streamRetryAttempts),
        mediaMode: _mediaMode,
      ),
    );
    _healthyStreamSince = null;
    _retryAfterOpen = true;
    return true;
  }

  void _cancelStreamRetry() {
    _streamRetryTimer?.cancel();
    _streamRetryTimer = null;
    final wait = _streamRetryWait;
    _streamRetryWait = null;
    if (wait != null && !wait.isCompleted) wait.complete(false);
  }

  Future<void> _retryStream({
    required bool playAfter,
    required int pauseGeneration,
  }) async {
    if (_closed || pauseGeneration != _pauseGeneration) return;
    final track = current;
    if (track == null) return;
    _pendingSeek ??= (albumId: albumId, track: track, position: position.value);
    await engine.stop();
    await audioFocus?.deactivate();
    if (_closed || pauseGeneration != _pauseGeneration) return;
    isPlaying = false;
    buffering = false;
    final wait = _streamRetryWait = Completer<bool>();
    // One timer per failed attempt; cancellation drains the owning transition.
    _streamRetryTimer = Timer(
      Duration(seconds: 1 << _streamRetryAttempts),
      () => wait.complete(true),
    );
    final elapsed = await wait.future;
    _cancelStreamRetry();
    if (!elapsed || _closed || pauseGeneration != _pauseGeneration) return;
    await _open(retry: true, playAfter: playAfter, preservePosition: true);
  }

  void _observeStreamProgress(Duration value) {
    if (_streamRetryAttempts == 0) return;
    if (!isPlaying || buffering || value <= position.value) {
      _healthyStreamSince = null;
      return;
    }
    final now = _clock();
    final previous = _lastHealthyProgress;
    if (previous == null ||
        now.difference(previous) > const Duration(seconds: 5)) {
      _healthyStreamSince = null;
    }
    _lastHealthyProgress = now;
    _healthyStreamSince ??= now;
    if (now.difference(_healthyStreamSince!) >= const Duration(seconds: 30)) {
      _streamRetryAttempts = 0;
      _healthyStreamSince = null;
    }
  }
}
