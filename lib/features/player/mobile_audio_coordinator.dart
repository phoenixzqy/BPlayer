import 'dart:async';

import '../../core/mobile_audio.dart';

/// Event-driven resume ownership. At most one suspended playback intent and one
/// debounce timer are retained; paused playback does not poll routes or position.
class MobileAudioCoordinator {
  MobileAudioCoordinator(
    this.player,
    MobileAudioSession session, {
    this.reconnectDebounce = const Duration(milliseconds: 500),
    this.resumeWindow = const Duration(minutes: 10),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    player.addListener(_playerChanged);
    _subscription = session.events.listen(_event, onError: _failed);
  }

  final MobileMediaPlayer player;
  final Duration reconnectDebounce;
  final Duration resumeWindow;
  final DateTime Function() _clock;
  late final StreamSubscription<MobileAudioEvent> _subscription;
  Timer? _debounce;
  int? _resumeRevision;
  DateTime? _suspendedAt;
  Set<String> _lostRoute = const {};
  bool _routeMissing = false;
  bool _interrupted = false;
  bool _closed = false;
  Future<void>? _pauseDone;

  bool get _eligible =>
      !_closed &&
      _resumeRevision != null &&
      player.playbackRevision == _resumeRevision &&
      player.errorMessage == null &&
      !player.loading &&
      _clock().difference(_suspendedAt!) <= resumeWindow;

  void _playerChanged() {
    if (_resumeRevision != null &&
        (player.playbackRevision != _resumeRevision ||
            player.errorMessage != null)) {
      _clear();
    }
    if (player.isPlaying && _resumeRevision == null) _routeMissing = false;
  }

  void _clear() {
    _debounce?.cancel();
    _debounce = null;
    _resumeRevision = null;
    _suspendedAt = null;
    _lostRoute = const {};
  }

  void _suspend({required bool releaseFocus}) {
    _debounce?.cancel();
    if (_resumeRevision != null && _eligible) return;
    final wasPlaying = player.isPlaying && !player.loading;
    _clear();
    // pause invalidates in-flight starts synchronously, before its first await.
    final pending = player
        .pause(releaseFocus: releaseFocus)
        .catchError(_failed);
    _pauseDone = pending;
    unawaited(
      pending.then((_) {
        if (identical(_pauseDone, pending)) _pauseDone = null;
      }),
    );
    if (wasPlaying && player.errorMessage == null) {
      _resumeRevision = player.playbackRevision;
      _suspendedAt = _clock();
    }
  }

  void _event(MobileAudioEvent event) {
    if (_closed) return;
    switch (event) {
      case MobileInterruptionEvent():
        if (event.begin) {
          if (_interrupted) {
            // Overlapping/ambiguous interruptions must not resume at the first end.
            _clear();
          }
          _interrupted = true;
          _suspend(releaseFocus: false);
        } else {
          if (!_interrupted) return;
          _interrupted = false;
          if (event.kind == MobileInterruption.unknown) {
            _clear();
          } else {
            _scheduleResume();
          }
        }
      case MobileRouteEvent():
        if (event.becomingNoisy || event.removed.isNotEmpty) {
          _routeMissing = true;
          _suspend(releaseFocus: true);
          // Multiple outputs are ambiguous; never pick an arbitrary device.
          if (event.removed.isNotEmpty) {
            _lostRoute = event.removed.length == 1 ? event.removed : const {};
          }
        }
        if (event.added.isNotEmpty && _routeMissing) {
          if (_lostRoute.length == 1 &&
              event.added.length == 1 &&
              event.added.contains(_lostRoute.single)) {
            _routeMissing = false;
            _scheduleResume();
          } else {
            // A different headset/car is not a reconnect of this playback intent.
            _clear();
          }
        }
    }
  }

  void _scheduleResume() {
    _debounce?.cancel();
    if (_interrupted || _routeMissing || !_eligible) return;
    final revision = _resumeRevision!;
    _debounce = Timer(reconnectDebounce, () async {
      _debounce = null;
      await _pauseDone;
      if (_interrupted || _routeMissing || !_eligible) return;
      final route = _lostRoute.isEmpty ? null : _lostRoute;
      _clear();
      try {
        await player.play(expectedRevision: revision, expectedRoute: route);
      } catch (error) {
        _failed(error);
      }
    });
  }

  void _failed(Object error) {
    if (_closed) return;
    _clear();
    if (player.errorMessage == null) player.reportMobileAudioFailure();
  }

  Future<void> dispose() async {
    _closed = true;
    _clear();
    player.removeListener(_playerChanged);
    await _subscription.cancel();
    final pending = _pauseDone;
    if (pending != null) await pending;
  }
}
