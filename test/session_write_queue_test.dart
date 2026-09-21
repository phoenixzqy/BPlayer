import 'dart:async';

import 'package:bplayer/infrastructure/auth/session_write_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'session mutations reserve FIFO order before awaiting storage',
    () async {
      final queue = SessionWriteQueue();
      final release = Completer<void>();
      final events = <String>[];
      final oldWrite = queue.run(() async {
        events.add('old write');
        await release.future;
      });
      final clear = queue.run(() async => events.add('clear'));
      final newWrite = queue.run(() async => events.add('new write'));
      var idle = false;
      final settled = queue.idle.then((_) => idle = true);
      await Future<void>.delayed(Duration.zero);
      expect(events, ['old write']);
      expect(idle, isFalse);
      release.complete();
      await Future.wait([oldWrite, clear, newWrite, settled]);
      expect(events, ['old write', 'clear', 'new write']);
      expect(idle, isTrue);
    },
  );

  test(
    'a failed mutation is reported without poisoning queued cleanup',
    () async {
      final queue = SessionWriteQueue();
      final failure = StateError('fixture storage failure');
      final failed = expectLater(
        queue.run(() async => throw failure),
        throwsA(same(failure)),
      );
      var cleared = false;
      final clear = queue.run(() async => cleared = true);
      await Future.wait([failed, clear, queue.idle]);
      expect(cleared, isTrue);
      await queue.run(() async => cleared = false);
      expect(cleared, isFalse);
    },
  );
}
