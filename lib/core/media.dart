import 'models.dart';
import 'contracts.dart';

enum MediaMode { audio, video }

typedef StreamProbeResult = ({bool available, int? httpStatus});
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
