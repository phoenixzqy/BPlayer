import 'dart:convert';
import 'dart:io';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/backup/browser_oauth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'desktop OAuth validates state and releases its loopback port',
    () async {
      late Uri callback;
      final client = HttpClient();
      addTearDown(client.close);
      final auth = BrowserOAuth(
        launch: (url) async {
          final invalid = await client.getUrl(
            callback.replace(
              queryParameters: {'state': 'wrong', 'code': 'untrusted'},
            ),
          );
          await (await invalid.close()).drain<void>();
          final valid = await client.getUrl(
            callback.replace(
              queryParameters: {'state': 'expected', 'code': 'authorized'},
            ),
          );
          final response = await valid.close();
          expect(response.headers.value('cache-control'), 'no-store');
          final html = await utf8.decoder.bind(response).join();
          expect(html, isNot(contains('authorized')));
          return true;
        },
      );
      final uri = await auth.authorize(
        provider: 'oneDrive',
        port: 0,
        state: 'expected',
        completedText: 'Return to app',
        authorization: (redirect) {
          callback = redirect;
          return Uri.https('login.microsoftonline.com', '/unused-test');
        },
      );
      expect(uri.queryParameters['code'], 'authorized');
      final rebound = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        callback.port,
      );
      await rebound.close(force: true);
    },
  );

  test(
    'Baidu fragment bridge accepts only same-origin POST with matching state',
    () async {
      late Uri callback;
      final client = HttpClient();
      addTearDown(client.close);
      final auth = BrowserOAuth(
        launch: (_) async {
          final denied = await client.postUrl(callback);
          denied.headers.set('Origin', 'https://evil.example');
          denied.write('state=expected&access_token=bad');
          final response = await denied.close();
          expect(response.statusCode, 400);
          await response.drain<void>();
          final accepted = await client.postUrl(callback);
          accepted.headers.set('Origin', callback.origin);
          accepted.write(
            'state=expected&access_token=authorized&expires_in=3600',
          );
          await (await accepted.close()).drain<void>();
          return true;
        },
      );
      final uri = await auth.authorize(
        provider: 'baidu',
        port: 0,
        state: 'expected',
        completedText: 'Return',
        authorization: (redirect) {
          callback = redirect;
          return Uri.https('openapi.baidu.com', '/unused-test');
        },
      );
      expect(Uri.splitQueryString(uri.fragment)['access_token'], 'authorized');
    },
  );

  test(
    'cancel during browser launch returns an explicit failure without leaked listener',
    () async {
      late BrowserOAuth auth;
      auth = BrowserOAuth(
        launch: (_) async {
          auth.cancel();
          await Future<void>.delayed(Duration.zero);
          return true;
        },
      );
      await expectLater(
        auth.authorize(
          provider: 'google',
          port: 0,
          state: 'expected',
          completedText: 'Return',
          authorization: (_) =>
              Uri.https('accounts.google.com', '/unused-test'),
        ),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.presentation.key,
            'key',
            MessageKey.backupCancelled,
          ),
        ),
      );
    },
  );

  test(
    'launch failure is visible, including before callback is awaited',
    () async {
      final auth = BrowserOAuth(
        launch: (_) async => throw const SocketException('test'),
      );
      await expectLater(
        auth.authorize(
          provider: 'google',
          port: 0,
          state: 'expected',
          completedText: 'Return',
          authorization: (_) =>
              Uri.https('accounts.google.com', '/unused-test'),
        ),
        throwsA(isA<AppFailure>()),
      );
    },
  );
}
