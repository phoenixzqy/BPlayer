import '../../core/diagnostics.dart';
import '../../core/media.dart';
import '../../core/models.dart';

class NativeStreamDiagnostics {
  NativeStreamDiagnostics(Uri? uri)
    : _deadline = _parseDeadline(uri),
      _cdn = uri == null ? null : _family(uri.host);

  static final _http = RegExp(
    r'\bHTTP(?:\s+error)?\s+([45][0-9]{2})\b',
    caseSensitive: false,
  );
  static final _reconnect = RegExp(
    r'Will reconnect at ([0-9]+) in ([0-9]+) second',
    caseSensitive: false,
  );
  static final _premature = RegExp(
    r'Stream ends prematurely at ([0-9]+), should be ([0-9]+)',
    caseSensitive: false,
  );
  static final _epochSeconds = RegExp(r'^[0-9]{10}$');

  final int? _deadline;
  final DiagnosticCdn? _cdn;

  static int? _parseDeadline(Uri? uri) {
    if (uri == null || _family(uri.host) == DiagnosticCdn.other) return null;
    try {
      final values = uri.queryParametersAll['deadline'];
      if (values == null ||
          values.length != 1 ||
          !_epochSeconds.hasMatch(values.single)) {
        return null;
      }
      return int.tryParse(values.single);
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static DiagnosticCdn _family(String host) {
    if (host.endsWith('.bilivideo.com') || host.endsWith('.bilivideo.cn')) {
      return host.split('.').contains('mcdn')
          ? DiagnosticCdn.bilibiliMcdn
          : DiagnosticCdn.bilibili;
    }
    if (host == 'upos-hz-mirrorakam.akamaized.net') return DiagnosticCdn.akamai;
    return DiagnosticCdn.other;
  }

  static int? httpStatus(String warning) =>
      int.tryParse(_http.firstMatch(warning)?[1] ?? '');

  DiagnosticEvent? warning(
    String message, {
    required DiagnosticStage stage,
    required DateTime now,
    required Duration position,
    required Duration bufferedAhead,
    MediaMode? mediaMode,
  }) {
    final http = httpStatus(message);
    final reconnect = _reconnect.firstMatch(message);
    final premature = _premature.firstMatch(message);
    if (http == null && reconnect == null && premature == null) return null;
    final delay = int.tryParse(reconnect?[2] ?? '');
    final deadline = _deadline;
    return DiagnosticEvent(
      DiagnosticOperation.streaming,
      http != null
          ? DiagnosticPhase.httpResponse
          : reconnect != null
          ? DiagnosticPhase.nativeReconnectScheduled
          : DiagnosticPhase.prematureEnd,
      reason: switch (http) {
        401 => MessageKey.loginRequired,
        412 || 429 => MessageKey.riskControl,
        _ => MessageKey.networkFailed,
      },
      httpStatus: http,
      stage: stage,
      cdn: _cdn,
      secondsUntilExpiry: deadline == null
          ? null
          : deadline - now.millisecondsSinceEpoch ~/ 1000,
      byteOffset: int.tryParse(reconnect?[1] ?? premature?[1] ?? ''),
      total: int.tryParse(premature?[2] ?? ''),
      delay: delay == null ? null : Duration(seconds: delay),
      position: position,
      bufferedAhead: bufferedAhead.isNegative ? Duration.zero : bufferedAhead,
      mediaMode: mediaMode,
    );
  }
}
