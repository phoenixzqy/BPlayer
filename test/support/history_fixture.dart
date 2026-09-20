import 'dart:math';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'fakes.dart';

const historyA = Track(
  id: 'a',
  title: 'A',
  kind: SourceKind.local,
  source: 'a.wav',
  duration: Duration(minutes: 2),
);
const historyB = Track(
  id: 'b',
  title: 'B',
  kind: SourceKind.local,
  source: 'b.wav',
  duration: Duration(minutes: 2),
);
const historyC = Track(
  id: 'c',
  title: 'C',
  kind: SourceKind.local,
  source: 'c.wav',
  duration: Duration(minutes: 2),
);
const albumOne = Album(
  id: 'one',
  title: 'One',
  tracks: [historyA, historyB, historyC],
);
const albumTwo = Album(id: 'two', title: 'Two', tracks: [historyA, historyC]);

class HistoryFixture {
  HistoryFixture._(this.repository, this.engine, PlaybackResolver resolver) {
    player = PlayerController(
      engine,
      resolver,
      repository,
      random: Random(42),
      clock: () => now,
    );
  }
  final SqliteLibrary repository;
  final FakeEngine engine;
  late final PlayerController player;
  DateTime now = DateTime.utc(2026, 9, 20);

  static Future<HistoryFixture> create({
    FakeEngine? engine,
    PlaybackResolver? resolver,
  }) async {
    final repository = await SqliteLibrary.open(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    await repository.saveAlbum(albumOne);
    await repository.saveAlbum(albumTwo);
    return HistoryFixture._(
      repository,
      engine ?? FakeEngine(),
      resolver ?? FakeResolver(),
    );
  }

  Future<void> close() async {
    await player.shutdown();
    player.dispose();
    await repository.close();
  }
}
