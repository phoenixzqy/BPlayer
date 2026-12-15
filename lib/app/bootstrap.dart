import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../features/session/session_controller.dart';
import '../infrastructure/bilibili/bilibili_api.dart';
import '../infrastructure/bilibili/bilibili_session.dart';
import '../features/settings/settings_controller.dart';
import '../l10n/l10n.dart';
import 'bplayer_app.dart';
import 'services.dart';
import 'account_app.dart';
import 'account_runtime.dart';

Future<void> launchBPlayer({
  Future<AppServices> Function()? createServices,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  var settings = SettingsController();
  try {
    if (Platform.isAndroid || Platform.isIOS) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
    }
    final AppServices services;
    if (createServices == null) {
      final root = await getApplicationSupportDirectory();
      final http = Dio(
        BaseOptions(connectTimeout: const Duration(seconds: 15)),
      );
      final session = SessionController(
        BilibiliSession(BilibiliApi(http), SecureSessionVault()),
      );
      runApp(
        AccountApp(
          runtime: AccountRuntime(
            session: session,
            open: (_) {
              MediaKit.ensureInitialized();
              return AppServices.create(
                dataDirectory: root,
                accountSession: session,
              );
            },
            closeAuthentication: () => http.close(force: true),
          ),
        ),
      );
      return;
    } else {
      MediaKit.ensureInitialized();
      services = await createServices();
      settings = services.settings;
    }
    runApp(BPlayerApp(services: services));
  } catch (_) {
    runApp(
      MaterialApp(
        locale: settings.locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(context.l10n.startupFailed),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
