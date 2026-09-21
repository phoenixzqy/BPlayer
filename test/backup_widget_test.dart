import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/backup/backup_view.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/backup_fixture.dart';

void main() {
  testWidgets(
    'restore needs confirmation and pending replacement can be cancelled',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = backupFixture();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BackupView(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Restore from file'), 200);
      await tester.tap(find.text('Restore from file'));
      await tester.pumpAndSettle();
      expect(find.text('Replace library on next launch?'), findsOneWidget);
      expect((controller.store as MemoryBackupStore).restoreCount, 0);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(controller.preview, isNull);
      await tester.tap(find.text('Restore from file'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Schedule restore'));
      await tester.pumpAndSettle();
      expect((controller.store as MemoryBackupStore).restoreCount, 1);
      await tester.scrollUntilVisible(
        find.text('Cancel scheduled restore'),
        -200,
      );
      await tester.tap(find.text('Cancel scheduled restore'));
      await tester.pumpAndSettle();
      expect(controller.pendingRestore, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
  for (final size in [
    const Size(390, 844),
    const Size(360, 800),
    const Size(700, 900),
    const Size(1280, 800),
  ]) {
    for (final locale in ['en', 'zh']) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          'backup ${size.width} $locale $scale preserves reachable controls',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            final controller = backupFixture();
            addTearDown(controller.dispose);
            await tester.pumpWidget(
              MaterialApp(
                locale: Locale(locale),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: BackupView(controller: controller),
              ),
            );
            await tester.pumpAndSettle();
            final cloud = controller.providers.first as MemoryCloudBackup;
            cloud.connected = true;
            cloud.error = const AppFailure.localized(
              MessageKey.cloudRequestFailed,
            );
            await controller.select(cloud);
            await tester.pumpAndSettle();
            final refresh = find.text(locale == 'en' ? 'Refresh' : '刷新');
            await tester.scrollUntilVisible(refresh, 200);
            await tester.pumpAndSettle();
            expect(refresh.hitTestable(), findsOneWidget);
            expect(tester.takeException(), isNull);
            cloud.error = null;
            await tester.tap(refresh);
            await tester.pumpAndSettle();
            expect(controller.failed, isFalse);
            expect(controller.listing.backups, isNotEmpty);
            expect(tester.takeException(), isNull);
            final export = find.text(
              locale == 'en' ? 'Export backup file' : '导出备份文件',
            );
            await tester.scrollUntilVisible(export, -200);
            await tester.pumpAndSettle();
            await tester.tap(export);
            await tester.pumpAndSettle();
            expect((controller.files as MemoryBackupFiles).saved, isNotNull);
            await controller.select(controller.providers.first);
            await controller.connect();
            controller.useFolder();
            await tester.pumpAndSettle();
            final upload = find.text(locale == 'en' ? 'Back up now' : '立即备份');
            await tester.scrollUntilVisible(upload, 200);
            await tester.pumpAndSettle();
            await tester.tap(upload);
            await tester.pumpAndSettle();
            expect(
              (controller.providers.first as MemoryCloudBackup).uploads,
              1,
            );
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }
}
