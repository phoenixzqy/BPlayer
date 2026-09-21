import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/backup/backup_view.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import '../test/support/backup_fixture.dart';
import 'native_capture.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = backupFixture();
  const listError = bool.fromEnvironment('BPLAYER_BACKUP_LIST_ERROR');
  if (!listError) {
    await controller.select(controller.providers[1]);
    await controller.connect();
    await controller.enter(controller.listing.folders.single);
    controller.useFolder();
  }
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
  if (listError) {
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(Duration.zero);
    final cloud = controller.providers[1] as MemoryCloudBackup;
    cloud.connected = true;
    cloud.error = const AppFailure.localized(MessageKey.cloudRequestFailed);
    await controller.select(cloud);
  }
}
