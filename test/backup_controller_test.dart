import 'dart:async';

import 'package:bplayer/core/backup.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/backup/backup_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/backup_fixture.dart';

void main() {
  test(
    'a failed initial folder listing can retry without authorizing again',
    () async {
      final c = backupFixture();
      addTearDown(c.dispose);
      final cloud = c.providers.first as MemoryCloudBackup;
      cloud.connected = true;
      cloud.error = const AppFailure.localized(MessageKey.cloudRequestFailed);
      await c.select(cloud);
      expect(c.failed, isTrue);
      expect(c.connected, isTrue);
      expect(c.folder?.id, 'root');
      cloud.error = null;
      await c.refresh();
      expect(c.failed, isFalse);
      expect(c.listing.backups, isNotEmpty);
    },
  );

  test(
    'manual-only operations, selected destination, bounded pages and restore preview',
    () async {
      final c = backupFixture();
      addTearDown(c.dispose);
      final cloud = c.providers.first as MemoryCloudBackup;
      await c.load();
      expect(cloud.uploads, 0);
      await c.select(cloud);
      expect(c.folder, isNull);
      await c.connect();
      await c.enter(c.listing.folders.single);
      c.useFolder();
      await c.page(forward: true);
      expect(c.listing.backups.single.id, 'two');
      await c.page(forward: false);
      expect(c.listing.backups.single.id, 'one');
      await c.upload();
      expect(cloud.uploadedFolder, 'books');
      await c.previewFile(c.listing.backups.single);
      expect(c.preview!.albums, 2);
      final store = c.store as MemoryBackupStore;
      expect(store.restoreCount, 0);
      await c.restore();
      expect(store.restoreCount, 1);
      expect(c.pendingRestore, isTrue);
      expect(c.preview, isNull);
      await c.cancelRestore();
      expect(c.pendingRestore, isFalse);
    },
  );

  test(
    'account changes drop folders; failures preserve the previous page',
    () async {
      final c = backupFixture();
      addTearDown(c.dispose);
      final cloud = c.providers.first as MemoryCloudBackup;
      await c.select(cloud);
      await c.connect();
      await c.enter(c.listing.folders.single);
      c.useFolder();
      cloud.error = const AppFailure.localized(MessageKey.cloudRequestFailed);
      await c.page(forward: true);
      expect(c.failed, isTrue);
      expect(c.listing.backups.single.id, 'one');
      expect(c.canGoBack, isFalse);
      await c.connect();
      expect(c.folder?.id, 'root');
      expect(c.destination, isNull);
      expect(c.listing.backups, isEmpty);
      expect(c.listing.folders, isEmpty);
      expect(c.canGoUp, isFalse);
      expect(c.canGoBack, isFalse);
      await c.select(c.providers[1]);
      expect(c.connected, isFalse);
    },
  );

  test(
    'cancelling during snapshot creation prevents upload and concurrent work',
    () async {
      final persisted = Completer<void>();
      final cloud = MemoryCloudBackup(CloudDrive.google);
      final c = BackupController(
        store: MemoryBackupStore(),
        files: MemoryBackupFiles(),
        providers: [cloud],
        persistPlayback: () => persisted.future,
      );
      addTearDown(c.dispose);
      await c.select(cloud);
      await c.connect();
      c.useFolder();
      final pending = c.upload();
      expect(c.busy, isTrue);
      await c.upload();
      c.cancel();
      persisted.complete();
      await pending;
      expect(cloud.uploads, 0);
      expect(c.message!.key, MessageKey.backupCancelled);
    },
  );

  test(
    'local import requires explicit restore and disabled provider fails clearly',
    () async {
      final c = backupFixture();
      addTearDown(c.dispose);
      final cloud = c.providers.first as MemoryCloudBackup;
      cloud.configured = false;
      await c.select(cloud);
      expect(c.message!.key, MessageKey.cloudNotConfigured);
      await c.previewFile();
      expect(c.preview, isNotNull);
      c.discardPreview();
      expect((c.store as MemoryBackupStore).restoreCount, 0);
      await c.exportFile();
      expect((c.files as MemoryBackupFiles).saved, isNotNull);
    },
  );
}
