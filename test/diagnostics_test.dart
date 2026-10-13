import 'dart:convert';
import 'dart:io';
import 'package:bplayer/core/diagnostics.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/diagnostics/local_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('bplayer-logs-');
  });
  tearDown(() async {
    await directory.delete(recursive: true);
  });

  test(
    'failures persist across reopening and reports omit untrusted fields',
    () async {
      final store = LocalDiagnostics(directory);
      store.record(
        const DiagnosticEvent(
          DiagnosticOperation.downloading,
          DiagnosticPhase.failure,
          reason: MessageKey.networkFailed,
          httpStatus: 503,
          bytes: 1024,
          total: 2048,
        ),
      );
      await store.close();
      final file = File(store.path);
      await file.writeAsString(
        '${jsonEncode({'time': DateTime.now().toUtc().toIso8601String(), 'operation': 'downloading', 'phase': 'failure', 'cookie': 'SESSDATA=secret', 'url': 'https://cdn/?token=secret'})}\n',
        mode: FileMode.append,
      );
      final reopened = LocalDiagnostics(directory);
      final report = await reopened.read();
      expect(report.empty, isFalse);
      expect(report.text, contains('"httpStatus":503'));
      expect(report.text, contains('"savedBytes":1024'));
      expect(report.text, isNot(contains('secret')));
      expect(report.text, isNot(contains(directory.path)));
      await reopened.close();
    },
  );

  test('rotation, pending writes and report length are bounded', () async {
    final store = LocalDiagnostics(
      directory,
      maxFileBytes: 1024,
      maxReportBytes: 512,
    );
    for (var i = 0; i < 200; i++) {
      store.record(
        DiagnosticEvent(
          DiagnosticOperation.streaming,
          DiagnosticPhase.retry,
          attempt: i,
          reason: MessageKey.networkFailed,
        ),
      );
    }
    final report = await store.read();
    expect(report.dropped, 136);
    final files = await directory.list().where((v) => v is File).toList();
    expect(files, hasLength(2));
    for (final file in files.cast<File>()) {
      expect(await file.length(), lessThanOrEqualTo(1024));
    }
    final events = report.text
        .split('\n')
        .where((s) => s.startsWith('{'))
        .join('\n');
    expect(utf8.encode(events).length, lessThanOrEqualTo(512));
    expect(events, contains('"attempt":63'));
    await store.close();
  });

  test('account stores stay separate and closed stores stop writing', () async {
    final first = LocalDiagnostics(Directory('${directory.path}/first'));
    final second = LocalDiagnostics(Directory('${directory.path}/second'));
    first.record(
      const DiagnosticEvent(
        DiagnosticOperation.streaming,
        DiagnosticPhase.failure,
        reason: MessageKey.decodeFailed,
      ),
    );
    await first.close();
    first.record(
      const DiagnosticEvent(
        DiagnosticOperation.streaming,
        DiagnosticPhase.failure,
        reason: MessageKey.networkFailed,
      ),
    );
    expect((await first.read()).text, isNot(contains('networkFailed')));
    expect((await second.read()).empty, isTrue);
    await second.close();
  });

  test(
    'storage failures are visible without blocking the media caller',
    () async {
      final file = File('${directory.path}/not-a-directory');
      await file.writeAsString('fixture');
      final store = LocalDiagnostics(Directory(file.path));
      store.record(
        const DiagnosticEvent(
          DiagnosticOperation.streaming,
          DiagnosticPhase.failure,
        ),
      );
      await expectLater(store.read(), throwsA(isA<FileSystemException>()));
      await store.close();
    },
  );
}
