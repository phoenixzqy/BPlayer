import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/mobile_audio.dart';
import '../../features/player/mobile_audio_coordinator.dart';

/// Account binding to the app-lifetime platform handler. Keep it across pauses.
class MobileAudioService {
  MobileAudioService._(this.handler, this._coordinator);
  static SwitchAudioHandler? _platformHandler;

  /// Bind once per account, before exposing controls. Dependencies remain owned
  /// by AppServices; dispose this binding before the controller and session.
  static Future<MobileAudioService?> initialize({
    required MobileMediaPlayer player,
    required MobileAudioSession? session,
    required String notificationChannelName,
    required String likeAlbumTitle,
  }) async {
    if (!Platform.isAndroid && !Platform.isIOS) return null;
    if (session == null) {
      throw StateError('Mobile audio requires an initialized audio session');
    }
    final networkLock = await PlatformPlaybackNetworkLock.create();
    return initializeBinding(
      player: player,
      session: session,
      networkLock: networkLock,
      likeAlbumTitle: likeAlbumTitle,
      initializePlatform: (handler) async {
        final existing = _platformHandler;
        if (existing != null) {
          existing.inner = handler;
          return;
        }
        final switcher = SwitchAudioHandler(handler);
        await AudioService.init<SwitchAudioHandler>(
          builder: () => switcher,
          config: AudioServiceConfig(
            androidNotificationChannelId: 'dev.bplayer.playback',
            androidNotificationChannelName: notificationChannelName,
            // Keep paused foreground ownership; Android 12+ restricts starting
            // foreground services again from the background.
            androidStopForegroundOnPause: false,
            androidNotificationIcon: 'drawable/ic_stat_audio',
          ),
        );
        _platformHandler = switcher;
      },
    );
  }

  @visibleForTesting
  static Future<MobileAudioService> initializeBinding({
    required MobileMediaPlayer player,
    required MobileAudioSession session,
    PlaybackNetworkLock? networkLock,
    String? likeAlbumTitle,
    required Future<void> Function(BPlayerAudioHandler) initializePlatform,
  }) async {
    final handler = BPlayerAudioHandler(
      player,
      networkLock: networkLock,
      likeAlbumTitle: likeAlbumTitle,
    );
    try {
      await initializePlatform(handler);
    } catch (_) {
      try {
        await handler.close();
        await player.pause(releaseFocus: false);
      } finally {
        await session.deactivate();
      }
      rethrow;
    }
    return MobileAudioService._(
      handler,
      MobileAudioCoordinator(player, session),
    );
  }

  final BPlayerAudioHandler handler;
  final MobileAudioCoordinator _coordinator;
  Listenable? _titleSettings;
  VoidCallback? _titleListener;

  void bindLikeAlbumTitle(Listenable settings, String Function() title) {
    if (_titleListener != null) {
      throw StateError('Like album title is already bound');
    }
    void update() => handler.updateLikeAlbumTitle(title());
    settings.addListener(update);
    _titleSettings = settings;
    _titleListener = update;
    update();
  }

  Future<void> dispose() async {
    if (_titleListener != null) {
      _titleSettings!.removeListener(_titleListener!);
      _titleListener = null;
      _titleSettings = null;
    }
    await _coordinator.dispose();
    await handler.close();
    final platform = _platformHandler;
    if (platform != null && identical(platform.inner, handler)) {
      platform.inner = BaseAudioHandler();
    }
  }
}

class PlatformPlaybackNetworkLock implements PlaybackNetworkLock {
  PlatformPlaybackNetworkLock._();

  static const _channel = MethodChannel('dev.bplayer/playback_network');

  static Future<PlatformPlaybackNetworkLock?> create() async {
    if (!Platform.isAndroid) return null;
    final lock = PlatformPlaybackNetworkLock._();
    await lock.setActive(false);
    return lock;
  }

  bool? _active;

  @override
  Future<void> setActive(bool active) async {
    if (_active == active) return;
    await _channel.invokeMethod<void>('setStreamingActive', active);
    _active = active;
  }

  @override
  Future<void> dispose() => setActive(false);
}

/// System transport forwards to the same typed controller as the UI. There is
/// no second player, URL resolver, queue, or source of playback truth.
class BPlayerAudioHandler extends BaseAudioHandler {
  BPlayerAudioHandler(
    this._player, {
    PlaybackNetworkLock? networkLock,
    DateTime Function()? clock,
    String? likeAlbumTitle,
  }) : _networkLock = networkLock,
       _clock = clock ?? DateTime.now,
       _likeAlbumTitle = likeAlbumTitle {
    _player.addListener(_publish);
    _player.position.addListener(_positionChanged);
    _player.duration.addListener(_publish);
    _publish();
  }

  final MobileMediaPlayer _player;
  final PlaybackNetworkLock? _networkLock;
  final DateTime Function() _clock;
  String? _likeAlbumTitle;
  bool _closed = false;
  bool _stopped = false;
  Object? _lastMetadata;
  Object? _lastState;
  DateTime? _publishedAt;
  Duration _publishedPosition = Duration.zero;
  bool _publishedAdvancing = false;
  double _publishedRate = 1;
  bool _networkLockRequested = false;
  bool _networkLockApplied = false;
  bool _networkLockUpdating = false;
  bool _networkLockFailed = false;
  Future<void> _networkLockUpdate = Future.value();

  bool get _shouldProtectNetwork =>
      (_player.isStreaming &&
          (_player.isPlaying || _player.loading || _player.buffering)) ||
      (_player.loading && _networkLockRequested);

  void _syncNetworkLock() {
    if (_closed || _networkLock == null) return;
    _requestNetworkLock(_shouldProtectNetwork);
  }

  void _requestNetworkLock(bool active) {
    if (!active) _networkLockFailed = false;
    if (_networkLockFailed || _networkLockRequested == active) return;
    _networkLockRequested = active;
    if (_networkLockUpdating) return;
    _networkLockUpdating = true;
    _networkLockUpdate = _drainNetworkLock();
  }

  Future<void> _drainNetworkLock() async {
    try {
      while (_networkLockApplied != _networkLockRequested) {
        final active = _networkLockRequested;
        await _networkLock!.setActive(active);
        _networkLockApplied = active;
      }
    } catch (_) {
      _networkLockRequested = _networkLockApplied;
      _networkLockFailed = true;
      if (!_closed && _player.errorMessage == null) {
        _player.reportMobileAudioFailure();
      }
    } finally {
      _networkLockUpdating = false;
    }
  }

  @visibleForTesting
  Future<void> settleNetworkLock() => _networkLockUpdate;

  void updateLikeAlbumTitle(String title) {
    if (_closed || _likeAlbumTitle == title) return;
    _likeAlbumTitle = title;
    if (_player.album?.isLike == true) _publish();
  }

  void _positionChanged() {
    if (_closed) return;
    final now = _clock();
    final elapsed = _publishedAt == null
        ? Duration.zero
        : now.difference(_publishedAt!);
    final expected =
        _publishedPosition.inMilliseconds +
        (_publishedAdvancing ? elapsed.inMilliseconds * _publishedRate : 0);
    // OS clients extrapolate between updates. Only publish a discontinuity,
    // bounded to once per second for noisy engine timestamps.
    if ((_player.position.value.inMilliseconds - expected).abs() >= 1000 &&
        elapsed >= const Duration(seconds: 1)) {
      _publish(force: true);
    }
  }

  void _publish({bool force = false}) {
    if (_closed) return;
    _syncNetworkLock();
    final track = _player.current;
    final album = _player.album;
    final albumTitle = album?.isLike == true
        ? _likeAlbumTitle ?? album!.title
        : album?.title;
    final metadata = (
      track?.id,
      track?.title,
      track?.author,
      album?.id,
      albumTitle,
      _player.duration.value,
    );
    if (metadata != _lastMetadata) {
      _lastMetadata = metadata;
      mediaItem.add(
        track == null
            ? null
            : MediaItem(
                // Stable local identity only, never playback URLs or headers.
                id: '${album?.id ?? ''}/${track.id}',
                title: track.title,
                album: albumTitle,
                artist: track.author,
                duration: _player.duration.value,
              ),
      );
    }
    if (_player.isPlaying || _player.loading) _stopped = false;
    final processing = _stopped || track == null
        ? AudioProcessingState.idle
        : _player.errorMessage != null
        ? AudioProcessingState.error
        : _player.loading
        ? AudioProcessingState.loading
        : _player.buffering
        ? AudioProcessingState.buffering
        : AudioProcessingState.ready;
    final state = (
      processing,
      _player.isPlaying,
      _player.rate,
      _player.playbackRevision,
      metadata,
    );
    if (!force && state == _lastState) return;
    _lastState = state;
    _publishedAt = _clock();
    _publishedPosition = _player.position.value;
    _publishedRate = _player.rate;
    _publishedAdvancing =
        _player.isPlaying && processing == AudioProcessingState.ready;
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          _player.isPlaying ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.setSpeed,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: processing,
        playing: _player.isPlaying,
        updatePosition: _publishedPosition,
        speed: _player.rate,
      ),
    );
  }

  Future<void> _command(Future<void> Function() action) async {
    if (_closed) return;
    try {
      await action();
    } catch (_) {
      if (_player.errorMessage == null) _player.reportMobileAudioFailure();
      rethrow;
    } finally {
      _publish(force: true);
    }
  }

  @override
  Future<void> play() => _command(_player.play);
  @override
  Future<void> pause() => _command(_player.pause);
  @override
  Future<void> stop() => _command(() async {
    await _player.stop();
    _stopped = true;
  });
  @override
  Future<void> seek(Duration position) =>
      _command(() => _player.seek(position));
  @override
  Future<void> skipToNext() => _command(_player.next);
  @override
  Future<void> skipToPrevious() => _command(_player.previous);
  @override
  Future<void> fastForward() => _command(() => _player.skip(30));
  @override
  Future<void> rewind() => _command(() => _player.skip(-15));
  @override
  Future<void> setSpeed(double speed) => _command(() async {
    if (!speed.isFinite || speed < 0.5 || speed > 3) return;
    await _player.setRate(speed);
  });
  @override
  Future<void> onNotificationDeleted() => stop();
  @override
  Future<void> onTaskRemoved() async {
    // Reassert the current media-session state when Android removes the app's
    // recent-task UI. Active playback remains owned by the foreground service.
    _publish(force: true);
    if (_networkLock != null) await _networkLockUpdate;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _player.removeListener(_publish);
    _player.position.removeListener(_positionChanged);
    _player.duration.removeListener(_publish);
    playbackState.add(
      PlaybackState(processingState: AudioProcessingState.idle, playing: false),
    );
    mediaItem.add(null);
    if (_networkLock != null) {
      _requestNetworkLock(false);
      await _networkLockUpdate;
      await _networkLock.dispose();
    }
  }
}
