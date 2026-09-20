import 'dart:async';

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
  Completer<AppFailure?>? _pending;
  bool _disposed = false;
  static const _operationTimeout = Duration(seconds: 20);
  @override
  Stream<Duration> get positions => player.stream.position;
  @override
  Stream<Duration> get durations => player.stream.duration;
  @override
  Stream<bool> get playing => player.stream.playing;
  @override
  Stream<bool> get completed => player.stream.completed;
  @override
  Stream<bool> get buffering => player.stream.buffering;
  @override
  Stream<String> get errors => player.stream.error;
  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) => _atPosition(
    initialPosition,
    () => player.open(
      Media(source.uri, httpHeaders: source.headers, start: initialPosition),
      play: false,
    ),
  );
  @override
  Future<void> play() => player.play();
  @override
  Future<void> pause() => player.pause();
  @override
  Future<void> seek(Duration position) =>
      _atPosition(position, () => player.seek(position));

  Future<void> _atPosition(
    Duration target,
    Future<void> Function() command,
  ) async {
    if (_disposed || _pending != null) {
      throw const AppFailure.localized(MessageKey.playbackFailed);
    }
    final native = player.platform;
    if (native is! NativePlayer) {
      throw const AppFailure.localized(MessageKey.playbackFailed);
    }
    final pending = Completer<AppFailure?>();
    _pending = pending;
    var armed = false;
    double? seconds;
    var seeking = true;
    final observed = <String>[];
    final errors = player.stream.error.listen((_) {
      if (!pending.isCompleted) {
        pending.complete(const AppFailure.localized(MessageKey.playbackFailed));
      }
    });
    void check() {
      if (!armed || _disposed || pending.isCompleted) return;
      if (seconds != null &&
          !seeking &&
          (seconds! * 1000 - target.inMilliseconds).abs() <= 1000) {
        pending.complete(null);
      }
    }

    try {
      await (() async {
        await command();
        if (_disposed) return;
        // media_kit open/seek await command replies, not libmpv's asynchronous
        // load/seek completion. A valid playback-time with seeking=no is readiness;
        // paused-for-cache and the buffered extent are separate states.
        // Use the time-pos alias: observing time-pos itself replaces media_kit's
        // internal observer and would disable its public position stream.
        await native.observeProperty('playback-time', (value) async {
          seconds = double.tryParse(value);
          check();
        });
        observed.add('playback-time');
        await native.observeProperty('seeking', (value) async {
          seeking = value == 'yes';
          check();
        });
        observed.add('seeking');
        armed = true;
        check();
        final failure = await pending.future;
        if (failure != null) throw failure;
      })().timeout(_operationTimeout);
      if (_disposed) {
        throw const AppFailure.localized(MessageKey.playbackFailed);
      }
    } on TimeoutException {
      if (!pending.isCompleted) {
        pending.complete(const AppFailure.localized(MessageKey.playbackFailed));
      }
      if (!_disposed) await player.stop().timeout(_operationTimeout);
      throw const AppFailure.localized(MessageKey.playbackFailed);
    } finally {
      armed = false;
      await errors.cancel();
      if (!_disposed) {
        for (final property in observed) {
          await native.unobserveProperty(property);
        }
      }
      if (identical(_pending, pending)) _pending = null;
    }
  }

  @override
  Future<void> setRate(double rate) => player.setRate(rate);
  @override
  Future<void> dispose() async {
    _disposed = true;
    final pending = _pending;
    if (pending != null && !pending.isCompleted) {
      pending.complete(const AppFailure.localized(MessageKey.playbackFailed));
    }
    await player.dispose();
  }
}
