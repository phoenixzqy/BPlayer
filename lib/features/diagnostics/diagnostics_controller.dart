import 'package:flutter/foundation.dart';
import '../../core/diagnostics.dart';
import '../../core/models.dart';

class DiagnosticsController extends ChangeNotifier {
  DiagnosticsController(this.store, this.clipboard);
  final DiagnosticStore store;
  final DiagnosticClipboard clipboard;
  DiagnosticReport? report;
  AppMessage? error;
  bool busy = false;
  bool _disposed = false;
  String get path => store.path;
  String get preview {
    final text = report?.text ?? '';
    return text.length <= 12000 ? text : text.substring(text.length - 12000);
  }

  Future<bool> _run(Future<void> Function() action) async {
    if (busy || _disposed) return false;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
      return !_disposed;
    } catch (_) {
      if (!_disposed) error = const AppMessage(MessageKey.diagnosticsFailed);
      return false;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> refresh() => _run(() async {
    report = await store.read();
  });
  Future<bool> copyReport() => _run(() async {
    report = await store.read();
    if (!_disposed) await clipboard.copy(report!.text);
  });
  Future<bool> copyPath() => _run(() async {
    if (!_disposed) await clipboard.copy(path);
  });

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
