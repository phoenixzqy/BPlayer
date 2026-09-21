import 'package:flutter_test/flutter_test.dart';

import 'support/backup_fixture.dart';

void main() {
  test(
    'manual JSON export and restore preview require explicit confirmation',
    () async {
      final c = backupFixture();
      addTearDown(c.dispose);
      await c.load();
      await c.exportFile();
      expect((c.files as MemoryBackupFiles).saved?.name, endsWith('.json'));
      await c.previewFile();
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

  test('local import requires explicit restore', () async {
    final c = backupFixture();
    addTearDown(c.dispose);
    await c.previewFile();
    expect(c.preview, isNotNull);
    c.discardPreview();
    expect((c.store as MemoryBackupStore).restoreCount, 0);
    await c.exportFile();
    expect((c.files as MemoryBackupFiles).saved, isNotNull);
  });
}
