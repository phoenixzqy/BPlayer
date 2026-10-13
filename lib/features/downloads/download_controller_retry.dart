part of 'download_controller.dart';

extension _DownloadRetry on DownloadController {
  Future<void> _runWithRetries(
    Track track,
    Future<void> Function() copy,
  ) async {
    var retries = 0;
    var cooldownRetries = 0;
    while (!_cancelled && !_closing) {
      if (track.kind == SourceKind.bilibili) {
        final wait = schedule.beforeStart();
        if (!await _waitForDownload(
          track,
          wait,
          schedule.cooling
              ? DownloadWaitReason.cooldown
              : DownloadWaitReason.pacing,
          retries + cooldownRetries,
        )) {
          return;
        }
        schedule.started();
        await schedule.checkpoint();
      }
      try {
        await copy();
        if (retries + cooldownRetries > 0 && !_cancelled) {
          diagnostics?.record(
            DiagnosticEvent(
              DiagnosticOperation.downloading,
              DiagnosticPhase.recovered,
              attempt: retries + cooldownRetries,
            ),
          );
        }
        return;
      } catch (error) {
        if (_cancelled || _closing || track.kind != SourceKind.bilibili) {
          rethrow;
        }
        final rateControl = schedule.isRateControl(error);
        final delay = schedule.retryDelay(error, retries, cooldownRetries);
        await schedule.checkpoint();
        if (delay == null) {
          // Repeated CDN rejection can also signal an unpublished limit.
          // Preserve the rest of the queue instead of failing every chapter.
          if (error is AppFailure &&
              error.presentation.key == MessageKey.serverRejected) {
            schedule.held = true;
            schedule.cooldownUntil = DateTime.now().add(schedule.cooldown);
            await schedule.checkpoint();
          }
          rethrow;
        }
        _recordDownloadFailure(error, attempt: retries + cooldownRetries);
        if (rateControl) {
          cooldownRetries++;
        } else {
          retries++;
        }
        final previous = items[track.id];
        if (error is DownloadTransferFailure) {
          items[track.id] = DownloadItem(
            track,
            DownloadState.waiting,
            bytes: error.bytes,
            total: error.total,
            resumable: error.resumable,
          );
        } else if (previous == null) {
          items[track.id] = DownloadItem(track, DownloadState.waiting);
        }
        if (!await _waitForDownload(
          track,
          delay,
          rateControl ? DownloadWaitReason.cooldown : DownloadWaitReason.retry,
          retries + cooldownRetries,
        )) {
          return;
        }
      }
    }
  }

  Future<bool> _waitForDownload(
    Track track,
    Duration delay,
    DownloadWaitReason reason,
    int attempt,
  ) async {
    if (delay <= Duration.zero) return !_cancelled;
    final previous = items[track.id];
    items[track.id] = DownloadItem(
      track,
      DownloadState.waiting,
      bytes: previous?.bytes ?? 0,
      total: previous?.total ?? 0,
      resumable: previous?.resumable ?? false,
      waitReason: reason,
      waitSeconds: (delay.inMilliseconds / 1000).ceil(),
      attempt: attempt,
    );
    diagnostics?.record(
      DiagnosticEvent(
        DiagnosticOperation.downloading,
        switch (reason) {
          DownloadWaitReason.retry => DiagnosticPhase.retry,
          DownloadWaitReason.cooldown => DiagnosticPhase.cooldown,
          DownloadWaitReason.pacing => DiagnosticPhase.pacing,
        },
        attempt: attempt,
        delay: delay,
        bytes: previous?.bytes,
      ),
    );
    _notify();
    final elapsed = await schedule.wait(delay, _remoteCancellation!);
    if (!elapsed || _cancelled || _closing) {
      items[track.id] = DownloadItem(
        track,
        _pauseRequested.contains(track.id)
            ? DownloadState.paused
            : DownloadState.cancelled,
        bytes: previous?.bytes ?? 0,
        total: previous?.total ?? 0,
        resumable: previous?.resumable ?? false,
      );
      return false;
    }
    return true;
  }

  void _recordDownloadFailure(Object error, {int? attempt}) {
    if (_cancelled) return;
    diagnostics?.record(
      DiagnosticEvent(
        DiagnosticOperation.downloading,
        DiagnosticPhase.failure,
        reason: error is AppFailure
            ? error.presentation.key
            : MessageKey.saveAudioFailed,
        httpStatus: error is NetworkFailure ? error.httpStatus : null,
        providerCode: error is NetworkFailure ? error.providerCode : null,
        bytes: error is DownloadTransferFailure ? error.bytes : null,
        total: error is DownloadTransferFailure ? error.total : null,
        attempt: attempt,
      ),
    );
  }

  void _holdQueue() {
    for (final job in _queue) {
      final previous = items[job.track.id];
      items[job.track.id] = DownloadItem(
        job.track,
        DownloadState.paused,
        bytes: previous?.bytes ?? 0,
        total: previous?.total ?? 0,
        resumable: true,
        errorMessage: const AppMessage(MessageKey.downloadQueueHeld),
      );
      _jobs.remove(job.track.id);
      _batchSettledTrackIds.add(job.track.id);
      if (!job.done.isCompleted) job.done.complete();
    }
    _queue.clear();
  }
}
