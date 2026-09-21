import 'dart:async';

class SessionWriteQueue {
  Future<void> _idle = Future.value();
  Future<void> get idle => _idle;

  Future<void> run(Future<void> Function() action) async {
    final previous = _idle;
    final finished = Completer<void>();
    _idle = finished.future;
    try {
      await previous;
      await action();
    } finally {
      // The caller receives failures; later independent mutations still run.
      finished.complete();
    }
  }
}
