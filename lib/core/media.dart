import 'models.dart';
import 'contracts.dart';

enum MediaMode { audio, video }

enum StreamProbeFailure {
  responseStatus,
  invalidRange,
  invalidBody,
  timeout,
  tls,
  socket,
  httpProtocol,
  transport,
  cancelled,
}

class StreamProbeResult {
  const StreamProbeResult.passed() : httpStatus = 206, failure = null;
  const StreamProbeResult.failed(StreamProbeFailure reason, {this.httpStatus})
    : failure = reason;

  final int? httpStatus;
  final StreamProbeFailure? failure;
  bool get available => failure == null;
}

typedef StreamProbe =
    Future<StreamProbeResult> Function(
      String uri,
      Map<String, String> headers,
      Future<void> cancelled,
    );

abstract interface class ModePlaybackResolver implements PlaybackResolver {
  Future<PlaybackSource> resolveForMode(Track track, MediaMode mode);
}

abstract interface class VideoPlaybackEngine implements AudioEngine {
  Future<void> setMediaMode(MediaMode mode);
  Future<void> setVolume(double volume);
}
