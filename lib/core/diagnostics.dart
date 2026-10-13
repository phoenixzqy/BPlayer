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
}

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

  Map<String, Object> toJson(DateTime time) => {
    'time': time.toUtc().toIso8601String(),
    'operation': operation.name,
    'phase': phase.name,
    if (reason != null) 'reason': reason!.name,
    'httpStatus': ?httpStatus,
    'providerCode': ?providerCode,
    'attempt': ?attempt,
    'savedBytes': ?bytes,
    'totalBytes': ?total,
    if (delay != null) 'delaySeconds': delay!.inSeconds,
    if (position != null) 'positionSeconds': position!.inSeconds,
    if (mediaMode != null) 'mediaMode': mediaMode!.name,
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
