// Explicit opt-in probe; not named *_test.dart so ordinary tests stay offline.
import 'dart:convert';

import 'package:bplayer/core/session.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

class _ProbeVault implements SessionVault {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> clear() async {}
  @override
  Future<void> write(String value) async =>
      throw StateError('The anonymous probe must never accept credentials.');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('live anonymous QR generation and waiting state', (_) async {
    final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 15)));
    addTearDown(() => dio.close(force: true));
    final session = BilibiliSession(BilibiliApi(dio), _ProbeVault());
    final challenge = await session.generate();
    final uri = Uri.parse(challenge.url);
    expect(uri.scheme, 'https');
    expect({
      'passport.bilibili.com',
      'account.bilibili.com',
    }, contains(uri.host));
    expect(await session.poll(challenge.key), LoginState.waiting);
    // Never emit the QR URL/key, cookies, response body, or signed-in identity.
    debugPrint(
      'BPLAYER_QR_EVIDENCE ${jsonEncode({'host': uri.host, 'path': uri.path, 'state': 'waiting'})}',
    );
  });
}
