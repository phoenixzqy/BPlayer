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
    _retryMirror = _streamMirrors?.hasRemaining ?? false;
    if (_retryMirror) return _retryAfterOpen = true;
    if (_streamRetryAttempts >= 3) {
      _recordStreamRetry(DiagnosticPhase.retryExhausted);
      return false;
    }
    _streamRetryAttempts++;
    _recordStreamRetry(
      DiagnosticPhase.retry,
      reason: MessageKey.networkFailed,
      delay: Duration(seconds: 1 << _streamRetryAttempts),
    );
    _healthyStreamSince = null;
    _retryAfterOpen = true;
    return true;
  }

  void _recordStreamRetry(
    DiagnosticPhase phase, {
    MessageKey? reason,
    Duration? delay,
    bool? sourceChanged,
    bool? cdnHostChanged,
  }) {
    diagnostics?.record(
      DiagnosticEvent(
        DiagnosticOperation.streaming,
        phase,
        attempt: _streamRetryAttempts == 0 ? null : _streamRetryAttempts,
        reason: reason,
        delay: delay,
        position: position.value,
        mediaMode: _mediaMode,
        stage: _diagnosticStage,
        sourceChanged: sourceChanged,
        cdnHostChanged: cdnHostChanged,
      ),
    );
  }

  void _recordResolvedStream(PlaybackSource source, {required bool retry}) {
    if (diagnostics == null) return;
    final previous = _diagnosticSource;
    final next = (uri: source.uri, audio: source.externalAudioUri);
    _diagnosticSource = isStreaming ? next : null;
    if (!retry) return;
    _recordStreamRetry(
      DiagnosticPhase.retryOpening,
      sourceChanged: previous == null || !isStreaming ? null : previous != next,
      cdnHostChanged: previous == null || !isStreaming
          ? null
          : _sourceHost(previous.uri) != _sourceHost(next.uri) ||
                _sourceHost(previous.audio) != _sourceHost(next.audio),
    );
  }

  String? _sourceHost(String? uri) =>
      uri == null ? null : Uri.tryParse(uri)?.host;

  void _cancelStreamRetry() {
    final probe = _cancelProbe;
    if (probe != null && !probe.isCompleted) probe.complete();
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
    if (_closed || pauseGeneration != _pauseGeneration) {
      _recordStreamRetry(DiagnosticPhase.retryCancelled);
      return;
    }
    final track = current;
    if (track == null) return;
    _pendingSeek ??= (albumId: albumId, track: track, position: position.value);
    await engine.stop();
    await audioFocus?.deactivate();
    if (_closed || pauseGeneration != _pauseGeneration) {
      _recordStreamRetry(DiagnosticPhase.retryCancelled);
      return;
    }
    isPlaying = false;
    buffering = false;
    if (_retryMirror) {
      await _open(
        retry: true,
        mirror: true,
        playAfter: playAfter,
        preservePosition: true,
      );
      return;
    }
    final wait = _streamRetryWait = Completer<bool>();
    // One timer per failed attempt; cancellation drains the owning transition.
    _streamRetryTimer = Timer(
      Duration(seconds: 1 << _streamRetryAttempts),
      () => wait.complete(true),
    );
    final elapsed = await wait.future;
    _cancelStreamRetry();
    if (!elapsed || _closed || pauseGeneration != _pauseGeneration) {
      _recordStreamRetry(DiagnosticPhase.retryCancelled);
      return;
    }
    await _open(retry: true, playAfter: playAfter, preservePosition: true);
  }

  void _observeStreamProgress(Duration value) {
    if (_streamRetryAttempts == 0 && !_awaitingRetryProgress) return;
    if (!isPlaying || buffering || value <= position.value) {
      _healthyStreamSince = null;
      _previousRetryProgress = null;
      return;
    }
    if (_awaitingRetryProgress) {
      final previous = _previousRetryProgress;
      _previousRetryProgress = value;
      if (previous != null && value > previous) {
        _awaitingRetryProgress = false;
        _recordStreamRetry(DiagnosticPhase.recovered);
      }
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
