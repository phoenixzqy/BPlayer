import 'dart:async';
import 'dart:convert';

import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/session.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'responsive_widget_test.dart' show fixture;
import 'support/fakes.dart';

String get savedSession => jsonEncode({
  'cookies': ['SESSDATA=fixture-only; Domain=.bilibili.com; Path=/; Secure'],
});

void main() {
  testWidgets('first frame restores saved login without blocking the library', (
    tester,
  ) async {
    final services = fixture();
    final gateway = services.session.gateway as BilibiliSession;
    await gateway.vault.write(savedSession);
    final response = Completer<void>();
    var requests = 0;
    gateway.api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          requests++;
          await response.future;
          handler.resolve(
            Response(
              requestOptions: options,
              data: {
                'code': 0,
                'data': {'isLogin': true},
              },
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(BPlayerApp(services: services));
    await tester.pump();
    expect(find.text('A little space to listen.'), findsOneWidget);
    for (var i = 0; i < 10 && requests == 0; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(requests, 1);
    response.complete();
    await tester.pumpAndSettle();
    expect(services.session.state, LoginState.signedIn);
    await services.settings.setLanguage('zh');
    await tester.pumpAndSettle();
    expect(requests, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });

  test(
    'temporary validation failure does not discard stored account cookies',
    () async {
      final vault = MemoryVault();
      await vault.write(savedSession);
      final dio = Dio();
      final api = BilibiliApi(dio);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.connectionTimeout,
            ),
          ),
        ),
      );
      final session = BilibiliSession(api, vault);
      await expectLater(session.restore(), throwsA(isA<AppFailure>()));
      expect(api.cookieHeader(Uri.https('api.bilibili.com', '/')), isNotEmpty);
      expect(await vault.read(), savedSession);
      dio.close(force: true);
    },
  );

  test(
    'explicit signed-out response still clears in-memory credentials',
    () async {
      final vault = MemoryVault();
      await vault.write(savedSession);
      final dio = Dio();
      final api = BilibiliApi(dio);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response(
              requestOptions: options,
              data: {
                'code': -101,
                'data': {'isLogin': false},
              },
            ),
          ),
        ),
      );
      expect(await BilibiliSession(api, vault).restore(), LoginState.expired);
      expect(api.cookieHeader(Uri.https('api.bilibili.com', '/')), isEmpty);
      expect(await vault.read(), savedSession);
      dio.close(force: true);
    },
  );

  test('startup validation cannot clear a replacement QR session', () async {
    final vault = MemoryVault();
    await vault.write(savedSession);
    final dio = Dio();
    final api = BilibiliApi(dio);
    final navStarted = Completer<void>();
    final releaseNav = Completer<void>();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.uri.path.endsWith('/nav')) {
            navStarted.complete();
            await releaseNav.future;
            handler.resolve(
              Response(
                requestOptions: options,
                data: {
                  'code': -101,
                  'data': {'isLogin': false},
                },
              ),
            );
          } else {
            handler.resolve(
              Response(
                requestOptions: options,
                data: {
                  'code': 0,
                  'data': {
                    'url': 'https://account.bilibili.com/fixture',
                    'qrcode_key': 'fixture-key',
                  },
                },
              ),
            );
          }
        },
      ),
    );
    final session = BilibiliSession(api, vault);
    final restoring = session.restore();
    await navStarted.future;
    await session.generate();
    api.restoreCookies([
      'SESSDATA=replacement-fixture; Domain=.bilibili.com; Path=/; Secure',
    ]);
    releaseNav.complete();
    await restoring;
    expect(
      api.cookieHeader(Uri.https('api.bilibili.com', '/')),
      'SESSDATA=replacement-fixture',
    );
    dio.close(force: true);
  });
}
