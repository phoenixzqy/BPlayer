import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

/// A single engine-owned texture, with platform presentation isolated from UI.
abstract interface class VideoOutput {
  Widget buildSurface(BuildContext context, {required BoxFit fit});
  bool get supportsRotationLock;
  Future<void> enterFullscreen();
  ValueListenable<Rect?>? get displayBounds;
  Future<void> setFullscreenOrientation({required bool landscape});
  Future<void> exitFullscreen();
}
