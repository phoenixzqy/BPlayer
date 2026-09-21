import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:pointycastle/export.dart' as pc;

import '../../core/models.dart';
import 'bilibili_api.dart';

// Community web protocol, checked 2026-09-21; not an Open Platform contract.
Future<String> bilibiliCorrespondPath(int timestamp) => Isolate.run(() {
  const modulus =
      'y4HdjgJHBlbaBN04VERG4qNBIFHP6a3GozCl75AihQloSWCXC5HDNgyinEnhaQ_4-gaMud_GF50elYXLlCToR9se9Z8z433U3KjM-3Yx7ptKkmQNAMggQwAVKgq3zYAoidNEWuxpkY_mAitTSRLnsJW-NCTa0bqBFF6Wm1MxgfE';
  final n = BigInt.parse(
    base64Url
        .decode(base64Url.normalize(modulus))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(),
    radix: 16,
  );
  final cipher = pc.OAEPEncoding.withSHA256(pc.RSAEngine())
    ..init(
      true,
      pc.PublicKeyParameter<pc.RSAPublicKey>(
        pc.RSAPublicKey(n, BigInt.from(65537)),
      ),
    );
  return cipher
      .process(Uint8List.fromList(utf8.encode('refresh_$timestamp')))
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join()
      .padLeft(256, '0');
});

class RefreshedBilibiliCookies {
  const RefreshedBilibiliCookies(this.cookies, this.refreshToken);
  final List<String> cookies;
  final String refreshToken;
}

class BilibiliCookieRefresh {
  BilibiliCookieRefresh(
    this.api, {
    Future<String> Function(int)? correspondPath,
  }) : _correspondPath = correspondPath ?? bilibiliCorrespondPath;
  final BilibiliApi api;
  final Future<String> Function(int) _correspondPath;
  CancelToken _cancel = CancelToken();
  void begin() {
    if (_cancel.isCancelled) _cancel = CancelToken();
  }

  void cancel() => _cancel.cancel();

  String get _csrf {
    final value = api.cookieValue('bili_jct');
    if (value == null || value.isEmpty) {
      throw const AppFailure.localized(MessageKey.sessionExpired);
    }
    return value;
  }

  Future<RefreshedBilibiliCookies?> refresh(String oldToken) async {
    final info = await api.get(
      '/x/passport-login/web/cookie/info',
      passport: true,
      query: {'csrf': _csrf},
      cancelToken: _cancel,
    );
    if (info['refresh'] == false) return null;
    final timestamp = info['timestamp'];
    if (info['refresh'] != true || timestamp is! int || timestamp <= 0) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final path = await _correspondPath(timestamp);
    if (!RegExp(r'^[0-9a-f]{256}$').hasMatch(path)) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final uri = Uri.https('www.bilibili.com', '/correspond/1/$path');
    final String html;
    try {
      final response = await api.dio.getUri<ResponseBody>(
        uri,
        cancelToken: _cancel,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          receiveTimeout: const Duration(seconds: 20),
          headers: {
            'Cookie': api.cookieHeader(uri),
            'User-Agent': BilibiliApi.userAgent,
            'Referer': 'https://www.bilibili.com/',
          },
        ),
      );
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.data!.stream) {
        if (bytes.length + chunk.length > 65536) {
          throw const AppFailure.localized(MessageKey.unexpectedResponse);
        }
        bytes.add(chunk);
      }
      html = utf8.decode(bytes.takeBytes());
    } on DioException {
      throw const AppFailure.localized(MessageKey.networkFailed);
    } on FormatException {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final refreshCsrf = RegExp(
      r'''<div\s+id=["']1-name["']\s*>([a-zA-Z0-9_-]{1,256})</div>''',
    ).firstMatch(html)?.group(1);
    if (refreshCsrf == null) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final response = await api.request(
      '/x/passport-login/web/cookie/refresh',
      passport: true,
      method: 'POST',
      cancelToken: _cancel,
      body: {
        'csrf': _csrf,
        'refresh_csrf': refreshCsrf,
        'source': 'main_web',
        'refresh_token': oldToken,
      },
    );
    final data = api.data(response);
    final token = data['refresh_token'];
    final cookies = response.headers['set-cookie'] ?? [];
    final check = BilibiliApi(api.dio)..restoreCookies(cookies);
    if (token is! String ||
        token.isEmpty ||
        token.length > 16384 ||
        check.cookieValue('SESSDATA') == null ||
        check.cookieValue('bili_jct') == null) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    return RefreshedBilibiliCookies(List.of(cookies), token);
  }

  Future<void> confirm(String oldToken) async {
    api.data(
      await api.request(
        '/x/passport-login/web/confirm/refresh',
        passport: true,
        method: 'POST',
        cancelToken: _cancel,
        body: {'csrf': _csrf, 'refresh_token': oldToken},
      ),
      allowEmptyData: true,
    );
  }
}
