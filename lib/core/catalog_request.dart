import 'dart:async';

/// Per-operation cancellation, independent of provider or HTTP libraries.
class CatalogRequest {
  final _cancelled = Completer<void>();
  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;
  void cancel() {
    if (!isCancelled) _cancelled.complete();
  }
}
