import 'package:bplayer/app/player_theme.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:bplayer/features/session/session_view.dart';
import 'package:bplayer/features/settings/settings_controller.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../test/support/fakes.dart';
import '../test/support/backup_fixture.dart';
import 'native_capture.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final session = SessionController(
    BilibiliSession(BilibiliApi(Dio()), MemoryVault()),
  );
  final settings = SettingsController();
  runApp(
    NativeCapture(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: playerTheme(settings.palette, Brightness.light),
        home: Banner(
          message: 'DEMO',
          location: BannerLocation.topEnd,
          child: Scaffold(
            body: SafeArea(
              child: SessionView(
                session: session,
                settings: settings,
                backup: backupFixture(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
