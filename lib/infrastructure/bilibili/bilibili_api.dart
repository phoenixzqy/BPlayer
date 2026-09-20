import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../core/models.dart';

abstract interface class SessionVault {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}

class SecureSessionVault implements SessionVault {
  SecureSessionVault({this.key = 'bplayer.bilibili.session'});
  final String key;
  final FlutterSecureStorage storage = const FlutterSecureStorage();
  @override
  Future<String?> read() => storage.read(key: key);
  @override
  Future<void> write(String value) => storage.write(key: key, value: value);
  @override
  Future<void> clear() => storage.delete(key: key);
}

class BilibiliApi {
  BilibiliApi(this.dio);
  final Dio dio;
  List<Cookie> _cookies = [];
  static const hosts = {'api.bilibili.com', 'passport.bilibili.com'};
  static const userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36';
  String cookieHeader(Uri uri) {
    if (uri.scheme != 'https' || !hosts.contains(uri.host)) return '';
    final now = DateTime.now();
    return _cookies
        .where((c) {
          final domain =
              c.domain?.replaceFirst(RegExp(r'^\.'), '') ??
              'passport.bilibili.com';
          final path = c.path ?? '/';
          final pathMatches =
              uri.path == path ||
              uri.path.startsWith(path.endsWith('/') ? path : '$path/');
          return (c.maxAge == null || c.maxAge! > 0) &&
              (uri.host == domain || uri.host.endsWith('.$domain')) &&
              pathMatches &&
              (c.expires == null || c.expires!.isAfter(now));
        })
        .map((c) => '${c.name}=${c.value}')
        .join('; ');
  }

  void restoreCookies(List<String> cookies) {
    _cookies = cookies.map(Cookie.fromSetCookieValue).where((c) {
      final domain =
          c.domain?.replaceFirst(RegExp(r'^\.'), '') ?? 'passport.bilibili.com';
      return domain == 'bilibili.com' || hosts.contains(domain);
    }).toList();
  }

  void clearCookies() => _cookies = [];
  Future<Response<dynamic>> request(
    String path, {
    Map<String, dynamic> query = const {},
    bool passport = false,
    CancelToken? cancelToken,
  }) async {
    final uri = Uri.https(
      passport ? 'passport.bilibili.com' : 'api.bilibili.com',
      path,
      query.map((k, v) => MapEntry(k, '$v')),
    );
    try {
      return await dio.getUri<dynamic>(
        uri,
        cancelToken: cancelToken,
        options: Options(
          followRedirects: false,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 20),
          headers: {
            'User-Agent': userAgent,
            'Referer': 'https://www.bilibili.com/',
            if (cookieHeader(uri).isNotEmpty) 'Cookie': cookieHeader(uri),
          },
        ),
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 412 || e.response?.statusCode == 429) {
        throw const AppFailure.localized(MessageKey.riskControl);
      }
      throw const AppFailure.localized(MessageKey.networkFailed);
    }
  }

  Map<String, dynamic> data(
    Response<dynamic> response, {
    bool allowAnonymous = false,
  }) {
    final dynamic body = response.data is String
        ? jsonDecode(response.data as String)
        : response.data;
    if (body is! Map) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final code = body['code'];
    if (code != 0 && !(allowAnonymous && code == -101)) {
      throw AppFailure.localized(
        switch (code) {
          -101 => MessageKey.loginRequired,
          -404 || 62002 => MessageKey.itemUnavailable,
          -403 || 62012 || 22115 => MessageKey.restrictedContent,
          -352 || -412 || -509 => MessageKey.riskRejected,
          _ => MessageKey.requestRejected,
        },
        arguments: {'code': '$code'},
      );
    }
    final data = body['data'];
    if (data is! Map) {
      throw const AppFailure.localized(MessageKey.missingData);
    }
    if (data.containsKey('v_voucher')) {
      throw const AppFailure.localized(MessageKey.verificationRequired);
    }
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic> query = const {},
    bool passport = false,
    bool allowAnonymous = false,
    CancelToken? cancelToken,
  }) async => data(
    await request(
      path,
      query: query,
      passport: passport,
      cancelToken: cancelToken,
    ),
    allowAnonymous: allowAnonymous,
  );
}
