import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/backup.dart';
import '../../core/models.dart';

class CloudTransport {
  CloudTransport({Dio? client})
    : client =
          client ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 60),
              sendTimeout: const Duration(minutes: 2),
            ),
          );
  final Dio client;
  CancelToken _cancel = CancelToken();

  void begin() {
    if (_cancel.isCancelled) _cancel = CancelToken();
  }

  void cancel() => _cancel.cancel();
  void dispose() {
    cancel();
    client.close(force: true);
  }

  Future<Uint8List> bytes(
    Uri uri, {
    String method = 'GET',
    Object? data,
    Map<String, String> headers = const {},
    int limit = maxBackupBytes,
    bool Function(Uri)? allowRedirect,
    String? contentType,
    bool oauthTokenResponse = false,
  }) async {
    if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.port != 443) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    try {
      for (var redirects = 0; redirects <= 3; redirects++) {
        final response = await client.requestUri<ResponseBody>(
          uri,
          data: data,
          cancelToken: _cancel,
          options: Options(
            method: method,
            headers: headers,
            contentType: contentType,
            responseType: ResponseType.stream,
            followRedirects: false,
            validateStatus: (_) => true,
          ),
        );
        final body = response.data!;
        final status = response.statusCode!;
        if ([301, 302, 303, 307, 308].contains(status)) {
          await body.stream.listen(null).cancel();
          final location = response.headers.value('location');
          final next = location == null ? null : uri.resolve(location);
          if (method != 'GET' ||
              redirects == 3 ||
              next == null ||
              next.scheme != 'https' ||
              next.userInfo.isNotEmpty ||
              next.port != 443 ||
              allowRedirect?.call(next) != true) {
            throw const AppFailure.localized(MessageKey.cloudProtocol);
          }
          // Signed download URLs never inherit bearer headers on redirects.
          headers = {'User-Agent': ?headers['User-Agent']};
          uri = next;
          continue;
        }
        final oauthError =
            oauthTokenResponse && (status == 400 || status == 401);
        if ((status < 200 || status >= 300) && !oauthError) {
          await body.stream.listen(null).cancel();
          throw AppFailure.localized(switch (status) {
            401 => MessageKey.cloudSessionExpired,
            403 => MessageKey.cloudPermission,
            409 => MessageKey.cloudConflict,
            429 => MessageKey.cloudRateLimited,
            _ => MessageKey.cloudRequestFailed,
          });
        }
        final declared = int.tryParse(
          response.headers.value('content-length') ?? '',
        );
        if (declared != null && declared > limit) {
          await body.stream.listen(null).cancel();
          throw const AppFailure.localized(MessageKey.backupTooLarge);
        }
        final buffer = BytesBuilder(copy: false);
        await for (final chunk in body.stream) {
          if (buffer.length + chunk.length > limit) {
            throw const AppFailure.localized(MessageKey.backupTooLarge);
          }
          buffer.add(chunk);
        }
        final bytes = buffer.takeBytes();
        if (oauthError) {
          final data = await _decodeObject(bytes);
          throw AppFailure.localized(switch (data['error']) {
            'invalid_grant' ||
            'interaction_required' ||
            'login_required' => MessageKey.cloudSessionExpired,
            'invalid_client' ||
            'unauthorized_client' => MessageKey.cloudNotConfigured,
            _ => MessageKey.cloudAuthorizationFailed,
          });
        }
        return bytes;
      }
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    } on DioException catch (error) {
      throw AppFailure.localized(
        CancelToken.isCancel(error)
            ? MessageKey.backupCancelled
            : MessageKey.cloudRequestFailed,
      );
    }
  }

  Future<Map<String, dynamic>> json(
    Uri uri, {
    String method = 'GET',
    Object? data,
    Map<String, String> headers = const {},
    String? contentType,
    bool oauthTokenResponse = false,
  }) async {
    final result = await bytes(
      uri,
      method: method,
      data: data,
      headers: headers,
      limit: 2 * 1024 * 1024,
      contentType: contentType,
      oauthTokenResponse: oauthTokenResponse,
    );
    return _decodeObject(result);
  }

  static Future<Map<String, dynamic>> _decodeObject(Uint8List result) async {
    try {
      final decoded = await Isolate.run(() => jsonDecode(utf8.decode(result)));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException();
      }
      return decoded;
    } on FormatException {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
  }
}

String cloudText(Map<String, dynamic> row, String key) {
  final value = row[key];
  if (value is! String || value.isEmpty || value.length > 16384) {
    throw const AppFailure.localized(MessageKey.cloudProtocol);
  }
  return value;
}

List<Map<String, dynamic>> cloudRows(Map<String, dynamic> data, String key) {
  final rows = data[key];
  if (rows is! List ||
      rows.length > 200 ||
      rows.any((r) => r is! Map<String, dynamic>)) {
    throw const AppFailure.localized(MessageKey.cloudProtocol);
  }
  return rows.cast<Map<String, dynamic>>();
}

String folderName(String value) {
  final name = value.trim();
  if (name.isEmpty ||
      name.length > 100 ||
      name == '.' ||
      name == '..' ||
      name.endsWith('.') ||
      RegExp(r'[/\\:*?"<>|\x00-\x1f]').hasMatch(name)) {
    throw const AppFailure.localized(MessageKey.cloudFolderNameInvalid);
  }
  return name;
}
