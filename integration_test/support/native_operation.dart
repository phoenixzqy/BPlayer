import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Native video initialization and disposal can await a subsequent Flutter frame.
Future<void> pumpNativeOperation(
  WidgetTester tester,
  Future<void> operation,
) async {
  var done = false;
  Object? error;
  StackTrace? stack;
  unawaited(
    operation.then(
      (_) {
        done = true;
      },
      onError: (Object e, StackTrace s) {
        error = e;
        stack = s;
        done = true;
      },
    ),
  );
  final watch = Stopwatch()..start();
  while (!done && watch.elapsed < const Duration(seconds: 30)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  if (!done) throw TimeoutException('Native video operation did not complete');
  if (error != null) Error.throwWithStackTrace(error!, stack!);
}
