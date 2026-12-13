part of 'player_controller.dart';

class _OpenCancelled implements Exception {
  const _OpenCancelled();
}

class _EngineOpenFailed implements Exception {
  const _EngineOpenFailed();
}

extension _PlayerControllerOpeningOperations on PlayerController {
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
    bool mirror = false,
    bool playAfter = true,
    bool preservePosition = false,
  }) async {
    final track = current;
    if (track == null || _closed) return;
    if (!retry) {
      _streamRetryAttempts = 0;
      _openSequencePlayed = false;
      _diagnosticSource = null;
    }
    final recovering = retry && !mirror && _streamRetryAttempts > 0;
    _awaitingRetryProgress = false;
    _previousRetryProgress = null;
    _diagnosticStage = DiagnosticStage.open;
    final previousOwner = _historyOwner;
    final pendingSeek = _pendingSeek;
    _healthyStreamSince = null;
    _retryAfterOpen = false;
    _retryMirror = false;
    if (!mirror) _streamMirrors = null;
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
    _notify();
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
      PlaybackSource? source;
      if (!mirror) {
        _diagnosticStage = DiagnosticStage.resolve;
        if (recovering) _recordStreamRetry(DiagnosticPhase.retryResolving);
        final provider = resolver;
        source = await _untilClosed(
          provider is ModePlaybackResolver
              ? provider.resolveForMode(track, _mediaMode)
              : resolver.resolve(track),
        );
        _checkOpen(generation);
        if (_streamProbe != null && source.streamMirrors != null) {
          _streamMirrors = StreamMirrorCursor(source);
        }
      }
      final mirrors = _streamMirrors;
      if (mirrors != null) {
        source = await _selectStreamMirror(
          mirrors,
          generation,
          pauseGeneration,
        );
      }
      _checkOpen(generation);
      final selected = source!;
      playbackLocation = switch (Uri.tryParse(selected.uri)?.scheme) {
        'http' || 'https' => PlaybackLocation.streaming,
        _ => PlaybackLocation.offline,
      };
      _diagnosticStage = DiagnosticStage.open;
      if (mirror) _recordStreamRetry(DiagnosticPhase.cdnFailover);
      _recordResolvedStream(selected, retry: recovering);
      await engine.open(selected, initialPosition: resume);
      _checkOpen(generation);
      if (recovering) _recordStreamRetry(DiagnosticPhase.retryOpened);
      _notify();
      await engine.setRate(rate);
      _checkOpen(generation);
      _loaded = true;
      final played = playAfter && await _playWithFocus(pauseGeneration);
      _checkOpen(generation);
      _awaitingRetryProgress = (recovering || mirror) && played;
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
        _setException(e, MessageKey.playbackFailed, stage: _diagnosticStage);
        _queueStreamRetry(e);
      }
      _openFailed = true;
    }
    if (_retryAfterOpen && !_closed) {
      await _retryStream(
        playAfter: playAfter && pauseGeneration == _pauseGeneration,
        pauseGeneration: pauseGeneration,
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
      _notify();
      throw const AppFailure.localized(MessageKey.mobileAudioFailed);
    }
    if (_closed || _openFailed || pauseGeneration != _pauseGeneration) {
      await audioFocus?.deactivate();
      return false;
    }
    if (!granted) {
      _setError(MessageKey.mobileAudioFocusDenied);
      _notify();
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

  Future<void> _seek(Duration value) async {
    if (current == null) return;
    _healthyStreamSince = null;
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
    _diagnosticStage = DiagnosticStage.seek;
    _previousRetryProgress = null;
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
        _setException(
          value,
          MessageKey.playbackFailed,
          stage: _diagnosticStage,
        );
        _queueStreamRetry(value);
      }
      _openFailed = true;
    }
    if (_closed) return;
    await persist();
    if (_retryAfterOpen) {
      await _retryStream(
        playAfter: resumePlaying && pauseGeneration == _pauseGeneration,
        pauseGeneration: pauseGeneration,
      );
    }
  }
}
