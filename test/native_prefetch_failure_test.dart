import 'package:bplayer/infrastructure/playback/native_prefetch_failure.dart';
import 'package:flutter_test/flutter_test.dart';

bool retainsBuffer(
  String message, {
  bool networkSource = true,
  bool reconnectConfigured = true,
  bool playing = true,
  Duration bufferedAhead = const Duration(seconds: 60),
}) =>
    NativePrefetchFailure.fromMessage(message)?.canRecover(
      networkSource: networkSource,
      reconnectConfigured: reconnectConfigured,
      playing: playing,
      bufferedAhead: bufferedAhead,
    ) ??
    false;

void main() {
  const refused =
      'tcp: Connection to tcp://127.0.0.1:1234 failed: Connection refused';

  test('buffered native reconnect owns known transient transport failures', () {
    for (final message in [
      refused,
      'tcp: Connection to tcp://127.0.0.1:1234 failed: Error number -138 occurred',
      'tcp: Connection to tcp://127.0.0.1:1234 failed: Connection timed out',
      'tcp: Connection to tcp://127.0.0.1:1234 failed: Connection reset by peer',
      'tcp: Connection to tcp://127.0.0.1:1234 failed: Network is unreachable',
      'tcp: Connection to tcp://127.0.0.1:1234 failed: No route to host',
      'HTTP error 503',
      'Stream ends prematurely at 100, should be 200',
    ]) {
      expect(retainsBuffer(message), isTrue, reason: message);
    }
  });

  test('codec, account restrictions and unknown failures remain terminal', () {
    for (final message in [
      'Decoder failed',
      'Failed to initialize decoder',
      'HTTP error 401',
      'HTTP error 403',
      'HTTP error 412',
      'HTTP error 429',
      'tcp: Connection to tcp://127.0.0.1:1234 failed: Permission denied',
      'tcp: Connection to tcp://127.0.0.1:1234 failed: Error number -999 occurred',
      'Decoder failed: Connection refused',
      '$refused; HTTP error 401',
    ]) {
      expect(retainsBuffer(message), isFalse, reason: message);
    }
  });

  test('unusable buffer or disabled native reconnect returns ownership', () {
    expect(retainsBuffer(refused, bufferedAhead: Duration.zero), isFalse);
    expect(
      retainsBuffer(refused, bufferedAhead: const Duration(seconds: 5)),
      isFalse,
    );
    expect(retainsBuffer(refused, playing: false), isFalse);
    expect(retainsBuffer(refused, networkSource: false), isFalse);
    expect(retainsBuffer(refused, reconnectConfigured: false), isFalse);
    expect(
      retainsBuffer(refused, bufferedAhead: const Duration(seconds: 6)),
      isTrue,
    );
  });

  test(
    'recovery diagnostics retain status and premature-end classification',
    () {
      expect(
        NativePrefetchFailure.fromMessage('HTTP error 503')!.httpStatus,
        503,
      );
      expect(
        NativePrefetchFailure.fromMessage(
          'Stream ends prematurely at 100, should be 200',
        )!.prematureEnd,
        isTrue,
      );
    },
  );
}
