import 'package:flutter/widgets.dart';

/// A single engine-owned texture, with platform presentation isolated from UI.
abstract interface class VideoOutput {
  Widget buildSurface(BuildContext context, {required BoxFit fit});
  bool get supportsRotationLock;
  Future<void> enterFullscreen();
  Future<void> setRotationLock(bool locked, {required bool landscape});
  Future<void> exitFullscreen();
}
