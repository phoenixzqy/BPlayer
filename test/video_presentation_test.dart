import 'dart:io';

import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/playback/media_kit_engine.dart';
import 'package:bplayer/infrastructure/playback/media_kit_video_output.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _UnusedEngine implements MediaKitEngine {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.alexmercerind/media_kit_video');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'desktop fullscreen enters and restores native window placement',
    () async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return null;
          });
      final output = MediaKitVideoOutput(_UnusedEngine());
      expect(output.supportsRotationLock, isFalse);
      await output.enterFullscreen();
      await output.setFullscreenOrientation(landscape: true);
      expect(calls, ['Utils.EnterNativeFullscreen']);
      await output.exitFullscreen();
      expect(calls, [
        'Utils.EnterNativeFullscreen',
        'Utils.ExitNativeFullscreen',
      ]);
    },
    skip: Platform.isAndroid || Platform.isIOS,
  );

  test('native presentation failures remain typed errors', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(code: 'fixture');
        });
    final output = MediaKitVideoOutput(_UnusedEngine());
    await expectLater(
      output.enterFullscreen(),
      throwsA(
        isA<AppFailure>().having(
          (error) => error.presentation.key,
          'message',
          MessageKey.videoPresentationFailed,
        ),
      ),
    );
  }, skip: Platform.isAndroid || Platform.isIOS);
}
