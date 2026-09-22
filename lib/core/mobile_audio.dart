import 'package:flutter/foundation.dart';

import 'models.dart';

/// The shared OS audio focus/session. A denied activation must never start audio.
abstract interface class PlaybackAudioFocus {
  Future<bool> activate({Set<String>? expectedRoute});
  Future<void> deactivate();
}

abstract interface class PlaybackNetworkLock {
  Future<void> setActive(bool active);
  Future<void> dispose();
}

/// Plugin-free transport boundary used by system media controls.
abstract interface class MobileMediaPlayer implements Listenable {
  Track? get current;
  Album? get album;
  bool get isPlaying;
  bool get isStreaming;
  bool get loading;
  bool get buffering;
  double get rate;
  AppMessage? get errorMessage;
  ValueListenable<Duration> get position;
  ValueListenable<Duration> get duration;

  /// Changes on explicit transport actions, errors, and sleep expiry.
  int get playbackRevision;
  Future<void> play({int? expectedRevision, Set<String>? expectedRoute});
  Future<void> pause({bool releaseFocus = true});
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> skip(int seconds);
  Future<void> next();
  Future<void> previous();
  Future<void> setRate(double rate);
  void reportMobileAudioFailure();
}

enum MobileInterruption { pause, duck, unknown }

sealed class MobileAudioEvent {
  const MobileAudioEvent();
}

class MobileInterruptionEvent extends MobileAudioEvent {
  const MobileInterruptionEvent(this.begin, this.kind);
  final bool begin;
  final MobileInterruption kind;
}

/// A route change, not merely a connected-device inventory change.
///
/// Empty [removed] still means "becoming noisy": pause, but do not infer a
/// reconnect identity. Only adapters with actual routed-device evidence may
/// supply identities.
class MobileRouteEvent extends MobileAudioEvent {
  const MobileRouteEvent({
    this.removed = const {},
    this.added = const {},
    this.becomingNoisy = false,
  });
  final Set<String> removed;
  final Set<String> added;
  final bool becomingNoisy;
}

abstract interface class MobileAudioSession implements PlaybackAudioFocus {
  Stream<MobileAudioEvent> get events;
  Future<void> dispose();
}
