import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bplayer/app/services.dart';
import 'package:bplayer/core/artwork.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/infrastructure/artwork/bilibili_artwork.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:bplayer/shared/widgets/artwork.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'bilibili_contract_test.dart' show FixtureAdapter;
import 'support/app_fixture.dart';
import 'support/fakes.dart';

final cover = CoverUri.parse('https://i0.hdslb.com/bfs/archive/a.jpg')!;
final albumCover = CoverUri.parse(
  'https://archive.biliimg.com/bfs/archive/b.jpg',
)!;

Future<Uint8List> imageBytes() async {
  final recorder = ui.PictureRecorder();
  Canvas(
    recorder,
  ).drawRect(const Rect.fromLTWH(0, 0, 8, 8), Paint()..color = Colors.blue);
  final picture = recorder.endRecording();
  final image = await picture.toImage(8, 8);
  final bytes = (await image.toByteData(
    format: ui.ImageByteFormat.png,
  ))!.buffer.asUint8List();
  image.dispose();
  picture.dispose();
  return bytes;
}

Future<ui.Image> decoded(ImageProvider provider) {
  final result = Completer<ui.Image>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      result.complete(info.image.clone());
      info.dispose();
      stream.removeListener(listener);
    },
    onError: (Object error, StackTrace? stack) {
      result.completeError(error, stack);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  return result.future;
}

class RecordingArtwork implements ArtworkProvider {
  RecordingArtwork(this.bytes);
  final Uint8List bytes;
  final requestedPixels = <int>[];
  @override
  ImageProvider image(CoverUri cover, {required int pixels}) {
    requestedPixels.add(pixels);
    return MemoryImage(bytes);
  }
}

class FailingShutdownDownloads extends DownloadController {
  FailingShutdownDownloads(super.repository, super.resolver, super.directory);

  @override
  Future<void> shutdown() async {
    throw StateError('download shutdown failed');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'cover boundary upgrades documented hosts and rejects tracking URLs',
    () {
      for (final input in [
        '//i0.hdslb.com/bfs/archive/a.jpg',
        'http://i1.hdslb.com/bfs/archive/a.jpg',
        'https://i2.hdslb.com/bfs/archive/a.jpg',
        'https://archive.biliimg.com/bfs/archive/a.jpg',
      ]) {
        expect(CoverUri.parse(input)!.uri.scheme, 'https');
      }
      for (final input in [
        'https://evil.invalid/a.jpg',
        'https://i0.hdslb.com.evil.invalid/bfs/a.jpg',
        'https://user@i0.hdslb.com/bfs/a.jpg',
        'https://i0.hdslb.com:8443/bfs/a.jpg',
        'https://i0.hdslb.com/bfs/a.jpg?token=private',
        'https://i0.hdslb.com/bfs/a.jpg#fragment',
        'https://i0.hdslb.com/track/me',
        'file:///private/a.jpg',
        'data:image/png;base64,bytes',
      ]) {
        expect(CoverUri.parse(input), isNull, reason: input);
      }
    },
  );

  test(
    'track roundtrip and edits retain cover; legacy and unsafe JSON are safe',
    () {
      final track = Track(
        id: 'a',
        title: 'A',
        kind: SourceKind.bilibili,
        source: 'BV1xx411c7mD',
        cid: 1,
        creatorId: '42',
        cover: cover,
      );
      final restored = Track.fromJson(jsonDecode(jsonEncode(track.toJson())));
      expect(restored.cover, cover);
      expect(restored.creatorId, '42');
      expect(restored.withDuration(const Duration(seconds: 8)).cover, cover);
      expect(restored.withDuration(const Duration(seconds: 8)).creatorId, '42');
      expect(Track.fromJson({...track.toJson(), 'cover': null}).cover, isNull);
      expect(
        Track.fromJson({
          ...track.toJson(),
          'cover': 'https://evil.invalid/a',
        }).cover,
        isNull,
      );
      final album = Album(
        id: 'album',
        title: 'Album',
        tracks: [track],
        cover: albumCover,
      );
      expect(album.copyWith(title: 'Renamed', tracks: []).cover, albumCover);
      expect(album.artwork, albumCover);
      expect(
        Album(id: 'other', title: 'Other', tracks: [track]).artwork,
        cover,
      );
    },
  );

  test(
    'album snapshots, timeline and v2 upgrade preserve distinct covers and history',
    () async {
      final path =
          '${Directory.current.path}/.dart_tool/artwork-migration-$pid.sqlite';
      final factory = databaseFactoryFfiNoIsolate;
      addTearDown(() => factory.deleteDatabase(path));
      var repository = await SqliteLibrary.open(factory, path);
      final track = Track(
        id: 'a',
        title: 'A',
        kind: SourceKind.bilibili,
        source: 'BV1xx411c7mD',
        cid: 1,
        cover: cover,
      );
      final album = Album(
        id: 'album',
        title: 'Album',
        tracks: [track],
        cover: albumCover,
      );
      await repository.saveAlbum(album);
      await repository.recordPlayback(
        track: track,
        position: const Duration(seconds: 12),
        playedAt: DateTime.utc(2026),
        albumId: album.id,
        albumTitle: album.title,
      );
      await repository.close();
      repository = await SqliteLibrary.open(factory, path);
      expect((await repository.loadAlbums()).single.cover, albumCover);
      expect((await repository.historyAlbum('album'))!.cover, albumCover);
      expect((await repository.loadTimeline()).single.track.cover, cover);
      // Reconstruct the actual v2 schema while retaining existing history rows.
      await repository.database.execute('ALTER TABLE albums DROP COLUMN cover');
      await repository.database.execute(
        'ALTER TABLE albums DROP COLUMN provenance',
      );
      await repository.database.execute('DROP TABLE favorite_creators');
      await repository.database.setVersion(2);
      await repository.close();
      repository = await SqliteLibrary.open(factory, path);
      expect(await repository.database.getVersion(), 5);
      expect((await repository.loadAlbums()).single.cover, isNull);
      expect((await repository.loadAlbums()).single.provenance, isNull);
      expect(await repository.loadFavoriteCreators(), isEmpty);
      expect((await repository.loadAlbums()).single.artwork, cover);
      expect((await repository.loadTimeline()).single.position.inSeconds, 12);
      expect((await repository.albumHistory('album'))!.track.cover, cover);
      await repository.saveAlbum(album.copyWith(title: 'Renamed'));
      expect((await repository.albumHistory('album'))!.canResume, isTrue);
      await repository.close();
    },
  );

  testWidgets(
    'network decoding is size-limited, deduplicated and credential-free',
    (tester) async {
      await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(
          const Rect.fromLTWH(0, 0, 1000, 800),
          Paint()..color = Colors.blue,
        );
        final picture = recorder.endRecording();
        final original = await picture.toImage(1000, 800);
        final bytes = (await original.toByteData(
          format: ui.ImageByteFormat.png,
        ))!.buffer.asUint8List();
        original.dispose();
        picture.dispose();
        final adapter = FixtureAdapter(
          (_) => ResponseBody.fromBytes(bytes, 200),
        );
        final provider = BilibiliArtwork(adapter: adapter);
        try {
          final images = await Future.wait([
            decoded(provider.image(cover, pixels: 80)),
            decoded(provider.image(cover, pixels: 80)),
          ]);
          expect(adapter.requests, hasLength(1));
          expect(images.first.width, 80);
          expect(images.first.height, 64);
          for (final image in images) {
            image.dispose();
          }
          expect(adapter.requests.single.followRedirects, isFalse);
          expect(
            adapter.requests.single.headers.keys.map(
              (key) => key.toLowerCase(),
            ),
            isNot(contains(anyOf('cookie', 'authorization', 'referer'))),
          );
          expect(provider.cache.maximumSize, 48);
          expect(provider.cache.maximumSizeBytes, 12 * 1024 * 1024);
          final capped = await decoded(provider.image(cover, pixels: 5000));
          expect(capped.width, 512);
          capped.dispose();
          expect(provider.cachedBytes, greaterThan(0));
          expect(provider.cachedEntries, 2);
          provider.clearCachedArtwork();
          expect(provider.cachedBytes, 0);
          expect(provider.cachedEntries, 0);
          final afterClear = await decoded(provider.image(cover, pixels: 80));
          expect(adapter.requests, hasLength(3));
          afterClear.dispose();
        } finally {
          provider.dispose();
        }
      });
    },
  );

  testWidgets(
    'saved album covers are restored offline and removed with their final album',
    (tester) async {
      await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp(
          'bplayer-artwork-store-',
        );
        addTearDown(() => root.delete(recursive: true));
        final bytes = await imageBytes();
        final online = FixtureAdapter(
          (_) => ResponseBody.fromBytes(bytes, 200),
        );
        var provider = BilibiliArtwork(adapter: online, directory: root);
        await provider.synchronizeAlbums({'one': cover, 'two': cover});
        final first = await decoded(provider.image(cover, pixels: 64));
        first.dispose();
        expect(online.requests, hasLength(1));
        provider.dispose();

        final offline = FixtureAdapter(
          (_) => throw StateError('network must not be used'),
        );
        provider = BilibiliArtwork(adapter: offline, directory: root);
        await provider.synchronizeAlbums({'one': cover, 'two': cover});
        final restored = await decoded(provider.image(cover, pixels: 64));
        restored.dispose();
        expect(offline.requests, isEmpty);
        final stored = root.listSync().whereType<File>().single;
        expect(p.basename(stored.path), matches(RegExp(r'^[0-9a-f]{64}$')));

        await provider.removeAlbum('one');
        expect(await stored.exists(), isTrue);
        await provider.removeAlbum('two');
        expect(await stored.exists(), isFalse);
        provider.dispose();
      });
    },
  );

  testWidgets(
    'only saved album artwork is persisted and synchronization sweeps managed orphans',
    (tester) async {
      await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp(
          'bplayer-artwork-sweep-',
        );
        addTearDown(() => root.delete(recursive: true));
        final bytes = await imageBytes();
        final adapter = FixtureAdapter(
          (_) => ResponseBody.fromBytes(bytes, 200),
        );
        final provider = BilibiliArtwork(adapter: adapter, directory: root);
        await provider.synchronizeAlbums({'album': cover});
        final saved = await decoded(provider.image(cover, pixels: 64));
        saved.dispose();
        final transient = await decoded(provider.image(albumCover, pixels: 64));
        transient.dispose();
        final retainedName = sha256
            .convert(utf8.encode(cover.toString()))
            .toString();
        final orphan = await File(
          p.join(root.path, List.filled(64, 'f').join()),
        ).writeAsBytes(bytes);
        final temporary = await File(
          p.join(root.path, '.bplayer-artwork-crash.tmp'),
        ).writeAsBytes(bytes);
        final unrelated = await File(
          p.join(root.path, 'keep.txt'),
        ).writeAsString('keep');

        await provider.synchronizeAlbums({'album': cover});

        expect(await File(p.join(root.path, retainedName)).exists(), isTrue);
        expect(await orphan.exists(), isFalse);
        expect(await temporary.exists(), isFalse);
        expect(await unrelated.readAsString(), 'keep');
        expect(
          root
              .listSync()
              .whereType<File>()
              .where(
                (file) =>
                    RegExp(r'^[0-9a-f]{64}$').hasMatch(p.basename(file.path)),
              )
              .length,
          1,
        );
        provider.dispose();
      });
    },
  );

  testWidgets(
    'reconciliation rechecks desired covers after an interleaved upsert',
    (tester) async {
      await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp(
          'bplayer-artwork-recheck-',
        );
        addTearDown(() => root.delete(recursive: true));
        final stored = await File(
          p.join(
            root.path,
            sha256.convert(utf8.encode(cover.toString())).toString(),
          ),
        ).writeAsBytes(await imageBytes());
        final scanStarted = Completer<void>();
        final continueScan = Completer<void>();
        final provider = BilibiliArtwork(
          directory: root,
          listDirectory: (_) async* {
            if (!scanStarted.isCompleted) {
              scanStarted.complete();
              await continueScan.future;
            }
            yield stored;
          },
        );

        final staleSweep = provider.synchronizeAlbums({});
        await scanStarted.future;
        final retainCover = provider.upsertAlbum('album', cover);
        continueScan.complete();
        await staleSweep;
        await retainCover;

        expect(await stored.exists(), isTrue);
        provider.dispose();
      });
    },
  );

  testWidgets(
    'disposal rejects queued sweeps and drains in-flight work before the '
    'directory is reused',
    (tester) async {
      await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp(
          'bplayer-artwork-shutdown-',
        );
        addTearDown(() => root.delete(recursive: true));
        final bytes = await imageBytes();
        final managed = File(
          p.join(
            root.path,
            sha256.convert(utf8.encode(cover.toString())).toString(),
          ),
        );
        await managed.writeAsBytes(bytes);
        final deleted = <String>[];
        final scanStarted = Completer<void>();
        final continueScan = Completer<void>();
        var scans = 0;
        final retiring = BilibiliArtwork(
          directory: root,
          listDirectory: (_) async* {
            scans++;
            if (!scanStarted.isCompleted) {
              scanStarted.complete();
              await continueScan.future;
            }
            yield managed;
          },
          deleteFile: (file) async {
            deleted.add(p.basename(file.path));
            await file.delete();
          },
        );

        final inFlight = retiring.synchronizeAlbums({});
        await scanStarted.future;
        final queued = retiring.synchronizeAlbums({});
        final stopping = retiring.shutdown();
        final rejection = expectLater(
          queued,
          throwsA(isA<ArtworkStoreDisposed>()),
        );

        var drained = false;
        unawaited(stopping.then((_) => drained = true));
        await Future<void>.delayed(Duration.zero);
        expect(drained, isFalse);
        expect(scans, 1);

        continueScan.complete();
        await stopping;
        expect(deleted, [p.basename(managed.path)]);
        expect(await managed.exists(), isFalse);
        await inFlight;
        await rejection;
        expect(scans, 1);
        await expectLater(
          retiring.synchronizeAlbums({}),
          throwsA(isA<ArtworkStoreDisposed>()),
        );
        expect(scans, 1);

        final adapter = FixtureAdapter(
          (_) => ResponseBody.fromBytes(bytes, 200),
        );
        final replacement = BilibiliArtwork(adapter: adapter, directory: root);
        await replacement.synchronizeAlbums({'album': cover});
        final rendered = await decoded(replacement.image(cover, pixels: 64));
        rendered.dispose();

        expect(await managed.exists(), isTrue);
        expect(deleted, hasLength(1));
        expect(scans, 1);
        expect(
          root.listSync().whereType<File>().where(
            (file) => p.basename(file.path).startsWith('.bplayer-artwork-'),
          ),
          isEmpty,
        );
        await replacement.shutdown();
      });
    },
  );

  testWidgets(
    'service cleanup drains artwork after an earlier disposer fails',
    (tester) async {
      await tester.runAsync(() async {
        final root = Directory(
          p.join(
            Directory.current.path,
            '.dart_tool',
            'artwork-service-cleanup-$pid',
          ),
        );
        await root.create(recursive: true);
        addTearDown(() async {
          if (await root.exists()) await root.delete(recursive: true);
        });
        final scanStarted = Completer<void>();
        final continueScan = Completer<void>();
        final artwork = BilibiliArtwork(
          directory: root,
          listDirectory: (_) async* {
            scanStarted.complete();
            await continueScan.future;
          },
        );
        final inFlight = artwork.synchronizeAlbums({});
        await scanStarted.future;
        final repository = MemoryLibrary();
        final resolver = FakeResolver();
        final services = fixture(
          artwork: artwork,
          repository: repository,
          playbackResolver: resolver,
          downloads: FailingShutdownDownloads(
            repository,
            resolver,
            Directory(p.join(root.path, 'offline')),
          ),
        );

        final closing = services.close();
        var completed = false;
        unawaited(
          closing.then<void>(
            (_) => completed = true,
            onError: (Object _, StackTrace _) => completed = true,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(completed, isFalse);

        continueScan.complete();
        await inFlight;
        await expectLater(closing, throwsStateError);
        expect(completed, isTrue);
      });
    },
  );

  testWidgets(
    'initialization cleanup drains artwork after an earlier disposer fails',
    (tester) async {
      await tester.runAsync(() async {
        final root = Directory(
          p.join(
            Directory.current.path,
            '.dart_tool',
            'artwork-initialization-cleanup-$pid',
          ),
        );
        await root.create(recursive: true);
        addTearDown(() async {
          if (await root.exists()) await root.delete(recursive: true);
        });
        final scanStarted = Completer<void>();
        final continueScan = Completer<void>();
        final artwork = BilibiliArtwork(
          directory: root,
          listDirectory: (_) async* {
            scanStarted.complete();
            await continueScan.future;
          },
        );
        final inFlight = artwork.synchronizeAlbums({});
        await scanStarted.future;
        final initializationError = StateError('initialization failed');
        final initializationStack = StackTrace.current;
        final cleanupError = StateError('earlier cleanup failed');
        final reported = <FlutterErrorDetails>[];
        final originalOnError = FlutterError.onError;
        FlutterError.onError = reported.add;
        addTearDown(() => FlutterError.onError = originalOnError);

        final cleanup = AppServices.cleanupInitializationFailure(
          initializationError,
          initializationStack,
          Future<void>.sync(artwork.shutdown),
          [() => throw cleanupError],
        );
        var completed = false;
        unawaited(
          cleanup.then<void>(
            (_) => completed = true,
            onError: (Object _, StackTrace _) => completed = true,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(completed, isFalse);

        continueScan.complete();
        await inFlight;
        await expectLater(cleanup, throwsA(same(initializationError)));
        expect(completed, isTrue);
        expect(reported, hasLength(1));
        expect(reported.single.exception, same(cleanupError));
        expect(reported.single.stack, isNotNull);
      });
    },
  );

  testWidgets(
    'reconciliation cannot delete an active persistence temporary file',
    (tester) async {
      await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp(
          'bplayer-artwork-serialized-',
        );
        addTearDown(() => root.delete(recursive: true));
        final bytes = await imageBytes();
        final adapter = FixtureAdapter(
          (_) => ResponseBody.fromBytes(bytes, 200),
        );
        final persistenceStarted = Completer<void>();
        final continuePersistence = Completer<void>();
        final deleted = <String>[];
        late File temporary;
        final provider = BilibiliArtwork(
          adapter: adapter,
          directory: root,
          persistFile: (destination, value) async {
            temporary = File(p.join(root.path, '.bplayer-artwork-active.tmp'));
            await temporary.writeAsBytes(value);
            persistenceStarted.complete();
            await continuePersistence.future;
            await temporary.rename(destination.path);
          },
          deleteFile: (file) async {
            deleted.add(p.basename(file.path));
            await file.delete();
          },
        );
        await provider.synchronizeAlbums({'album': cover});

        final rendering = decoded(provider.image(cover, pixels: 64));
        await persistenceStarted.future;
        final reconciliation = provider.synchronizeAlbums({'album': cover});
        await Future<void>.delayed(Duration.zero);

        expect(await temporary.exists(), isTrue);
        expect(deleted, isEmpty);

        continuePersistence.complete();
        final rendered = await rendering;
        rendered.dispose();
        await reconciliation;

        expect(await temporary.exists(), isFalse);
        expect(
          await File(
            p.join(
              root.path,
              sha256.convert(utf8.encode(cover.toString())).toString(),
            ),
          ).exists(),
          isTrue,
        );
        expect(deleted, isEmpty);
        provider.dispose();
      });
    },
  );

  testWidgets('corrupt persisted artwork is evicted and retried online once', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp(
        'bplayer-artwork-corrupt-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File(
        p.join(
          root.path,
          sha256.convert(utf8.encode(cover.toString())).toString(),
        ),
      );
      await root.create(recursive: true);
      await file.writeAsBytes([1, 2, 3]);
      final bytes = await imageBytes();
      final adapter = FixtureAdapter((_) => ResponseBody.fromBytes(bytes, 200));
      final provider = BilibiliArtwork(adapter: adapter, directory: root);
      await provider.synchronizeAlbums({'album': cover});
      final reported = <FlutterErrorDetails>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = reported.add;
      try {
        final restored = await decoded(provider.image(cover, pixels: 64));
        restored.dispose();
      } finally {
        FlutterError.onError = originalOnError;
      }
      expect(adapter.requests, hasLength(1));
      expect(await file.readAsBytes(), bytes);
      expect(
        reported.single.context.toString(),
        'decoding persisted album artwork',
      );
      provider.dispose();
    });
  });

  testWidgets('valid network artwork renders when optional persistence fails', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp(
        'bplayer-artwork-write-failure-',
      );
      addTearDown(() => root.delete(recursive: true));
      final bytes = await imageBytes();
      final adapter = FixtureAdapter((_) => ResponseBody.fromBytes(bytes, 200));
      final reported = <FlutterErrorDetails>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = reported.add;
      final provider = BilibiliArtwork(
        adapter: adapter,
        directory: root,
        persistFile: (_, _) async {
          throw const FileSystemException('disk full');
        },
      );
      try {
        await provider.synchronizeAlbums({'album': cover});
        final rendered = await decoded(provider.image(cover, pixels: 64));
        rendered.dispose();
      } finally {
        FlutterError.onError = originalOnError;
        provider.dispose();
      }
      expect(adapter.requests, hasLength(1));
      expect(root.listSync().whereType<File>(), isEmpty);
      expect(
        reported.single.context.toString(),
        'persisting downloaded album artwork',
      );
    });
  });

  testWidgets('failed cleanup is retried from retained desired state', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp(
        'bplayer-artwork-cleanup-retry-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File(
        p.join(
          root.path,
          sha256.convert(utf8.encode(cover.toString())).toString(),
        ),
      );
      await root.create(recursive: true);
      await file.writeAsBytes(await imageBytes());
      var attempts = 0;
      final provider = BilibiliArtwork(
        directory: root,
        deleteFile: (file) async {
          attempts++;
          if (attempts == 1) {
            throw const FileSystemException('locked');
          }
          await file.delete();
        },
      );
      await provider.synchronizeAlbums({'album': cover});

      await expectLater(
        provider.removeAlbum('album'),
        throwsA(isA<FileSystemException>()),
      );
      expect(await file.exists(), isTrue);
      await provider.removeAlbum('album');

      expect(attempts, 2);
      expect(await file.exists(), isFalse);
      provider.dispose();
    });
  });

  testWidgets(
    'redirects, corrupt images and oversized responses fail without fallback fetches',
    (tester) async {
      await tester.runAsync(() async {
        for (final response in [
          ResponseBody.fromBytes(
            [],
            302,
            headers: {
              'location': ['https://evil.invalid/track'],
            },
          ),
          ResponseBody.fromBytes([1, 2, 3], 200),
          ResponseBody.fromBytes(
            [],
            200,
            headers: {
              'content-length': ['${BilibiliArtwork.maxBytes + 1}'],
            },
          ),
          ResponseBody.fromBytes(Uint8List(BilibiliArtwork.maxBytes + 1), 200),
        ]) {
          final adapter = FixtureAdapter((_) => response);
          final provider = BilibiliArtwork(adapter: adapter);
          await expectLater(
            decoded(provider.image(cover, pixels: 64)),
            throwsA(anything),
          );
          expect(adapter.requests, hasLength(1));
          provider.dispose();
        }
      });
    },
  );

  testWidgets('artwork network work is limited to four concurrent streams', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final gates = <Completer<Uint8List>>[];
      final adapter = FixtureAdapter((_) {
        final gate = Completer<Uint8List>();
        gates.add(gate);
        return ResponseBody(Stream.fromFuture(gate.future), 200);
      });
      final provider = BilibiliArtwork(adapter: adapter);
      final requests = [
        for (var i = 0; i < 10; i++)
          expectLater(
            decoded(
              provider.image(
                CoverUri.parse('https://i0.hdslb.com/bfs/archive/$i.jpg')!,
                pixels: 40,
              ),
            ),
            throwsA(anything),
          ),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(gates, hasLength(4));
      for (var i = 0; i < 10; i++) {
        for (var wait = 0; gates.length <= i && wait < 100; wait++) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        expect(gates.length, greaterThan(i));
        expect(gates.length - i, lessThanOrEqualTo(4));
        gates[i].complete(Uint8List.fromList([1, 2, 3]));
      }
      await Future.wait(requests);
      provider.dispose();
    });
  });

  testWidgets('loading and failed image states are explicitly localized', (
    tester,
  ) async {
    final provider = RecordingArtwork(Uint8List.fromList([1, 2, 3]));
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ArtworkScope(
          provider: provider,
          child: Scaffold(body: AlbumArtwork(cover: cover)),
        ),
      ),
    );
    expect(find.bySemanticsLabel('正在加载封面'), findsOneWidget);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('封面暂不可用'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets(
      'artwork fallback and success keep layout at $size and 200% text',
      (tester) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final bytes = await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          Canvas(recorder).drawRect(
            const Rect.fromLTWH(0, 0, 8, 8),
            Paint()..color = Colors.blue,
          );
          final picture = recorder.endRecording();
          final image = await picture.toImage(8, 8);
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!.buffer.asUint8List();
          image.dispose();
          picture.dispose();
          return bytes;
        });
        final provider = RecordingArtwork(bytes!);
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ArtworkScope(
              provider: provider,
              child: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(
                    textScaler: const TextScaler.linear(2),
                    devicePixelRatio: 2,
                  ),
                  child: Column(
                    children: [
                      AlbumArtwork(cover: cover, size: 80),
                      const AlbumArtwork(size: 80),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();
        expect(provider.requestedPixels, everyElement(160));
        expect(
          tester.getSize(find.byType(AlbumArtwork).first),
          const Size(80, 80),
        );
        expect(
          find.bySemanticsLabel('Cover image unavailable'),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Cover image'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
