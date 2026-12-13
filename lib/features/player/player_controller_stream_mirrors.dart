part of 'player_controller.dart';

extension _PlayerControllerStreamMirrorOperations on PlayerController {
  Future<PlaybackSource> _selectStreamMirror(
    StreamMirrorCursor mirrors,
    int generation,
    int pauseGeneration,
  ) async {
    _diagnosticStage = DiagnosticStage.probe;
    final cancel = _cancelProbe = Completer<void>();
    try {
      final source = await mirrors.next((uri) async {
        _checkOpen(generation);
        if (pauseGeneration != _pauseGeneration) throw const _OpenCancelled();
        final elapsed = diagnostics == null ? null : (Stopwatch()..start());
        final result = await _streamProbe!(uri, mirrors.headers, cancel.future);
        _checkOpen(generation);
        if (pauseGeneration != _pauseGeneration) throw const _OpenCancelled();
        final status = result.httpStatus;
        final reason = switch (status) {
          401 => MessageKey.loginRequired,
          412 || 429 => MessageKey.riskControl,
          _ => result.available ? null : MessageKey.networkFailed,
        };
        diagnostics?.record(
          DiagnosticEvent(
            DiagnosticOperation.streaming,
            result.available
                ? DiagnosticPhase.cdnProbePassed
                : DiagnosticPhase.cdnProbeFailed,
            reason: reason,
            httpStatus: status,
            position: position.value,
            mediaMode: _mediaMode,
            stage: DiagnosticStage.probe,
            probeFailure: result.failure,
            probeElapsed: elapsed?.elapsed,
          ),
        );
        if (reason == MessageKey.loginRequired ||
            reason == MessageKey.riskControl) {
          throw AppFailure.localized(reason!);
        }
        return result.available;
      });
      if (source == null) {
        throw const AppFailure.localized(MessageKey.networkFailed);
      }
      return source;
    } finally {
      _cancelProbe = null;
      if (!cancel.isCompleted) cancel.complete();
    }
  }
}
