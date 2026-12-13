import 'models.dart';
import 'media.dart';

enum DiagnosticOperation { providerRequest, streaming, downloading }

enum DiagnosticPhase {
  failure,
  retry,
  cooldown,
  recovered,
  prefetchRetry,
  pacing,
  httpResponse,
  nativeReconnectScheduled,
  prematureEnd,
  transportWarning,
  retryResolving,
  retryOpening,
  retryOpened,
  retryExhausted,
  retryCancelled,
  cdnProbePassed,
  cdnProbeFailed,
  cdnFailover,
}

enum DiagnosticStage { resolve, probe, open, seek, playback }

enum DiagnosticCdn { bilibili, bilibiliMcdn, akamai, other }

const _build = String.fromEnvironment('BPLAYER_DIAGNOSTIC_BUILD');

/// Only typed, allowlisted fields can reach persistent diagnostics. Never pass
/// exception text, headers, URLs, titles, account identifiers, or stack traces.
class DiagnosticEvent {
  const DiagnosticEvent(
    this.operation,
    this.phase, {
    this.reason,
    this.httpStatus,
    this.providerCode,
    this.attempt,
    this.bytes,
    this.total,
    this.delay,
    this.position,
    this.mediaMode,
    this.stage,
    this.cdn,
    this.secondsUntilExpiry,
    this.bufferedAhead,
    this.sourceChanged,
    this.cdnHostChanged,
    this.byteOffset,
    this.probeFailure,
    this.probeElapsed,
  });
  final DiagnosticOperation operation;
  final DiagnosticPhase phase;
  final MessageKey? reason;
  final int? httpStatus;
  final int? providerCode;
  final int? attempt;
  final int? bytes;
  final int? total;
  final Duration? delay;
  final Duration? position;
  final MediaMode? mediaMode;
  final DiagnosticStage? stage;
  final DiagnosticCdn? cdn;
  final int? secondsUntilExpiry;
  final Duration? bufferedAhead;
  final bool? sourceChanged;
  final bool? cdnHostChanged;
  final int? byteOffset;
  final StreamProbeFailure? probeFailure;
  final Duration? probeElapsed;

  Map<String, Object> toJson(DateTime time) => {
    'time': time.toUtc().toIso8601String(),
    'operation': operation.name,
    'phase': phase.name,
    if (_build.isNotEmpty) 'build': _build,
    if (reason != null) 'reason': reason!.name,
    'httpStatus': ?httpStatus,
    'providerCode': ?providerCode,
    'attempt': ?attempt,
    'savedBytes': ?bytes,
    'totalBytes': ?total,
    if (delay != null) 'delaySeconds': delay!.inSeconds,
    if (position != null) 'positionSeconds': position!.inSeconds,
    if (mediaMode != null) 'mediaMode': mediaMode!.name,
    if (stage != null) 'stage': stage!.name,
    if (cdn != null) 'cdn': cdn!.name,
    'secondsUntilExpiry': ?secondsUntilExpiry,
    if (bufferedAhead != null) 'bufferedSeconds': bufferedAhead!.inSeconds,
    'sourceChanged': ?sourceChanged,
    'cdnHostChanged': ?cdnHostChanged,
    'byteOffset': ?byteOffset,
    if (probeFailure != null) 'probeFailure': probeFailure!.name,
    if (probeElapsed != null) 'probeElapsedMs': probeElapsed!.inMilliseconds,
  };
}

abstract interface class DiagnosticSink {
  void record(DiagnosticEvent event);
}

class DiagnosticReport {
  const DiagnosticReport(this.text, {required this.empty, this.dropped = 0});
  final String text;
  final bool empty;
  final int dropped;
}

abstract interface class DiagnosticStore implements DiagnosticSink {
  String get path;
  Future<DiagnosticReport> read();
  Future<void> close();
}

abstract interface class DiagnosticClipboard {
  Future<void> copy(String text);
}
