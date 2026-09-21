import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/video_output.dart';
import '../../core/models.dart';
import 'media_kit_engine.dart';

class MediaKitVideoOutput implements VideoOutput {
  MediaKitVideoOutput(this.engine);
  final MediaKitEngine engine;
  static const _videoChannel = MethodChannel(
    'com.alexmercerind/media_kit_video',
  );

  @override
  Widget buildSurface(BuildContext context, {required BoxFit fit}) =>
      ValueListenableBuilder(
        valueListenable: engine.videoController,
        builder: (context, controller, _) => controller == null
            ? const ColoredBox(color: Color(0xff000000))
            : Video(
                controller: controller,
                fit: fit,
                controls: NoVideoControls,
                pauseUponEnteringBackgroundMode: false,
                resumeUponEnteringForegroundMode: false,
              ),
      );

  @override
  bool get supportsRotationLock => Platform.isAndroid || Platform.isIOS;

  Future<void> _presentation(Future<void> Function() operation) async {
    try {
      await operation();
    } catch (_) {
      throw const AppFailure.localized(MessageKey.videoPresentationFailed);
    }
  }

  @override
  Future<void> enterFullscreen() => _presentation(() async {
    if (supportsRotationLock) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      // Same endpoints as media_kit_video's native fullscreen helpers, while
      // preserving failures instead of their catch-and-log behavior (2.0.1).
      await _videoChannel.invokeMethod<void>('Utils.EnterNativeFullscreen');
    }
  });

  @override
  Future<void> setRotationLock(bool locked, {required bool landscape}) =>
      _presentation(() async {
        if (!supportsRotationLock) return;
        await SystemChrome.setPreferredOrientations(
          !locked
              ? []
              : [
                  landscape
                      ? DeviceOrientation.landscapeLeft
                      : DeviceOrientation.portraitUp,
                ],
        );
      });

  @override
  Future<void> exitFullscreen() => _presentation(() async {
    if (!supportsRotationLock) {
      await _videoChannel.invokeMethod<void>('Utils.ExitNativeFullscreen');
      return;
    }
    try {
      await SystemChrome.setPreferredOrientations([]);
    } finally {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  });
}
