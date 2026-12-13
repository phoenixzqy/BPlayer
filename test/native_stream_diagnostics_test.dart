import 'package:bplayer/core/diagnostics.dart';
import 'package:bplayer/infrastructure/playback/native_stream_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a rejected CDN request does not claim a native reconnect', () {
    final now = DateTime.utc(2026, 11, 30);
    final source = NativeStreamDiagnostics(
      Uri.parse(
        'https://edge.mcdn.bilivideo.com/private.m4s?token=secret&'
        'deadline=${now.millisecondsSinceEpoch ~/ 1000 - 4}',
      ),
    );
    final event = source.warning(
      'HTTP error 403 Forbidden',
      stage: DiagnosticStage.open,
      now: now,
      position: Duration.zero,
      bufferedAhead: Duration.zero,
    )!;
    expect(event.phase, DiagnosticPhase.httpResponse);
    expect(event.httpStatus, 403);
    expect(event.stage, DiagnosticStage.open);
    expect(event.cdn, DiagnosticCdn.bilibiliMcdn);
    expect(event.secondsUntilExpiry, -4);
    expect(event.toJson(now).toString(), isNot(contains('secret')));
    expect(event.toJson(now).toString(), isNot(contains('private.m4s')));
  });

  test('reconnect warnings and premature EOF are distinguishable', () {
    final now = DateTime.utc(2026, 11, 30);
    final source = NativeStreamDiagnostics(
      Uri.parse('https://notbilivideo.com/audio?deadline=123&deadline=456'),
    );
    DiagnosticEvent event(String warning) => source.warning(
      warning,
      stage: DiagnosticStage.playback,
      now: now,
      position: const Duration(minutes: 30),
      bufferedAhead: const Duration(seconds: 18),
    )!;
    final reconnect = event('Will reconnect at 1024 in 2 second(s)');
    expect(reconnect.phase, DiagnosticPhase.nativeReconnectScheduled);
    expect(reconnect.byteOffset, 1024);
    expect(reconnect.delay, const Duration(seconds: 2));
    expect(reconnect.bufferedAhead, const Duration(seconds: 18));
    expect(reconnect.cdn, DiagnosticCdn.other);
    expect(reconnect.secondsUntilExpiry, isNull);
    expect(
      event('Stream ends prematurely at 512, should be 4096').phase,
      DiagnosticPhase.prematureEnd,
    );
  });
}
