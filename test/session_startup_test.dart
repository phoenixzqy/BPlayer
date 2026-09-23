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

import 'support/app_fixture.dart';
import 'support/fakes.dart';

String get savedSession => jsonEncode({
  'cookies': ['SESSDATA=fixture-only; Domain=.bilibili.com; Path=/; Secure'],
});

class _HeldClearVault extends MemoryVault {
  final clearing = Completer<void>();
  final release = Completer<void>();
  @override
  Future<void> clear() async {
    clearing.complete();
    await release.future;
    await super.clear();
  }
}

class _ObservedApi extends BilibiliApi {
  _ObservedApi(super.dio);
  final polled = Completer<void>();
  @override
  Map<String, dynamic> data(
    Response<dynamic> response, {
    bool allowAnonymous = false,
    bool allowEmptyData = false,
  }) {
    final result = super.data(
      response,
      allowAnonymous: allowAnonymous,
      allowEmptyData: allowEmptyData,
    );
    if (response.requestOptions.uri.path.endsWith('/poll')) polled.complete();
    return result;
  }
}

void main() {
  test(
    'logout defeats a QR confirmation waiting for verified account identity',
    () async {
      final vault = MemoryVault();
      final http = Dio();
      addTearDown(() => http.close(force: true));
      final validating = Completer<void>();
      final release = Completer<void>();
      http.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) async {
            final nav = request.uri.path.endsWith('/nav');
            if (nav) {
              validating.complete();
              await release.future;
            }
            handler.resolve(
              Response(
                requestOptions: request,
                data: {
                  'code': 0,
                  'data': nav ? {'isLogin': true, 'mid': 456} : {'code': 0},
                },
                headers: Headers.fromMap({
                  'set-cookie': [
                    'SESSDATA=fixture; Domain=.bilibili.com; Path=/; Secure',
                  ],
                }),
              ),
            );
          },
        ),
      );
      final gateway = BilibiliSession(BilibiliApi(http), vault);
      final polling = gateway.poll('fixture-key');
      final cancelled = expectLater(polling, throwsA(isA<AppFailure>()));
      await validating.future;
      await gateway.logout();
      release.complete();
      await cancelled;
      expect(gateway.accountId, isNull);
      expect(vault.value, isNull);
      expect(gateway.api.cookieValue('SESSDATA'), isNull);
    },
  );

  for (final mid in [null, 0, -1, '123', '../123', 1.5]) {
    test(
      'unverified nav owner $mid cannot select an account workspace',
      () async {
        final vault = MemoryVault()..value = savedSession;
        final dio = Dio();
        addTearDown(() => dio.close(force: true));
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) => handler.resolve(
              Response(
                requestOptions: request,
                data: {
                  'code': 0,
                  'data': {'isLogin': true, 'mid': mid},
                },
              ),
            ),
          ),
        );
        final gateway = BilibiliSession(BilibiliApi(dio), vault);
        await expectLater(gateway.restore(), throwsA(isA<AppFailure>()));
        expect(gateway.accountId, isNull);
      },
    );
  }

  test('malformed nav owner keeps the verified account signed in', () async {
    final vault = MemoryVault()..value = savedSession;
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    Object? owner = 123;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) => handler.resolve(
          Response(
            requestOptions: request,
            data: {
              'code': 0,
              'data': {'isLogin': true, 'mid': owner},
            },
          ),
        ),
      ),
    );
    final gateway = BilibiliSession(BilibiliApi(dio), vault);
    expect(await gateway.restore(), LoginState.signedIn);
    expect(gateway.accountId, '123');
    owner = null;
    await expectLater(gateway.maintain(), throwsA(isA<AppFailure>()));
    expect(
      gateway.accountId,
      '123',
      reason: 'A protocol failure is not a confirmed sign-out',
    );
    expect(gateway.api.cookieValue('SESSDATA'), isNotNull);
  });

  test('restoration waits for logout to remove old credentials', () async {
    final vault = _HeldClearVault()..value = savedSession;
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    var requests = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (r, handler) {
          requests++;
          handler.resolve(
            Response(
              requestOptions: r,
              data: {
                'code': 0,
                'data': {'isLogin': true, 'mid': 123},
              },
            ),
          );
        },
      ),
    );
    final session = BilibiliSession(BilibiliApi(dio), vault);
    final loggingOut = session.logout();
    await vault.clearing.future;
    final restoring = session.restore();
    await Future<void>.delayed(Duration.zero);
    vault.release.complete();
    await loggingOut;
    expect(await restoring, LoginState.signedOut);
    expect(requests, 0);
    expect(session.api.cookieValue('SESSDATA'), isNull);
  });

  test('a delayed logout cannot erase a newer QR login', () async {
    final vault = _HeldClearVault()..value = savedSession;
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (r, handler) {
          final generating = r.uri.path.endsWith('/generate');
          handler.resolve(
            Response(
              requestOptions: r,
              data: {
                'code': 0,
                'data': generating
                    ? {
                        'url': 'https://account.bilibili.com/fixture',
                        'qrcode_key': 'new',
                      }
                    : r.uri.path.endsWith('/nav')
                    ? {'isLogin': true, 'mid': 123}
                    : {'code': 0, 'refresh_token': 'new-refresh'},
              },
              headers: Headers.fromMap({
                'set-cookie': [
                  'SESSDATA=new-session; Domain=.bilibili.com; Path=/; Secure',
                ],
              }),
            ),
          );
        },
      ),
    );
    final api = _ObservedApi(dio);
    final session = BilibiliSession(api, vault);
    final loggingOut = session.logout();
    await vault.clearing.future;
    await session.generate();
    final signingIn = session.poll('new');
    await api.polled.future;
    await Future<void>.delayed(Duration.zero);
    vault.release.complete();
    await loggingOut;
    expect(await signingIn, LoginState.signedIn);
    expect(jsonDecode(vault.value!)['refresh_token'], 'new-refresh');
    expect(session.api.cookieValue('SESSDATA'), 'new-session');
  });

  testWidgets(
    'injected workspace restores login without blocking its library',
    (tester) async {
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
                  'data': {'isLogin': true, 'mid': 123},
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
    },
  );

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
