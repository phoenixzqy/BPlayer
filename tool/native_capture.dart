import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

/// Opt-in native Flutter framebuffer evidence for disconnected desktop hosts.
class NativeCapture extends StatefulWidget {
  const NativeCapture({super.key, required this.child});
  final Widget child;

  @override
  State<NativeCapture> createState() => _NativeCaptureState();
}

class _NativeCaptureState extends State<NativeCapture>
    with WidgetsBindingObserver {
  final _boundary = GlobalKey();
  Timer? _timer;
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }

  @override
  void didChangeMetrics() => _schedule();

  void _schedule() {
    _timer?.cancel();
    if (Platform.environment['BPLAYER_CAPTURE_DIR'] != null) {
      _timer = Timer(const Duration(seconds: 2), _capture);
    }
  }

  Future<void> _capture() async {
    if (!mounted || _capturing) return;
    _capturing = true;
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final boundary =
          _boundary.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final ratio = View.of(context).devicePixelRatio;
      final image = await boundary.toImage(pixelRatio: ratio);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) {
          throw StateError('Native PNG encoding returned no data');
        }
        final directory = Directory(
          Platform.environment['BPLAYER_CAPTURE_DIR']!,
        );
        await directory.create(recursive: true);
        final name =
            'frame-${boundary.size.width.round()}x${boundary.size.height.round()}';
        await File(p.join(directory.path, '$name.png')).writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
        await File(p.join(directory.path, '$name.json')).writeAsString(
          jsonEncode({
            'method': 'native Flutter RenderRepaintBoundary; not OS compositor',
            'logicalWidth': boundary.size.width,
            'logicalHeight': boundary.size.height,
            'devicePixelRatio': ratio,
            'pixelWidth': image.width,
            'pixelHeight': image.height,
          }),
        );
      } finally {
        image.dispose();
      }
    } catch (error, stack) {
      debugPrint('Native fixture capture failed: $error\n$stack');
      final directory = Platform.environment['BPLAYER_CAPTURE_DIR']!;
      await File(
        p.join(directory, 'capture-error.txt'),
      ).writeAsString('$error\n$stack');
    } finally {
      _capturing = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(key: _boundary, child: widget.child);
}
