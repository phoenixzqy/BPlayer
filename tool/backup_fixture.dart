import 'package:bplayer/features/backup/backup_view.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import '../test/support/backup_fixture.dart';
import 'native_capture.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = backupFixture();
  await controller.select(controller.providers[1]);
  await controller.connect();
  await controller.enter(controller.listing.folders.single);
  controller.useFolder();
  runApp(
    NativeCapture(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff386854)),
        ),
        home: Banner(
          message: 'DEMO',
          location: BannerLocation.topEnd,
          child: BackupView(controller: controller),
        ),
      ),
    ),
  );
}
