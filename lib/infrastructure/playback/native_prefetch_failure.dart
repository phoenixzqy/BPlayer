/// Native transport failures that FFmpeg's bounded reconnect can recover from.
/// Codec, authorization and unknown errors remain on the terminal error path.
class NativePrefetchFailure {
  const NativePrefetchFailure._({this.prematureEnd = false, this.httpStatus});

  final bool prematureEnd;
  final int? httpStatus;

  static final _premature = RegExp(
    r'Stream ends prematurely at [0-9]+, should be [0-9]+',
    caseSensitive: false,
  );
  static final _http = RegExp(
    r'\bHTTP(?:\s+error)?\s+(408|500|502|503|504)\b',
    caseSensitive: false,
  );
  static final _tcp = RegExp(
    r'^tcp: Connection to tcp://[^\r\n]+ failed: '
    r'(?:Connection refused|Connection reset by peer|Connection timed out|'
    r'Network is unreachable|No route to host|Error number -138 occurred)$',
    caseSensitive: false,
  );

  static NativePrefetchFailure? fromMessage(String message) {
    if (_premature.hasMatch(message)) {
      return const NativePrefetchFailure._(prematureEnd: true);
    }
    final http = _http.firstMatch(message);
    if (http != null) {
      return NativePrefetchFailure._(httpStatus: int.parse(http[1]!));
    }
    // Verified by the Windows native fixture on 2026-10-13: the pinned
    // FFmpeg build reports a refused TCP connection as errno -138.
    if (_tcp.hasMatch(message)) return const NativePrefetchFailure._();
    return null;
  }

  bool canRecover({
    required bool networkSource,
    required bool reconnectConfigured,
    required bool playing,
    required Duration bufferedAhead,
  }) =>
      networkSource &&
      reconnectConfigured &&
      playing &&
      bufferedAhead > const Duration(seconds: 5);
}
