import 'dart:async';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:flutter/widgets.dart';

import '../../core/contracts.dart';
import '../../core/media.dart';
import '../../core/models.dart';
import '../../core/diagnostics.dart';
import 'native_prefetch_failure.dart';
import 'native_stream_diagnostics.dart';

class MediaKitEngine implements AudioEngine, VideoPlaybackEngine {
  MediaKitEngine({this.diagnostics})
    : player = Player(
        configuration: const PlayerConfiguration(
          title: 'BPlayer',
          logLevel: MPVLogLevel.warn,
        ),
      ) {
    _nativeErrors = player.stream.error.listen(_nativeError);
    _nativeLogs = player.stream.log.listen(_nativeLog);
  }
  final Player player;
  final _errors = StreamController<String>.broadcast();
  late final StreamSubscription<String> _nativeErrors;
  late final StreamSubscription<PlayerLog> _nativeLogs;
  final DiagnosticSink? diagnostics;
  bool _networkSource = false;
  NativeStreamDiagnostics? _streamDiagnostics;
  DiagnosticStage _streamStage = DiagnosticStage.playback;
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
  Stream<bool> get completed => player.stream.completed.where((value) {
    if (value &&
        _networkSource &&
        player.state.duration > Duration.zero &&
        player.state.position + const Duration(seconds: 2) <
            player.state.duration) {
      // Native transport warnings can be missing on later player instances.
      // The known duration defines successful completion independently of logs;
      // a truncated chapter must never trigger successful completion/auto-next.
      _errors.add('Connection interrupted during prefetch');
      return false;
    }
    return true;
  });
  @override
  Stream<bool> get buffering => player.stream.buffering;
  @override
  Stream<String> get errors => _errors.stream;

  void _nativeLog(PlayerLog log) {
    if (_disposed || !_networkSource || log.level != 'warn') return;
    final sink = diagnostics;
    if (sink != null) {
      final event = _streamDiagnostics?.warning(
        log.text,
        stage: _streamStage,
        now: DateTime.now(),
        position: player.state.position,
        bufferedAhead: player.state.buffer - player.state.position,
        mediaMode: _mediaMode,
      );
      if (event != null) sink.record(event);
    }
    final code = NativeStreamDiagnostics.httpStatus(log.text);
    if (code == 401 || code == 412 || code == 429) {
      _errors.add('HTTP error $code');
    }
  }

  void _nativeError(String message) {
    if (_disposed || message == 'Failed to allocate AVHWDeviceContext.') return;
    // Hardware negotiation can fail then decode in software. Actual codec and
    // format failures still propagate; HTTP reconnect logs have separate meaning.
    final failure = NativePrefetchFailure.fromMessage(message);
    if (_networkSource && failure != null) {
      // Transport errors arrive before FFmpeg's reconnect warning. Preserve
      // its demuxer while playback has usable RAM cache and retries are enabled.
      if (failure.canRecover(
        networkSource: _networkSource,
        reconnectConfigured: _configured,
        playing: player.state.playing,
        bufferedAhead: player.state.buffer - player.state.position,
      )) {
        diagnostics?.record(
          DiagnosticEvent(
            DiagnosticOperation.streaming,
            DiagnosticPhase.transportWarning,
            reason: MessageKey.networkFailed,
            httpStatus: failure.httpStatus,
            position: player.state.position,
            mediaMode: _mediaMode,
            stage: _streamStage,
            bufferedAhead: player.state.buffer - player.state.position,
          ),
        );
        return;
      }
      if (failure.prematureEnd) {
        _errors.add('Connection interrupted during prefetch');
        return;
      }
    }
    _errors.add(message);
  }

  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) async {
    final uri = Uri.tryParse(source.uri);
    _networkSource = {'http', 'https'}.contains(uri?.scheme);
    _streamDiagnostics = _networkSource && diagnostics != null
        ? NativeStreamDiagnostics(source.externalAudioUri == null ? uri : null)
        : null;
    await player.setAudioTrack(AudioTrack.auto());
    await _atPosition(
      DiagnosticStage.open,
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
        await _atPosition(DiagnosticStage.open, initialPosition, () async {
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
      final native = player.platform as NativePlayer;
      await native.setProperty('video-sync', 'audio');
      await native.setProperty('framedrop', 'vo');
      await native.setProperty('hr-seek-framedrop', 'yes');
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
  Future<void> stop() {
    return player.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    final resume = player.state.playing;
    await player.pause();
    await _atPosition(
      DiagnosticStage.seek,
      position,
      () => player.seek(position),
    );
    if (resume && !_disposed) await player.play();
  }

  Future<void> _atPosition(
    DiagnosticStage stage,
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
    _streamStage = stage;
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
          await native.setProperty('demuxer-max-bytes', '33554432');
          await native.setProperty('demuxer-max-back-bytes', '4194304');
          // Five minutes ahead, without waiting for that horizon at startup.
          // The 32 MiB forward/4 MiB backward limits apply to each demuxer
          // (video plus separate audio can use up to 72 MiB of packet cache).
          await native.setProperty('cache-secs', '300');
          await native.setProperty('demuxer-readahead-secs', '300');
          await native.setProperty('demuxer-thread', 'yes');
          // FFmpeg HTTP reconnects reuse the current buffered demuxer and byte
          // offset. Authentication, expiry and risk-control stay with the typed
          // fresh-source controller recovery; never retry all 4xx responses.
          await native.setProperty(
            'demuxer-lavf-o',
            'reconnect=1,reconnect_on_network_error=1,'
                'reconnect_on_http_error=%19%408,500,502,503,504,'
                'reconnect_delay_max=8,reconnect_max_retries=3,'
                'reconnect_delay_total_max=15',
          );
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
      if (identical(_pending, pending)) {
        _pending = null;
        _streamStage = DiagnosticStage.playback;
      }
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
    await _nativeErrors.cancel();
    await _nativeLogs.cancel();
    await player.dispose();
    await _errors.close();
    videoController.dispose();
  }
}
