import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/models.dart';
import '../../core/network_failure.dart';
import '../../core/diagnostics.dart';
export '../../core/session.dart' show SessionVault;
export '../auth/secure_session_vault.dart';

class BilibiliApi {
  BilibiliApi(this.dio, {this.diagnostics});
  final DiagnosticSink? diagnostics;
  final Dio dio;
  Future<void> Function()? beforeAuthenticatedRequest;
  List<Cookie> _cookies = [];
  static const hosts = {'api.bilibili.com', 'passport.bilibili.com'};
  static const userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36';
  String cookieHeader(Uri uri) {
    final correspond =
        uri.host == 'www.bilibili.com' &&
        RegExp(r'^/correspond/1/[0-9a-f]{256}$').hasMatch(uri.path);
    if (uri.scheme != 'https' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        (!hosts.contains(uri.host) && !correspond)) {
      return '';
    }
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
  void copyCookiesTo(BilibiliApi target) => target.restoreCookies(
    _cookies.map((cookie) => cookie.toString()).toList(),
  );

  String? cookieValue(String name) {
    final header = cookieHeader(Uri.https('passport.bilibili.com', '/'));
    for (final pair in header.split('; ')) {
      if (pair.startsWith('$name=')) return pair.substring(name.length + 1);
    }
    return null;
  }

  Future<Response<dynamic>> request(
    String path, {
    Map<String, dynamic> query = const {},
    bool passport = false,
    CancelToken? cancelToken,
    String method = 'GET',
    Object? body,
    bool prepareAuthenticated = true,
  }) async {
    if (prepareAuthenticated &&
        !passport &&
        path != '/x/web-interface/nav' &&
        _cookies.isNotEmpty) {
      await beforeAuthenticatedRequest?.call();
    }
    final uri = Uri.https(
      passport ? 'passport.bilibili.com' : 'api.bilibili.com',
      path,
      query.map((k, v) => MapEntry(k, '$v')),
    );
    try {
      return await dio.requestUri<dynamic>(
        uri,
        data: body,
        cancelToken: cancelToken,
        options: Options(
          method: method,
          contentType: body == null ? null : Headers.formUrlEncodedContentType,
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
      final status = e.response?.statusCode;
      if (status != null) {
        final failure = switch (status) {
          401 => const AppFailure.localized(MessageKey.loginRequired),
          403 => const AppFailure.localized(MessageKey.restrictedContent),
          404 || 410 => const AppFailure.localized(MessageKey.itemUnavailable),
          412 || 429 => const AppFailure.localized(MessageKey.riskControl),
          408 ||
          500 ||
          502 ||
          503 ||
          504 => const AppFailure.localized(MessageKey.networkFailed),
          _ => AppFailure.localized(
            MessageKey.requestRejected,
            arguments: {'code': '$status'},
          ),
        };
        final delay = parseRetryAfter(e.response?.headers.value('retry-after'));
        diagnostics?.record(
          DiagnosticEvent(
            DiagnosticOperation.providerRequest,
            DiagnosticPhase.failure,
            reason: failure.presentation.key,
            httpStatus: status,
            delay: delay,
          ),
        );
        throw NetworkFailure.fromMessage(
          failure.presentation,
          httpStatus: status,
          retryAfter: delay,
        );
      }
      if (!CancelToken.isCancel(e)) {
        diagnostics?.record(
          const DiagnosticEvent(
            DiagnosticOperation.providerRequest,
            DiagnosticPhase.failure,
            reason: MessageKey.networkFailed,
          ),
        );
      }
      throw switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.connectionError => const AppFailure.localized(
          MessageKey.networkFailed,
        ),
        _ => const AppFailure.localized(MessageKey.providerUnavailable),
      };
    }
  }

  Map<String, dynamic> data(
    Response<dynamic> response, {
    bool allowAnonymous = false,
    bool allowEmptyData = false,
  }) {
    final dynamic body = response.data is String
        ? jsonDecode(response.data as String)
        : response.data;
    if (body is! Map) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final code = body['code'];
    if (code != 0 && !(allowAnonymous && code == -101)) {
      final failure = NetworkFailure.localized(
        switch (code) {
          -101 || -111 => MessageKey.loginRequired,
          -404 || 62002 => MessageKey.itemUnavailable,
          -102 ||
          -403 ||
          22002 ||
          22003 ||
          62012 ||
          22115 => MessageKey.restrictedContent,
          -352 || -412 || -509 || -799 => MessageKey.riskRejected,
          -500 || -503 || -504 => MessageKey.networkFailed,
          _ => MessageKey.requestRejected,
        },
        arguments: {'code': '$code'},
        providerCode: code is int ? code : null,
        retryAfter: parseRetryAfter(response.headers.value('retry-after')),
      );
      diagnostics?.record(
        DiagnosticEvent(
          DiagnosticOperation.providerRequest,
          DiagnosticPhase.failure,
          reason: failure.presentation.key,
          providerCode: failure.providerCode,
          delay: failure.retryAfter,
        ),
      );
      throw failure;
    }
    final data = body['data'];
    if (data == null && code == 0 && allowEmptyData) return {};
    if (data is! Map) {
      throw const AppFailure.localized(MessageKey.missingData);
    }
    if (data.containsKey('v_voucher')) {
      diagnostics?.record(
        const DiagnosticEvent(
          DiagnosticOperation.providerRequest,
          DiagnosticPhase.failure,
          reason: MessageKey.verificationRequired,
        ),
      );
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

  Future<Map<String, dynamic>> postFormWithCsrf(
    String path, {
    required Map<String, dynamic> body,
    CancelToken? cancelToken,
    bool allowEmptyData = false,
  }) async {
    await beforeAuthenticatedRequest?.call();
    final csrf = cookieValue('bili_jct');
    if (csrf == null || csrf.isEmpty) {
      throw const AppFailure.localized(MessageKey.loginRequired);
    }
    return data(
      await request(
        path,
        method: 'POST',
        body: {...body, 'csrf': csrf},
        cancelToken: cancelToken,
        prepareAuthenticated: false,
      ),
      allowEmptyData: allowEmptyData,
    );
  }
}
