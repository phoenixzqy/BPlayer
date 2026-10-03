import 'dart:async';

import 'package:bplayer/app/account_app.dart';
import 'package:bplayer/app/account_runtime.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../test/support/fakes.dart';
import 'native_capture.dart';

/// Holds secure-storage restoration for deterministic startup screenshots.
class _StartupVault extends MemoryVault {
  @override
  Future<String?> read() => Completer<String?>().future;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final http = Dio();
  final runtime = AccountRuntime(
    session: SessionController(
      BilibiliSession(
        BilibiliApi(http),
        const bool.fromEnvironment('BPLAYER_CAPTURE_STARTUP')
            ? _StartupVault()
            : MemoryVault(),
      ),
    ),
    open: (_) => throw StateError('Signed-out capture fixture'),
    closeAuthentication: () => http.close(force: true),
  );
  runApp(
    NativeCapture(
      child: Banner(
        message: 'DEMO',
        location: BannerLocation.topEnd,
        textDirection: TextDirection.ltr,
        layoutDirection: TextDirection.ltr,
        child: AccountApp(runtime: runtime),
      ),
    ),
  );
}
