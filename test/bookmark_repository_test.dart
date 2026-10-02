import 'dart:io';

import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('deletion uses stable row identity and survives reopening', () async {
    final directory = await Directory.systemTemp.createTemp('bookmark-test-');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/library.sqlite';
    var repository = await SqliteLibrary.open(databaseFactoryFfi, path);
    const bookmark = Bookmark('track', Duration(seconds: 4), 'Same note');
    await repository.addBookmark(bookmark);
    await repository.addBookmark(bookmark);
    await repository.addBookmark(
      const Bookmark('other', Duration(seconds: 4), 'Same note'),
    );
    await repository.savePosition('track', const Duration(seconds: 9));
    var bookmarks = await repository.bookmarks('track');
    final deleted = bookmarks.first;
    final retained = bookmarks.last;
    expect(deleted.id, isNotNull);
    expect(retained.id, isNot(deleted.id));
    await expectLater(repository.deleteBookmark(bookmark), throwsArgumentError);
    await repository.deleteBookmark(
      Bookmark('other', deleted.position, deleted.label, id: deleted.id),
    );
    expect(await repository.bookmarks('track'), hasLength(2));
    expect(await repository.bookmarks('other'), hasLength(1));
    await repository.deleteBookmark(deleted);
    await repository.deleteBookmark(deleted);
    await repository.close();
    repository = await SqliteLibrary.open(databaseFactoryFfi, path);
    addTearDown(repository.close);
    bookmarks = await repository.bookmarks('track');
    expect(bookmarks.single.id, retained.id);
    expect(bookmarks.single.label, retained.label);
    expect(await repository.bookmarks('other'), hasLength(1));
    expect(await repository.loadPosition('track'), const Duration(seconds: 9));
  });
}
