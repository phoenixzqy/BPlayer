import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (status, key) in [
    (401, MessageKey.loginRequired),
    (403, MessageKey.restrictedContent),
    (404, MessageKey.itemUnavailable),
    (410, MessageKey.itemUnavailable),
    (412, MessageKey.riskControl),
    (429, MessageKey.riskControl),
    (400, MessageKey.requestRejected),
    (408, MessageKey.networkFailed),
    (503, MessageKey.networkFailed),
  ]) {
    test('HTTP $status retains its failure category', () async {
      final dio = Dio();
      addTearDown(() => dio.close(force: true));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.reject(
            DioException(
              requestOptions: options,
              response: Response(requestOptions: options, statusCode: status),
              type: DioExceptionType.badResponse,
            ),
          ),
        ),
      );
      final api = BilibiliApi(dio);
      await expectLater(
        api.get('/x/player/wbi/playurl'),
        throwsA(
          isA<AppFailure>().having(
            (failure) => failure.presentation.key,
            'message key',
            key,
          ),
        ),
      );
    });
  }

  for (final (type, key) in [
    (DioExceptionType.connectionTimeout, MessageKey.networkFailed),
    (DioExceptionType.connectionError, MessageKey.networkFailed),
    (DioExceptionType.badCertificate, MessageKey.providerUnavailable),
    (DioExceptionType.cancel, MessageKey.providerUnavailable),
  ]) {
    test('$type preserves transport classification', () async {
      final dio = Dio();
      addTearDown(() => dio.close(force: true));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) =>
              handler.reject(DioException(requestOptions: options, type: type)),
        ),
      );
      await expectLater(
        BilibiliApi(dio).get('/x/player/wbi/playurl'),
        throwsA(
          isA<AppFailure>().having(
            (failure) => failure.presentation.key,
            'message key',
            key,
          ),
        ),
      );
    });
  }
}
