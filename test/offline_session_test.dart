import 'dart:convert';

import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  test('offline startup requires a verified owner', () async {
    final vault = MemoryVault()
      ..value = jsonEncode({
        'cookies': ['SESSDATA=fixture; Domain=.bilibili.com; Path=/; Secure'],
      });
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    int? code;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (code == null) {
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.connectionTimeout,
              ),
            );
            return;
          }
          handler.resolve(
            Response(
              requestOptions: options,
              data: {
                'code': code,
                'data': {'isLogin': code == 0, 'mid': 123},
              },
            ),
          );
        },
      ),
    );
    Future<SessionController> start() async {
      final session = SessionController(
        BilibiliSession(BilibiliApi(dio), vault),
      );
      addTearDown(session.dispose);
      await session.maintain();
      return session;
    }

    expect((await start()).accountId, isNull);
    code = 0;
    expect((await start()).accountId, '123');
    code = null;
    final offline = await start();
    expect(offline.accountId, '123');
    expect(offline.statusMessage?.key, MessageKey.networkFailed);
    code = -503;
    expect((await start()).accountId, '123');
    code = -101;
    final stored = vault.value;
    final probe = BilibiliSession(BilibiliApi(dio), vault);
    expect(await probe.restore(), LoginState.expired);
    expect(probe.accountId, isNull);
    expect(vault.value, stored);
    expect((await start()).state, LoginState.expired);
    code = null;
    expect((await start()).accountId, isNull);
  });
}
