import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import '../features/settings/settings_controller.dart';
import '../l10n/l10n.dart';
import 'bplayer_app.dart';
import 'services.dart';

Future<void> launchBPlayer({
  Future<AppServices> Function()? createServices,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  var settings = SettingsController();
  try {
    MediaKit.ensureInitialized();
    final AppServices services;
    if (createServices == null) {
      settings = await AppServices.loadSettings();
      services = await AppServices.create(settings: settings);
    } else {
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
