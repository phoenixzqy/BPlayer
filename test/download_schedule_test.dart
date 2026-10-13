import 'dart:math';
import 'dart:io';
import 'package:bplayer/infrastructure/storage/file_download_schedule.dart';
import 'package:bplayer/core/downloads.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/network_failure.dart';
import 'package:bplayer/features/downloads/download_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('restart retains account-local buckets and server cooldown', () async {
    final directory = await Directory.systemTemp.createTemp('bplayer-pacing-');
    addTearDown(() => directory.delete(recursive: true));
    final now = DateTime.utc(2026, 10, 13);
    final store = FileDownloadSchedule(File('${directory.path}/schedule.json'));
    final schedule = DownloadSchedule(store: store, clock: () => now);
    for (var i = 0; i < 5; i++) {
      schedule.started();
    }
    schedule.retryDelay(
      const NetworkFailure.localized(
        MessageKey.riskControl,
        httpStatus: 429,
        retryAfter: Duration(minutes: 10),
      ),
      0,
      0,
    );
    await schedule.checkpoint();
    final reopened = DownloadSchedule(store: store, clock: () => now);
    await reopened.load();
    expect(reopened.beforeStart(), const Duration(minutes: 10));
    expect(
      await File('${directory.path}/schedule.json').length(),
      lessThan(2048),
    );
    final otherAccount = DownloadSchedule(
      store: FileDownloadSchedule(File('${directory.path}/other.json')),
      clock: () => now,
    );
    await otherAccount.load();
    expect(otherAccount.beforeStart(), Duration.zero);
  });

  test('five starts share a five-minute bucket and minimum gap', () {
    var now = DateTime.utc(2026, 10, 13);
    final schedule = DownloadSchedule(clock: () => now);
    for (var i = 0; i < 5; i++) {
      expect(schedule.beforeStart(), Duration.zero);
      schedule.started();
      expect(
        schedule.beforeStart(),
        greaterThanOrEqualTo(const Duration(seconds: 5)),
      );
      now = now.add(const Duration(seconds: 5));
    }
    expect(schedule.beforeStart(), const Duration(seconds: 275));
    now = now.add(const Duration(seconds: 275));
    expect(schedule.beforeStart(), Duration.zero);
    schedule.started();
    expect(schedule.beforeStart(), const Duration(seconds: 5));
  });

  test(
    'transient retry is bounded and does not retry authorization or codecs',
    () {
      final schedule = DownloadSchedule(random: Random(1));
      const error = AppFailure.localized(MessageKey.networkFailed);
      expect(
        schedule.retryDelay(error, 0, 0),
        greaterThanOrEqualTo(const Duration(seconds: 2)),
      );
      expect(
        schedule.retryDelay(error, 1, 0),
        greaterThanOrEqualTo(const Duration(seconds: 4)),
      );
      expect(
        schedule.retryDelay(error, 2, 0),
        greaterThanOrEqualTo(const Duration(seconds: 8)),
      );
      expect(schedule.retryDelay(error, 3, 0), isNull);
      for (final key in [
        MessageKey.loginRequired,
        MessageKey.bilibiliDownloadNotPermitted,
        MessageKey.restrictedContent,
        MessageKey.integrityFailed,
        MessageKey.decodeFailed,
      ]) {
        expect(schedule.retryDelay(AppFailure.localized(key), 0, 0), isNull);
      }
    },
  );

  test('rate control pauses the whole queue and honors server cooldown', () {
    final now = DateTime.utc(2026, 10, 13);
    final schedule = DownloadSchedule(clock: () => now, random: Random(1));
    const error = NetworkFailure.localized(
      MessageKey.riskControl,
      httpStatus: 429,
      retryAfter: Duration(minutes: 10),
    );
    expect(
      schedule.retryDelay(error, 0, 0),
      greaterThanOrEqualTo(const Duration(minutes: 10)),
    );
    expect(schedule.beforeStart(), const Duration(minutes: 10));
    expect(schedule.retryDelay(error, 0, 2), isNull);
    expect(schedule.held, isTrue);
    expect(schedule.beforeStart(), const Duration(minutes: 10));
  });

  test('verification is never retried automatically', () {
    final schedule = DownloadSchedule();
    expect(
      schedule.retryDelay(
        const NetworkFailure.localized(
          MessageKey.riskRejected,
          providerCode: -352,
        ),
        0,
        0,
      ),
      isNull,
    );
    expect(schedule.held, isTrue);
  });

  test('cancel drains a long wait immediately', () async {
    final schedule = DownloadSchedule();
    final cancellation = DownloadCancellation();
    final wait = schedule.wait(const Duration(hours: 1), cancellation);
    cancellation.cancel();
    expect(await wait, isFalse);
  });

  test('Retry-After accepts seconds and dates, rejects malformed input', () {
    final now = DateTime.utc(2026, 10, 13);
    expect(parseRetryAfter('120'), const Duration(minutes: 2));
    expect(
      parseRetryAfter('Tue, 13 Oct 2026 00:01:00 GMT', now: now),
      const Duration(minutes: 1),
    );
    expect(
      parseRetryAfter('Mon, 12 Oct 2026 00:01:00 GMT', now: now),
      Duration.zero,
    );
    for (final text in ['-1', 'garbage', '999999999999999999999999']) {
      expect(parseRetryAfter(text), isNull);
    }
  });
}
