import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:bplayer/core/downloads.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/infrastructure/storage/audio_integrity.dart';
import 'package:bplayer/infrastructure/storage/download_transport.dart';
import 'package:bplayer/infrastructure/storage/resumable_http_downloads.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'bilibili_media_download_test.dart' show permittedTrack;
import 'resumable_http_downloads_test.dart' show OwnedServer, reply, cut;
import 'support/fakes.dart';

/// Structural audio-only ISO BMFF fixture, not a claim of decodable AAC samples.
Uint8List structuralM4a({bool encrypted = false, bool video = false}) {
  Uint8List box(String type, List<int> payload) {
    final bytes = Uint8List(payload.length + 8);
    ByteData.sublistView(bytes).setUint32(0, bytes.length);
    bytes.setRange(4, 8, ascii.encode(type));
    bytes.setRange(8, bytes.length, payload);
    return bytes;
  }

  final handler = Uint8List(24)
    ..setRange(8, 12, ascii.encode(video ? 'vide' : 'soun'));
  final entry = box(encrypted ? 'enca' : 'mp4a', [
    ...List<int>.filled(28, 0),
    ...box('esds', [0, 0, 0, 0, 3, 0]),
  ]);
  final stsd = box('stsd', [0, 0, 0, 0, 0, 0, 0, 1, ...entry]);
  final moov = box(
    'moov',
    box(
      'trak',
      box('mdia', [...box('hdlr', handler), ...box('minf', box('stbl', stsd))]),
    ),
  );
  return Uint8List.fromList([
    ...box('ftyp', [
      ...ascii.encode('M4A '),
      0,
      0,
      0,
      0,
      ...ascii.encode('isom'),
    ]),
    ...moov,
    ...box('mdat', List.generate(131072, (i) => i % 251)),
  ]);
}

PlaybackSource permittedAudio(
  Uri uri, {
  int? bytes,
  List<String> alternateUris = const [],
}) => PlaybackSource(
  uri.toString(),
  headers: const {
    'Referer': 'https://www.bilibili.com/',
    'User-Agent': 'BPlayer fixture',
    'Cookie': 'must-not-leave-api',
    'Authorization': 'must-not-leave-api',
  },
  downloadGrant: RemoteDownloadGrant(
    extension: '.m4a',
    permission: 'synthetic affirmative provider permission',
    representation: '${permittedTrack.source}:101:audio:30216:mp4a.40.2:64000',
    bytes: bytes,
    alternateUris: alternateUris,
  ),
);

class AuthorizedResolverFixture implements AuthorizedAudioDownloadResolver {
  AuthorizedResolverFixture(this.source);
  PlaybackSource source;
  int resolutions = 0;
  bool denied = false;
  @override
  bool supportsAudioDownload(Track track) => track.kind == SourceKind.bilibili;
  @override
  Future<PlaybackSource> resolveAudioDownload(
    Track track, {
    DownloadCancellation? cancellation,
  }) async {
    resolutions++;
    if (denied) {
      throw const AppFailure.localized(MessageKey.bilibiliDownloadNotPermitted);
    }
    return source;
  }
}

Future<void> probe(
  HttpRequest request,
  Uint8List bytes, {
  String etag = '"v1"',
}) async {
  request.response.statusCode = HttpStatus.partialContent;
  request.response.headers.set(
    HttpHeaders.contentRangeHeader,
    'bytes 0-0/${bytes.length}',
  );
  request.response.headers.set(HttpHeaders.etagHeader, etag);
  request.response.contentLength = 1;
  request.response.add([bytes.first]);
  await request.response.close();
}

void main() {
  late Directory directory;
  late OwnedServer server;
  late Uint8List audio;
  setUp(() async {
    directory = Directory(
      '.scratch/permitted-audio-$pid-${DateTime.now().microsecondsSinceEpoch}',
    );
    await directory.create(recursive: true);
    server = await OwnedServer.open();
    audio = structuralM4a();
  });
  tearDown(() async {
    await server.close();
    await directory.delete(recursive: true);
  });
  ResumableHttpDownloads store({int? providerSegmentBytes}) =>
      ResumableHttpDownloads(
        directory,
        allowLoopbackHttp: true,
        timeout: const Duration(seconds: 3),
        providerSegmentBytes: providerSegmentBytes ?? 16 * 1024 * 1024,
      );

  test(
    'missing provider length/digest uses bounded range probe and local verified checksum',
    () async {
      final headers = <Map<String, String?>>[];
      server.handler = (request, _) async {
        headers.add({
          'referer': request.headers.value('referer'),
          'agent': request.headers.value('user-agent'),
        });
        if (request.headers.value('range') == 'bytes=0-0') {
          return probe(request, audio);
        }
        await reply(request, audio);
      };
      final downloader = store(providerSegmentBytes: 32768);
      final result = await downloader.download(
        permittedTrack,
        permittedAudio(server.uri),
        DownloadCancellation(),
        (_, _) {},
      );
      expect(result.completedPath, endsWith('.m4a'));
      expect(await File(result.completedPath!).readAsBytes(), audio);
      expect(server.seen.map((r) => r.range), [
        'bytes=0-0',
        'bytes=0-32767',
        'bytes=32768-65535',
        'bytes=65536-98303',
        'bytes=98304-131071',
        'bytes=131072-${audio.length - 1}',
      ]);
      expect(
        server.seen.every((r) => r.cookie == null && r.authorization == null),
        isTrue,
      );
      expect(
        headers.every(
          (h) =>
              h['referer'] == 'https://www.bilibili.com/' &&
              h['agent'] == 'BPlayer fixture',
        ),
        isTrue,
      );
      final recordFile = await directory
          .list()
          .where((f) => f.path.endsWith('.resume.json'))
          .single;
      final text = await File(recordFile.path).readAsString();
      final record = jsonDecode(text) as Map;
      expect(record['digest'], isNull);
      expect(record['localDigest'], sha256.convert(audio).toString());
      expect(record['total'], audio.length);
      for (final sensitive in [
        'http:',
        'https:',
        'capability',
        'Cookie',
        'Authorization',
      ]) {
        expect(text, isNot(contains(sensitive)));
      }
      final recovered = await store().recover();
      expect(recovered.single.completedPath, result.completedPath);
    },
  );

  test(
    'changing CDN validators fall back to one streamed full-object range',
    () async {
      server.handler = (request, number) async {
        final range = request.headers.value(HttpHeaders.rangeHeader);
        if (range == 'bytes=0-0') {
          return probe(request, audio, etag: '"probe-$number"');
        }
        await reply(request, audio, etag: '"transfer-$number"');
      };
      final result = await store(providerSegmentBytes: 32768).download(
        permittedTrack,
        permittedAudio(server.uri),
        DownloadCancellation(),
        (_, _) {},
        refreshSource: () async => permittedAudio(server.uri),
      );
      expect(result.bytes, audio.length);
      expect(server.seen.map((request) => request.range), [
        'bytes=0-0',
        'bytes=0-32767',
        'bytes=32768-65535',
        'bytes=0-0',
        'bytes=0-${audio.length - 1}',
      ]);
    },
  );

  test(
    'paused interrupted retry recovers and resumes only after fresh permission',
    () async {
      var transfers = 0;
      server.handler = (request, _) async {
        if (request.headers.value('range') == 'bytes=0-0') {
          return probe(request, audio);
        }
        await reply(request, audio, interrupt: transfers++ == 0);
      };
      final repo = MemoryLibrary();
      final permission = AuthorizedResolverFixture(permittedAudio(server.uri));
      var controller = DownloadController(
        repo,
        FakeResolver(),
        directory,
        remoteStore: store(),
        downloadResolver: permission,
      );
      void pauseInterruptedRetry() {
        final item = controller.items[permittedTrack.id];
        if (item?.state == DownloadState.waiting &&
            item?.waitReason == DownloadWaitReason.retry) {
          controller.removeListener(pauseInterruptedRetry);
          controller.pauseAll([permittedTrack.id]);
        }
      }

      controller.addListener(pauseInterruptedRetry);
      await controller.save(permittedTrack);
      controller.removeListener(pauseInterruptedRetry);
      expect(controller.items[permittedTrack.id]!.state, DownloadState.paused);
      expect(controller.items[permittedTrack.id]!.resumable, isTrue);
      expect(controller.items[permittedTrack.id]!.bytes, cut);
      await controller.shutdown();
      controller.dispose();
      controller = DownloadController(
        repo,
        FakeResolver(),
        directory,
        remoteStore: store(),
        downloadResolver: permission,
      );
      addTearDown(controller.dispose);
      await controller.restore([]);
      expect(controller.items[permittedTrack.id]!.state, DownloadState.paused);
      final before = server.seen.length;
      permission.denied = true;
      await controller.save(permittedTrack);
      expect(
        controller.items[permittedTrack.id]!.errorMessage!.key,
        MessageKey.bilibiliDownloadNotPermitted,
      );
      expect(server.seen.length, before);
      expect(await repo.offlinePath(permittedTrack.id), isNull);
      permission.denied = false;
      await controller.save(permittedTrack);
      expect(controller.items[permittedTrack.id]!.state, DownloadState.ready);
      expect(permission.resolutions, 3);
      expect(server.seen.last.range, 'bytes=$cut-${audio.length - 1}');
      expect(server.seen.last.ifRange, '"v1"');
      expect(
        await File((await repo.offlinePath(permittedTrack.id))!).readAsBytes(),
        audio,
      );
    },
  );

  test(
    'expired URL retry obtains fresh permission and preserves cookie-free headers',
    () async {
      var transfers = 0;
      server.handler = (request, _) async {
        if (request.headers.value('range') == 'bytes=0-0') {
          return probe(request, audio);
        }
        if (transfers++ == 0) {
          request.response.statusCode = HttpStatus.forbidden;
          return request.response.close();
        }
        await reply(request, audio);
      };
      final permission = AuthorizedResolverFixture(permittedAudio(server.uri));
      final controller = DownloadController(
        MemoryLibrary(),
        FakeResolver(),
        directory,
        remoteStore: store(),
        downloadResolver: permission,
      );
      addTearDown(controller.dispose);
      await controller.save(permittedTrack);
      expect(permission.resolutions, 2);
      expect(controller.items[permittedTrack.id]!.state, DownloadState.ready);
      expect(server.seen, hasLength(4));
    },
  );

  test('interrupted primary resumes from an authorized backup CDN', () async {
    final backup = await OwnedServer.open();
    addTearDown(backup.close);
    server.handler = (request, _) async {
      if (request.headers.value('range') == 'bytes=0-0') {
        return probe(request, audio);
      }
      await reply(request, audio, interrupt: true);
    };
    backup.handler = (request, _) => reply(request, audio);
    final controller = DownloadController(
      MemoryLibrary(),
      FakeResolver(),
      directory,
      remoteStore: store(),
      downloadResolver: AuthorizedResolverFixture(
        permittedAudio(server.uri, alternateUris: [backup.uri.toString()]),
      ),
    );
    addTearDown(controller.dispose);

    await controller.save(permittedTrack);

    expect(controller.items[permittedTrack.id]!.state, DownloadState.ready);
    expect(server.seen.map((request) => request.range), [
      'bytes=0-0',
      'bytes=0-${audio.length - 1}',
    ]);
    expect(backup.seen.single.range, 'bytes=$cut-${audio.length - 1}');
  });

  test(
    'revoked permission during URL retry prevents any second media transfer',
    () async {
      final permission = AuthorizedResolverFixture(permittedAudio(server.uri));
      server.handler = (request, _) async {
        if (request.headers.value('range') == 'bytes=0-0') {
          return probe(request, audio);
        }
        permission.denied = true;
        request.response.statusCode = HttpStatus.forbidden;
        await request.response.close();
      };
      final repo = MemoryLibrary();
      final controller = DownloadController(
        repo,
        FakeResolver(),
        directory,
        remoteStore: store(),
        downloadResolver: permission,
      );
      addTearDown(controller.dispose);
      await controller.save(permittedTrack);
      expect(permission.resolutions, 2);
      expect(server.seen, hasLength(2));
      expect(
        controller.items[permittedTrack.id]!.errorMessage!.key,
        MessageKey.bilibiliDownloadNotPermitted,
      );
      expect(await repo.offlinePath(permittedTrack.id), isNull);
    },
  );

  test(
    'permission capability requires both explicit resolver and remote store injection',
    () async {
      final repo = MemoryLibrary();
      final without = DownloadController(
        repo,
        FakeResolver(),
        directory,
        remoteStore: store(),
      );
      addTearDown(without.dispose);
      expect(without.canSaveAudio(permittedTrack), isFalse);
      await expectLater(
        without.save(permittedTrack),
        throwsA(isA<AppFailure>()),
      );
      final withResolver = DownloadController(
        repo,
        FakeResolver(),
        directory,
        downloadResolver: AuthorizedResolverFixture(permittedAudio(server.uri)),
      );
      addTearDown(withResolver.dispose);
      expect(withResolver.canSaveAudio(permittedTrack), isFalse);
      expect(server.seen, isEmpty);
    },
  );

  test(
    'encrypted, video-only and truncated MP4 containers are never published',
    () async {
      for (final bytes in [
        structuralM4a(encrypted: true),
        structuralM4a(video: true),
        Uint8List.fromList(structuralM4a().sublist(0, 120)),
        Uint8List.fromList([
          0,
          0,
          0,
          16,
          ...ascii.encode('ftyp'),
          ...List.filled(8, 0),
        ]),
      ]) {
        server.handler = (request, _) async {
          if (request.headers.value('range') == 'bytes=0-0') {
            return probe(request, bytes);
          }
          await reply(request, bytes);
        };
        await expectLater(
          store().download(
            permittedTrack,
            permittedAudio(server.uri),
            DownloadCancellation(),
            (_, _) {},
          ),
          throwsA(isA<DownloadTransferFailure>()),
        );
        expect(await directory.list().toList(), isEmpty);
      }
    },
  );

  test(
    'completed unknown-provider-hash recovery checks the recorded local checksum',
    () async {
      server.handler = (request, _) async {
        if (request.headers.value('range') == 'bytes=0-0') {
          return probe(request, audio);
        }
        await reply(request, audio);
      };
      final result = await store().download(
        permittedTrack,
        permittedAudio(server.uri),
        DownloadCancellation(),
        (_, _) {},
      );
      final mutated = Uint8List.fromList(audio)..[audio.length - 1] ^= 1;
      await File(result.completedPath!).writeAsBytes(mutated);
      expect(await store().recover(), isEmpty);
      await expectLater(
        verifyAudioFile(
          File(result.completedPath!),
          audio.length,
          sha256.convert(audio).toString(),
          '.m4a',
        ),
        throwsA(isA<AppFailure>()),
      );
    },
  );

  test(
    'private and mapped network addresses cannot become remote download destinations',
    () async {
      for (final ip in [
        '127.0.0.1',
        '10.1.2.3',
        '172.16.1.1',
        '192.168.1.1',
        '169.254.169.254',
        '100.64.0.1',
        '192.0.2.1',
        '198.18.0.1',
        '203.0.113.1',
        '::1',
        '::ffff:127.0.0.1',
        'fc00::1',
        'fe80::1',
        '2002:0a00:0001::1',
        '2001:db8::1',
        '2001::1',
      ]) {
        expect(publicDownloadAddress(InternetAddress(ip)), isFalse, reason: ip);
      }
      expect(publicDownloadAddress(InternetAddress('8.8.8.8')), isTrue);
      final target = ResumableHttpDownloads(directory);
      await expectLater(
        target.download(
          permittedTrack,
          permittedAudio(Uri.parse('https://127.0.0.1/private')),
          DownloadCancellation(),
          (_, _) {},
        ),
        throwsA(isA<AppFailure>()),
      );
      expect(server.seen, isEmpty);
    },
  );

  test(
    'hashed m4a parts remain compatible with incomplete cache clearing',
    () async {
      server.handler = (request, _) async {
        if (request.headers.value('range') == 'bytes=0-0') {
          return probe(request, audio);
        }
        await reply(request, audio, interrupt: true);
      };
      final controller = DownloadController(
        MemoryLibrary(),
        FakeResolver(),
        directory,
        remoteStore: store(),
        downloadResolver: AuthorizedResolverFixture(permittedAudio(server.uri)),
      );
      addTearDown(controller.dispose);
      await controller.save(permittedTrack);
      expect((await controller.storageUsage()).incompleteBytes, greaterThan(0));
      await controller.clearIncomplete();
      expect(await directory.list().toList(), isEmpty);
    },
  );

  test(
    'unknown-hash partials require a strong ETag rather than Last-Modified',
    () async {
      server.handler = (request, _) async {
        if (request.headers.value('range') == 'bytes=0-0') {
          return probe(request, audio, etag: 'W/"weak"');
        }
        await reply(
          request,
          audio,
          interrupt: true,
          etag: null,
          lastModified: 'Wed, 01 Jul 2026 12:00:00 GMT',
        );
      };
      await expectLater(
        store().download(
          permittedTrack,
          permittedAudio(server.uri),
          DownloadCancellation(),
          (_, _) {},
        ),
        throwsA(
          isA<DownloadTransferFailure>().having(
            (e) => e.resumable,
            'resumable',
            isFalse,
          ),
        ),
      );
      expect(await directory.list().toList(), isEmpty);
    },
  );

  test(
    'probe redirects and unbounded responses never start a bulk transfer',
    () async {
      for (final status in [HttpStatus.found, HttpStatus.ok]) {
        server.seen.clear();
        server.handler = (request, _) async {
          request.response.statusCode = status;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            '/redirected',
          );
          await request.response.close();
        };
        await expectLater(
          store().download(
            permittedTrack,
            permittedAudio(server.uri),
            DownloadCancellation(),
            (_, _) {},
          ),
          throwsA(isA<DownloadTransferFailure>()),
        );
        expect(server.seen, hasLength(1));
        expect(await directory.list().toList(), isEmpty);
      }
    },
  );

  test('unknown-length downloads are not blocked by an app quota', () async {
    server.handler = (request, number) async {
      if (number == 1) {
        await probe(request, audio);
        return;
      }
      request.response.statusCode = HttpStatus.partialContent;
      request.response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes 0-${audio.length - 1}/${audio.length}',
      );
      request.response.headers.set(HttpHeaders.etagHeader, '"v1"');
      request.response.contentLength = audio.length;
      request.response.add(audio);
      await request.response.close();
    };
    final unbounded = ResumableHttpDownloads(
      directory,
      allowLoopbackHttp: true,
    );
    final result = await unbounded.download(
      permittedTrack,
      permittedAudio(server.uri),
      DownloadCancellation(),
      (_, _) {},
    );
    expect(result.bytes, audio.length);
    expect(await File(result.completedPath!).length(), audio.length);
  });
}
