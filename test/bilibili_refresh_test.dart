import 'dart:async';
import 'dart:convert';

import 'package:bplayer/core/session.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_cookie_refresh.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

List<String> _cookies(String version) => [
  'SESSDATA=$version-session; Domain=.bilibili.com; Path=/; Secure',
  'bili_jct=$version-csrf; Domain=.bilibili.com; Path=/; Secure',
];

void main() {
  late MemoryVault vault;
  late Dio dio;
  late BilibiliApi api;
  late BilibiliSession session;
  late DateTime now;
  late List<String> paths;
  var refreshNeeded = true;
  var failConfirm = false;
  void install() {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (r, handler) {
          paths.add(r.uri.path);
          Object? data;
          Headers? headers;
          if (r.uri.path.endsWith('/nav')) {
            data = {
              'code': 0,
              'data': {'isLogin': true, 'mid': 123},
            };
          } else if (r.uri.path.endsWith('/cookie/info')) {
            data = {
              'code': 0,
              'data': {
                'refresh': refreshNeeded,
                'timestamp': now.millisecondsSinceEpoch,
              },
            };
          } else if (r.uri.path.startsWith('/correspond/1/')) {
            expect(r.uri.host, 'www.bilibili.com');
            expect(r.headers['Cookie'], contains('SESSDATA=old-session'));
            data = ResponseBody.fromString(
              '<div id="1-name">csrf-challenge</div>',
              200,
            );
          } else if (r.uri.path.endsWith('/cookie/refresh')) {
            expect(r.method, 'POST');
            expect(r.data, {
              'csrf': 'old-csrf',
              'refresh_csrf': 'csrf-challenge',
              'source': 'main_web',
              'refresh_token': 'old-refresh',
            });
            data = {
              'code': 0,
              'data': {'refresh_token': 'new-refresh'},
            };
            headers = Headers.fromMap({'set-cookie': _cookies('new')});
          } else if (r.uri.path.endsWith('/confirm/refresh')) {
            expect(r.data, {
              'csrf': 'new-csrf',
              'refresh_token': 'old-refresh',
            });
            expect(r.headers['Cookie'], contains('SESSDATA=new-session'));
            final saved = jsonDecode(vault.value!) as Map;
            expect(
              saved['refresh_token'],
              'new-refresh',
              reason: 'Persist replacement before invalidating old session',
            );
            expect(saved['pending_confirmation'], 'old-refresh');
            if (failConfirm) {
              handler.reject(
                DioException(
                  requestOptions: r,
                  type: DioExceptionType.connectionTimeout,
                ),
              );
              return;
            }
            data = {'code': 0};
          } else {
            fail('Unexpected request ${r.uri.path}');
          }
          handler.resolve(
            Response(requestOptions: r, data: data, headers: headers),
          );
        },
      ),
    );
  }

  setUp(() {
    now = DateTime.utc(2026, 9, 21);
    paths = [];
    refreshNeeded = true;
    failConfirm = false;
    vault = MemoryVault()
      ..value = jsonEncode({
        'cookies': _cookies('old'),
        'refresh_token': 'old-refresh',
      });
    dio = Dio();
    api = BilibiliApi(dio);
    session = BilibiliSession(
      api,
      vault,
      now: () => now,
      refresh: BilibiliCookieRefresh(
        api,
        correspondPath: (_) async => List.filled(256, 'a').join(),
      ),
    );
    install();
  });
  tearDown(() => dio.close(force: true));

  test(
    'daily refresh checks rotate securely and avoid unnecessary repeated refresh',
    () async {
      expect(await session.maintain(), LoginState.signedIn);
      expect(paths.map((p) => p.split('/').last), [
        'nav',
        'info',
        List.filled(256, 'a').join(),
        'refresh',
        'refresh',
      ]);
      final saved = jsonDecode(vault.value!) as Map;
      expect(saved['pending_confirmation'], isNull);
      expect(saved['cookies'], _cookies('new'));
      paths.clear();
      expect(await session.maintain(), LoginState.signedIn);
      expect(paths, ['/x/web-interface/nav']);
    },
  );

  test(
    'refresh false records daily eligibility check across restart',
    () async {
      refreshNeeded = false;
      await Future.wait([session.maintain(), session.maintain()]);
      expect(paths.where((p) => p.endsWith('/cookie/info')), hasLength(1));
      paths.clear();
      final restarted = BilibiliSession(api, vault, now: () => now);
      await restarted.maintain();
      expect(paths, ['/x/web-interface/nav']);
      now = now.add(const Duration(days: 1));
      await restarted.maintain();
      expect(paths.where((p) => p.endsWith('/cookie/info')), hasLength(1));
    },
  );

  test(
    'confirmation failure retains new session and resumes after restart',
    () async {
      failConfirm = true;
      await expectLater(
        session.maintain(),
        throwsA(isA<SessionMaintenanceFailure>()),
      );
      expect(api.cookieValue('SESSDATA'), 'new-session');
      expect(
        (jsonDecode(vault.value!) as Map)['pending_confirmation'],
        'old-refresh',
      );
      failConfirm = false;
      paths.clear();
      final restarted = BilibiliSession(api, vault, now: () => now);
      expect(await restarted.maintain(), LoginState.signedIn);
      expect(paths, [
        '/x/web-interface/nav',
        '/x/passport-login/web/confirm/refresh',
      ]);
      expect((jsonDecode(vault.value!) as Map)['pending_confirmation'], isNull);
    },
  );

  test('read-only restore never checks or rotates credentials', () async {
    final original = vault.value;
    expect(await session.restore(), LoginState.signedIn);
    expect(paths, ['/x/web-interface/nav']);
    expect(vault.value, original);
  });

  test(
    'logout during eligibility request cannot write or continue rotation',
    () async {
      dio.interceptors.clear();
      final started = Completer<void>();
      final release = Completer<void>();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (r, handler) async {
            if (r.uri.path.endsWith('/cookie/info')) {
              started.complete();
              await release.future;
            }
            handler.resolve(
              Response(
                requestOptions: r,
                data: {
                  'code': 0,
                  'data': r.uri.path.endsWith('/nav')
                      ? {'isLogin': true, 'mid': 123}
                      : {'refresh': false},
                },
              ),
            );
          },
        ),
      );
      final maintaining = session.maintain();
      await started.future;
      await session.logout();
      release.complete();
      await maintaining;
      expect(vault.value, isNull);
      expect(api.cookieValue('SESSDATA'), isNull);
    },
  );

  test('cookie allowlist grants only the exact bounded correspond route', () {
    api.restoreCookies(_cookies('old'));
    final path = List.filled(256, 'a').join();
    expect(
      api.cookieHeader(Uri.https('www.bilibili.com', '/correspond/1/$path')),
      isNotEmpty,
    );
    for (final uri in [
      Uri.https('www.bilibili.com', '/'),
      Uri.https('www.bilibili.com', '/correspond/1/invalid'),
      Uri.parse('https://www.bilibili.com:444/correspond/1/$path'),
      Uri.parse('https://user@www.bilibili.com/correspond/1/$path'),
    ]) {
      expect(api.cookieHeader(uri), isEmpty);
    }
  });

  test(
    'RSA correspondence encryption produces randomized 1024-bit ciphertext',
    () async {
      final a = await bilibiliCorrespondPath(now.millisecondsSinceEpoch);
      final b = await bilibiliCorrespondPath(now.millisecondsSinceEpoch);
      expect(a, matches(RegExp(r'^[a-f0-9]{256}$')));
      expect(b, isNot(a));
    },
  );
}
