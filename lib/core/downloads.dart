import 'models.dart';
import 'network_failure.dart';

abstract interface class AuthorizedAudioDownloadResolver {
  bool supportsAudioDownload(Track track);
  Future<PlaybackSource> resolveAudioDownload(
    Track track, {
    DownloadCancellation? cancellation,
  });
}

class DownloadCancellation {
  bool cancelled = false;
  void Function()? _abort;
  void cancel() {
    cancelled = true;
    _abort?.call();
  }

  void attach(void Function() abort) {
    _abort = abort;
    if (cancelled) abort();
  }

  void detach() => _abort = null;
}

class RecoveredDownload {
  const RecoveredDownload(
    this.track,
    this.bytes,
    this.total, {
    this.completedPath,
  });
  final Track track;
  final int bytes;
  final int total;
  final String? completedPath;
}

class DownloadTransferFailure extends NetworkFailure {
  const DownloadTransferFailure(
    super.message, {
    this.resumable = false,
    this.bytes = 0,
    this.total = 0,
    super.httpStatus,
    super.providerCode,
    super.retryAfter,
  });
  const DownloadTransferFailure.localized(
    super.presentation, {
    this.resumable = false,
    this.bytes = 0,
    this.total = 0,
    super.httpStatus,
    super.providerCode,
    super.retryAfter,
  }) : super.fromMessage();
  final bool resumable;
  final int bytes;
  final int total;
}

abstract interface class RemoteDownloadStore {
  Future<List<RecoveredDownload>> recover();
  Future<RecoveredDownload> download(
    Track track,
    PlaybackSource source,
    DownloadCancellation cancellation,
    void Function(int bytes, int total) onProgress, {
    Future<PlaybackSource> Function()? refreshSource,
  });
  Future<void> acknowledge(String trackId);
  Future<void> remove(String trackId);
}
