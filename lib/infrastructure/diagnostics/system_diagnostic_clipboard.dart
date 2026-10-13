import 'package:flutter/services.dart';
import '../../core/diagnostics.dart';

class SystemDiagnosticClipboard implements DiagnosticClipboard {
  const SystemDiagnosticClipboard();
  @override
  Future<void> copy(String text) =>
      Clipboard.setData(ClipboardData(text: text));
}
