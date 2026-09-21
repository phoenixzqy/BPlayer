import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:app_links/app_links.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models.dart';

String oauthRandom() => base64UrlEncode(
  List<int>.generate(32, (_) => Random.secure().nextInt(256)),
).replaceAll('=', '');

class BrowserOAuth {
  BrowserOAuth({Future<bool> Function(Uri)? launch})
    : _launch = launch ?? _launchBrowser;
  final Future<bool> Function(Uri) _launch;
  static Future<bool> _launchBrowser(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);
  Completer<Uri>? _pending;
  void cancel() {
    final pending = _pending;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(
        const AppFailure.localized(MessageKey.backupCancelled),
      );
    }
  }

  Future<Uri> authorize({
    required String provider,
    required Uri Function(Uri redirect) authorization,
    required String state,
    required String completedText,
    int port = 43827,
  }) async {
    final completer = Completer<Uri>();
    _pending = completer;
    // Observe early cancellation even while binding or launching the browser.
    // Re-throw the captured failure after cleanup, rather than losing it.
    final response = completer.future.then<({Uri? uri, Object? error})>(
      (uri) => (uri: uri, error: null),
      onError: (Object error) => (uri: null, error: error),
    );
    final timer = Timer(const Duration(minutes: 5), () {
      if (!completer.isCompleted) {
        completer.completeError(
          const AppFailure.localized(MessageKey.cloudSessionExpired),
        );
      }
    });
    HttpServer? server;
    StreamSubscription<Uri>? links;
    final desktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    var redirect = desktop
        ? Uri.parse('http://127.0.0.1:$port/oauth/$provider')
        : Uri.parse('bplayer-backup://oauth/$provider');
    void receive(Uri uri) {
      if (uri.scheme != redirect.scheme ||
          uri.host != redirect.host ||
          uri.port != redirect.port ||
          uri.path != redirect.path ||
          completer.isCompleted) {
        return;
      }
      final values = uri.fragment.isEmpty
          ? uri.queryParameters
          : Uri.splitQueryString(uri.fragment);
      if (values['state'] != state) return;
      if (values.containsKey('error')) {
        completer.completeError(
          const AppFailure.localized(MessageKey.cloudAuthorizationFailed),
        );
      } else {
        completer.complete(uri);
      }
    }

    try {
      if (desktop) {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
        redirect = redirect.replace(port: server.port);
        server.idleTimeout = const Duration(seconds: 10);
        server.listen((request) async {
          Uri? received;
          try {
            request.response.headers
              ..set('Cache-Control', 'no-store')
              ..set('Referrer-Policy', 'no-referrer')
              ..set('X-Content-Type-Options', 'nosniff');
            if (request.uri.path != redirect.path ||
                request.headers.value('host') !=
                    '${redirect.host}:${redirect.port}') {
              request.response.statusCode = 404;
            } else if (request.method == 'GET') {
              received = redirect.replace(query: request.uri.query);
              // Implicit OAuth returns a fragment, which HTTP never sends.
              // Only this one-use loopback page forwards it, without persistence.
              final nonce = oauthRandom();
              request.response.headers
                ..contentType = ContentType.html
                ..set(
                  'Content-Security-Policy',
                  "default-src 'none'; script-src 'nonce-$nonce'; connect-src 'self'; frame-ancestors 'none'",
                );
              request.response.write(
                '<!doctype html><meta charset="utf-8">'
                '<p>${const HtmlEscape().convert(completedText)}</p>'
                '<script nonce="$nonce">'
                "if(location.hash){const h=location.hash.substring(1);"
                "history.replaceState(null,'',location.pathname);"
                "fetch(location.pathname,{method:'POST',headers:{'Content-Type':'text/plain'},body:h});}"
                '</script>',
              );
            } else if (request.method == 'POST' &&
                request.headers.value('origin') == redirect.origin) {
              final bytes = <int>[];
              await for (final chunk in request) {
                if (bytes.length + chunk.length > 16384) {
                  throw const FormatException();
                }
                bytes.addAll(chunk);
              }
              received = redirect.replace(fragment: utf8.decode(bytes));
            } else {
              request.response.statusCode = 400;
            }
            await request.response.close();
            if (received != null) receive(received);
          } catch (error) {
            if (!completer.isCompleted) {
              completer.completeError(
                const AppFailure.localized(MessageKey.cloudAuthorizationFailed),
              );
            }
          }
        });
      } else {
        links = AppLinks().uriLinkStream.listen(
          receive,
          onError: (Object error) {
            if (!completer.isCompleted) {
              completer.completeError(
                const AppFailure.localized(MessageKey.cloudAuthorizationFailed),
              );
            }
          },
        );
      }
      if (!await _launch(authorization(redirect))) {
        cancel();
      }
    } catch (error) {
      if (!completer.isCompleted) {
        completer.completeError(
          const AppFailure.localized(MessageKey.cloudAuthorizationFailed),
        );
      }
    }
    try {
      final result = await response;
      if (result.error != null) throw result.error!;
      return result.uri!;
    } finally {
      timer.cancel();
      _pending = null;
      await links?.cancel();
      await server?.close(force: true);
    }
  }
}
