import 'package:bplayer/features/session/session_controller.dart';
import 'package:bplayer/features/session/session_view.dart';
import 'package:bplayer/features/settings/settings_controller.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../test/support/fakes.dart';
import 'native_capture.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final session = SessionController(
    BilibiliSession(BilibiliApi(Dio()), MemoryVault()),
  );
  runApp(
    NativeCapture(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(
          useMaterial3: true,
          colorSchemeSeed: const Color(0xff386854),
        ),
        home: Banner(
          message: 'DEMO',
          location: BannerLocation.topEnd,
          child: Scaffold(
            body: SafeArea(
              child: SessionView(
                session: session,
                settings: SettingsController(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
