import 'dart:async';
import 'dart:io';

import 'package:bplayer/core/media.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_stream_probe.dart';
import 'package:bplayer/infrastructure/storage/download_transport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('custom HTTPS transport sends a TLS handshake, not HTTP', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final firstPacket = server.first.then((socket) async {
      final prefix = <int>[];
      try {
        await for (final bytes in socket) {
          prefix.addAll(bytes.take(3 - prefix.length));
          if (prefix.length == 3) break;
        }
        return prefix;
      } finally {
        socket.destroy();
      }
    });
    final result = await probeStreamRange(
      downloadHttpClient(const Duration(seconds: 2), allowLoopbackHttp: false),
      Uri.https('127.0.0.1:${server.port}', '/fixture'),
      const {},
      Completer<void>().future,
    );
    final prefix = await firstPacket.timeout(const Duration(seconds: 3));
    expect(prefix.take(2), orderedEquals([0x16, 0x03]));
    expect(result.httpStatus, isNull);
    expect(result.failure, StreamProbeFailure.tls);
  });
}
