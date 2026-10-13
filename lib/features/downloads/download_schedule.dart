import 'dart:async';
import 'dart:math';
import '../../core/downloads.dart';
import '../../core/download_schedule_state.dart';
import '../../core/models.dart';
import '../../core/network_failure.dart';

/// A single queue-wide clock: one job at a time, five starts per five-minute
/// bucket, a five-second gap, and bounded retry/cooldown budgets. These are
/// conservative client defaults, not claims about Bilibili's undocumented limits.
class DownloadSchedule {
  DownloadSchedule({
    this.minimumGap = const Duration(seconds: 5),
    this.bucketDuration = const Duration(minutes: 5),
    this.bucketSize = 5,
    this.cooldown = const Duration(minutes: 1),
    this.maxRetries = 3,
    this.maxCooldownRetries = 2,
    DateTime Function()? clock,
    Random? random,
    this.store,
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? Random();
  final DownloadScheduleStore? store;
  final Duration minimumGap;
  final Duration bucketDuration;
  final int bucketSize;
  final Duration cooldown;
  final int maxRetries;
  final int maxCooldownRetries;
  final DateTime Function() _clock;
  final Random _random;
  DateTime? _nextStart;
  DateTime? _bucketStart;
  int _starts = 0;
  DateTime? cooldownUntil;
  bool held = false;
  bool get cooling => cooldownUntil?.isAfter(_clock()) == true;

  Future<void> load() async {
    final saved = await store?.read();
    if (saved == null) return;
    _nextStart = saved.nextStart;
    _bucketStart = saved.bucketStart;
    _starts = saved.starts;
    cooldownUntil = saved.cooldownUntil;
  }

  Future<void> checkpoint() async => store?.write(
    DownloadScheduleState(
      nextStart: _nextStart,
      bucketStart: _bucketStart,
      starts: _starts,
      cooldownUntil: cooldownUntil,
    ),
  );

  Duration beforeStart() {
    final now = _clock();
    var until = _nextStart ?? now;
    final start = _bucketStart;
    if (start != null && _starts >= bucketSize) {
      final bucketEnd = start.add(bucketDuration);
      if (bucketEnd.isAfter(until)) until = bucketEnd;
    }
    final cooling = cooldownUntil;
    if (cooling != null && cooling.isAfter(until)) until = cooling;
    return until.isAfter(now) ? until.difference(now) : Duration.zero;
  }

  void started() {
    final now = _clock();
    if (_bucketStart == null ||
        now.difference(_bucketStart!) >= bucketDuration) {
      _bucketStart = now;
      _starts = 0;
    }
    _starts++;
    _nextStart = now.add(minimumGap);
  }

  bool isRateControl(Object error) =>
      error is AppFailure &&
      {
        MessageKey.riskControl,
        MessageKey.riskRejected,
      }.contains(error.presentation.key);

  bool needsVerification(Object error) =>
      error is AppFailure &&
      (error.presentation.key == MessageKey.verificationRequired ||
          (error is NetworkFailure && error.providerCode == -352));

  Duration? retryDelay(Object error, int attempt, int cooldownAttempt) {
    if (needsVerification(error) ||
        (error is AppFailure &&
            {
              MessageKey.loginRequired,
              MessageKey.sessionExpired,
            }.contains(error.presentation.key))) {
      held = true;
      return null;
    }
    if (isRateControl(error)) {
      var delay = cooldown * (1 << cooldownAttempt.clamp(0, 5));
      final server = error is NetworkFailure ? error.retryAfter : null;
      if (server != null && server > delay) delay = server;
      // Even exhaustion/cancellation retains the server's cooldown for resume.
      cooldownUntil = _clock().add(delay);
      if (cooldownAttempt >= maxCooldownRetries) {
        held = true;
        return null;
      }
      return delay + Duration(milliseconds: _random.nextInt(1000));
    }
    if (error is! AppFailure ||
        !{
          MessageKey.networkFailed,
          MessageKey.transferInterrupted,
          MessageKey.transferIncomplete,
          MessageKey.serverRejected,
          MessageKey.playbackTimedOut,
        }.contains(error.presentation.key) ||
        attempt >= maxRetries) {
      return null;
    }
    var delay = Duration(seconds: 1 << (attempt + 1));
    final server = error is NetworkFailure ? error.retryAfter : null;
    if (server != null && server > delay) delay = server;
    return delay + Duration(milliseconds: _random.nextInt(500));
  }

  /// One cancelable timer, attached to the same cancellation as HTTP. Pausing,
  /// cancelling or shutdown resolves immediately and leaves saved bytes intact.
  Future<bool> wait(Duration delay, DownloadCancellation cancellation) async {
    if (cancellation.cancelled) return false;
    if (delay <= Duration.zero) return true;
    final done = Completer<bool>();
    final timer = Timer(delay, () => done.complete(true));
    cancellation.attach(() {
      if (!done.isCompleted) done.complete(false);
    });
    try {
      return await done.future;
    } finally {
      timer.cancel();
      cancellation.detach();
    }
  }
}
