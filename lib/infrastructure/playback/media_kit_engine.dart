import 'package:media_kit/media_kit.dart';
import '../../core/contracts.dart';
import '../../core/models.dart';

class MediaKitEngine implements AudioEngine {
  MediaKitEngine()
    : player = Player(
        configuration: const PlayerConfiguration(
          title: 'BPlayer',
          logLevel: MPVLogLevel.error,
        ),
      );
  final Player player;
  @override
  Stream<Duration> get positions => player.stream.position;
  @override
  Stream<Duration> get durations => player.stream.duration;
  @override
  Stream<bool> get playing => player.stream.playing;
  @override
  Stream<bool> get completed => player.stream.completed;
  @override
  Stream<String> get errors => player.stream.error;
  @override
  Future<void> open(PlaybackSource source) =>
      player.open(Media(source.uri, httpHeaders: source.headers), play: false);
  @override
  Future<void> play() => player.play();
  @override
  Future<void> pause() => player.pause();
  @override
  Future<void> seek(Duration position) => player.seek(position);
  @override
  Future<void> setRate(double rate) => player.setRate(rate);
  @override
  Future<void> dispose() => player.dispose();
}
