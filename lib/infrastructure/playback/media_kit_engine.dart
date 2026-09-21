import 'dart:async';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:flutter/widgets.dart';
import '../../core/contracts.dart';
import '../../core/media.dart';
import '../../core/models.dart';

class MediaKitEngine implements AudioEngine, VideoPlaybackEngine {
  MediaKitEngine()
    : player = Player(
        configuration: const PlayerConfiguration(
          title: 'BPlayer',
          logLevel: MPVLogLevel.error,
        ),
      );
  final Player player;
  final videoController = ValueNotifier<VideoController?>(null);
  MediaMode _mediaMode = MediaMode.audio;
  Completer<AppFailure?>? _pending;
  bool _disposed = false;
  bool _configured = false;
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
  Stream<String> get errors => player.stream.error.where(
    // libmpv's automatic decoder negotiation can reject a hardware device and
    // then decode successfully in software. media_kit forwards this diagnostic
    // from the vd log as an error; it is not a failed media decode. All actual
    // format/codec/network errors remain fatal, and native readiness still has
    // to complete within the operation deadline.
    (message) => message != 'Failed to allocate AVHWDeviceContext.',
  );
  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) async {
    await player.setAudioTrack(AudioTrack.auto());
    await _atPosition(
      initialPosition,
      () => player.open(
        Media(source.uri, httpHeaders: source.headers, start: initialPosition),
        play: false,
      ),
    );
    if (_mediaMode == MediaMode.video) {
      final native = player.platform as NativePlayer;
      final videoId = await native.getProperty('vid');
      if (videoId == 'no' || videoId == '0') {
        await player.stop();
        throw const AppFailure.localized(MessageKey.videoUnavailable);
      }
      final audio = source.externalAudioUri;
      if (audio != null) {
        // audio-add is a real native track in the SAME player. Current Media's
        // HTTP headers remain installed for this external stream, including
        // subsequent range requests. No URL is executed or placed in a shell.
        await _atPosition(initialPosition, () async {
          await player.setAudioTrack(AudioTrack.uri(audio));
          await player.seek(initialPosition);
        });
      }
    }
  }

  @override
  Future<void> setMediaMode(MediaMode mode) async {
    if (mode == MediaMode.video && videoController.value == null) {
      final controller = VideoController(player);
      videoController.value = controller;
      WidgetsBinding.instance.ensureVisualUpdate();
      await controller.platform.future.timeout(_operationTimeout);
    }
    await player.setVideoTrack(
      mode == MediaMode.video ? VideoTrack.auto() : VideoTrack.no(),
    );
    _mediaMode = mode;
  }

  @override
  Future<void> setVolume(double volume) => player.setVolume(volume * 100);
  @override
  Future<void> play() => player.play();
  @override
  Future<void> pause() => player.pause();
  @override
  Future<void> stop() => player.stop();
  @override
  Future<void> seek(Duration position) async {
    final resume = player.state.playing;
    await player.pause();
    await _atPosition(position, () => player.seek(position));
    if (resume && !_disposed) await player.play();
  }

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
    var active = true;
    double? seconds;
    var seeking = true;
    final observed = <String>[];
    final errorSubscription = errors.listen((_) {
      if (!pending.isCompleted) {
        pending.complete(const AppFailure.localized(MessageKey.playbackFailed));
      }
    });
    void check() {
      if (!active || !armed || _disposed || pending.isCompleted) return;
      if (seconds != null &&
          !seeking &&
          (seconds! * 1000 - target.inMilliseconds).abs() <= 1000) {
        pending.complete(null);
      }
    }

    try {
      await (() async {
        if (!_configured) {
          // media_kit enables append-only disk caching outside our managed
          // storage. Override before any load/audio-add: RAM packet budgets
          // are per demuxer, and uncached seeks still use HTTP ranges.
          await native.setProperty('cache', 'yes');
          await native.setProperty('cache-on-disk', 'no');
          await native.setProperty('demuxer-max-bytes', '16777216');
          await native.setProperty('demuxer-max-back-bytes', '4194304');
          await native.setProperty('cache-secs', '30');
          // media_kit defaults to 5s; keep the network budget consistent with
          // our operation deadline instead of reporting a premature decode error.
          await native.setProperty(
            'network-timeout',
            '${_operationTimeout.inSeconds}',
          );
          _configured = true;
        }
        if (_disposed || !active) return;
        await command();
        if (_disposed || !active) return;
        // media_kit open/seek await command replies, not libmpv's asynchronous
        // load/seek completion. A valid playback-time with seeking=no is readiness;
        // paused-for-cache and the buffered extent are separate states.
        // Use the time-pos alias: observing time-pos itself replaces media_kit's
        // internal observer and would disable its public position stream.
        await native.observeProperty('playback-time', (value) async {
          seconds = double.tryParse(value);
          check();
        });
        if (_disposed || !active) {
          if (!_disposed) await native.unobserveProperty('playback-time');
          return;
        }
        observed.add('playback-time');
        await native.observeProperty('seeking', (value) async {
          seeking = value == 'yes';
          check();
        });
        if (_disposed || !active) {
          if (!_disposed) await native.unobserveProperty('seeking');
          return;
        }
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
      active = false;
      if (!pending.isCompleted) {
        pending.complete(const AppFailure.localized(MessageKey.playbackFailed));
      }
      if (!_disposed) await player.stop().timeout(_operationTimeout);
      throw const AppFailure.localized(MessageKey.playbackTimedOut);
    } catch (_) {
      active = false;
      if (!_disposed) await player.stop().timeout(_operationTimeout);
      rethrow;
    } finally {
      active = false;
      armed = false;
      await errorSubscription.cancel();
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
    videoController.dispose();
  }
}
