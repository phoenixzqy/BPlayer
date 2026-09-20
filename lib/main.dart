import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'app/bplayer_app.dart';
import 'app/services.dart';
import 'l10n/l10n.dart';
import 'features/settings/settings_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var settings = SettingsController();
  try {
    settings = await AppServices.loadSettings();
    MediaKit.ensureInitialized();
    final services = await AppServices.create(settings: settings);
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
