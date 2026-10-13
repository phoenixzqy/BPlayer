import 'package:bplayer/core/diagnostics.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/network_failure.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'bilibili_contract_test.dart' show FixtureAdapter, response;

class _Logs implements DiagnosticSink {
  final events = <DiagnosticEvent>[];
  @override
  void record(DiagnosticEvent event) => events.add(event);
}

void main() {
  test(
    'HTTP rate control retains Retry-After without credential or URL logs',
    () async {
      final logs = _Logs();
      final dio = Dio()
        ..httpClientAdapter = FixtureAdapter(
          (options) => ResponseBody.fromString(
            'secret response',
            429,
            headers: {
              'retry-after': ['120'],
            },
          ),
        );
      final api = BilibiliApi(dio, diagnostics: logs);
      api.restoreCookies([
        'SESSDATA=secret; Domain=.bilibili.com; Path=/; Secure',
      ]);
      await expectLater(
        api.get('/x/web-interface/nav', query: {'token': 'secret'}),
        throwsA(
          isA<NetworkFailure>()
              .having((e) => e.httpStatus, 'status', 429)
              .having((e) => e.retryAfter, 'delay', const Duration(minutes: 2)),
        ),
      );
      final event = logs.events.single.toJson(DateTime.utc(2026));
      expect(event['httpStatus'], 429);
      expect(event.toString(), isNot(contains('secret')));
      expect(event.toString(), isNot(contains('bilibili.com')));
      dio.close();
    },
  );

  test(
    'observed API risk codes retain numeric evidence and verification stays explicit',
    () async {
      final logs = _Logs();
      var code = -509;
      final dio = Dio()
        ..httpClientAdapter = FixtureAdapter((_) => response({}, code: code));
      final api = BilibiliApi(dio, diagnostics: logs);
      for (final next in [-509, -412, -352, -799]) {
        code = next;
        await expectLater(
          api.get('/fixture'),
          throwsA(
            isA<NetworkFailure>().having(
              (e) => e.providerCode,
              'provider code',
              next,
            ),
          ),
        );
      }
      expect(logs.events.map((e) => e.providerCode), [-509, -412, -352, -799]);
      dio.httpClientAdapter = FixtureAdapter(
        (_) => response({'v_voucher': 'secret'}),
      );
      await expectLater(
        api.get('/fixture'),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.presentation.key,
            'verification',
            MessageKey.verificationRequired,
          ),
        ),
      );
      expect(logs.events.last.reason, MessageKey.verificationRequired);
      dio.close();
    },
  );
}
