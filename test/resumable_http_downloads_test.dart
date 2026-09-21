import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/downloads.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/infrastructure/storage/resumable_http_downloads.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/fakes.dart';

Uint8List ownedWav([int seed = 1]) {
  final bytes = Uint8List(44 + 131072);
  final header = ByteData.sublistView(bytes);
  void text(int at, String value) =>
      bytes.setRange(at, at + value.length, ascii.encode(value));
  text(0, 'RIFF');
  header.setUint32(4, bytes.length - 8, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, 22050, Endian.little);
  header.setUint32(28, 44100, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  text(36, 'data');
  header.setUint32(40, bytes.length - 44, Endian.little);
  for (var i = 44; i < bytes.length; i++) {
    bytes[i] = (i * seed) % 256;
  }
  return bytes;
}

class SeenRequest {
  SeenRequest(HttpRequest request)
    : range = request.headers.value(HttpHeaders.rangeHeader),
      ifRange = request.headers.value(HttpHeaders.ifRangeHeader),
      cookie = request.headers.value(HttpHeaders.cookieHeader),
      authorization = request.headers.value(HttpHeaders.authorizationHeader);
  final String? range;
  final String? ifRange;
  final String? cookie;
  final String? authorization;
}

class OwnedServer {
  OwnedServer(this.server);
  final HttpServer server;
  final seen = <SeenRequest>[];
  late Future<void> Function(HttpRequest, int) handler;
  Uri get uri => Uri.parse(
    'http://127.0.0.1:${server.port}/owned.wav?capability=fixture-only',
  );
  static Future<OwnedServer> open() async {
    final fixture = OwnedServer(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    fixture.server.listen((request) async {
      fixture.seen.add(SeenRequest(request));
      try {
        await fixture.handler(request, fixture.seen.length);
      } on SocketException {
        /* A cancellation deliberately disconnects the fixture client. */
      } on HttpException {
        /* A cancellation deliberately disconnects the fixture client. */
      }
    });
    return fixture;
  }

  Future<void> close() async {
    await server.close(force: true);
  }
}

const track = Track(
  id: 'owned-http-fixture',
  title: 'Original test audio',
  kind: SourceKind.demo,
  source: 'stable-owned-audio-id',
);
const cut = 32768;
const modified = 'Wed, 01 Jul 2026 12:00:00 GMT';

PlaybackSource authorized(Uri uri, Uint8List bytes) => PlaybackSource(
  uri.toString(),
  headers: const {
    'Cookie': 'never-forward-this',
    'Authorization': 'never-forward-this',
  },
  downloadGrant: RemoteDownloadGrant(
    sha256: sha256.convert(bytes).toString(),
    bytes: bytes.length,
    extension: '.wav',
    permission: 'Original synthesized fixture owned by this test',
  ),
);

Future<void> reply(
  HttpRequest request,
  Uint8List bytes, {
  bool interrupt = false,
  bool ignoreRange = false,
  String? etag = '"v1"',
  String? lastModified,
  String? malformedRange,
  bool overflow = false,
}) async {
  final response = request.response;
  if (etag != null) response.headers.set(HttpHeaders.etagHeader, etag);
  if (lastModified != null) {
    response.headers.set(HttpHeaders.lastModifiedHeader, lastModified);
  }
  response.headers.contentType = ContentType('audio', 'wav');
  response.headers.add(HttpHeaders.setCookieHeader, 'ignored=fixture; Path=/');
  final range = request.headers.value(HttpHeaders.rangeHeader);
  final rangeParts = range?.substring(6).split('-');
  final start = range == null || ignoreRange ? 0 : int.parse(rangeParts!.first);
  final end = range == null || ignoreRange || rangeParts!.last.isEmpty
      ? bytes.length - 1
      : int.parse(rangeParts.last);
  if (range != null && !ignoreRange) {
    response.statusCode = HttpStatus.partialContent;
    response.headers.set(
      HttpHeaders.contentRangeHeader,
      malformedRange ?? 'bytes $start-$end/${bytes.length}',
    );
  }
  if (!overflow) response.contentLength = end - start + 1;
  if (interrupt) {
    final socket = await response.detachSocket();
    socket.add(bytes.sublist(start, start + cut));
    await socket.flush();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    socket.destroy();
    return;
  }
  response.add(bytes.sublist(start, end + 1));
  if (overflow) response.add(List.filled(128, 0));
  await response.close();
}

class SourceResolver implements PlaybackResolver {
  SourceResolver(this.source);
  PlaybackSource source;
  int resolutions = 0;
  @override
  Future<PlaybackSource> resolve(Track track) async {
    resolutions++;
    return source;
  }
}

void main() {
  late Directory directory;
  late OwnedServer server;
  late Uint8List audio;
  var sequence = 0;
  setUp(() async {
    directory = Directory('.scratch/http-download-${sequence++}');
    await directory.create(recursive: true);
    server = await OwnedServer.open();
    audio = ownedWav();
  });
  tearDown(() async {
    await server.close();
    if (await directory.exists()) await directory.delete(recursive: true);
  });
  ResumableHttpDownloads store({int? quota}) => ResumableHttpDownloads(
    directory,
    allowLoopbackHttp: true,
    quotaBytes: quota ?? 1024 * 1024,
    timeout: const Duration(seconds: 3),
  );
  Future<RecoveredDownload> run(
    ResumableHttpDownloads target, {
    PlaybackSource? source,
  }) => target.download(
    track,
    source ?? authorized(server.uri, audio),
    DownloadCancellation(),
    (_, _) {},
  );
  Future<void> interrupted(ResumableHttpDownloads target) async {
    await expectLater(
      run(target),
      throwsA(
        isA<DownloadTransferFailure>()
            .having((e) => e.resumable, 'resumable', isTrue)
            .having((e) => e.bytes, 'retained bytes', cut),
      ),
    );
  }

  Future<void> complete(RecoveredDownload result, Uint8List expected) async {
    expect(result.completedPath, isNotNull);
    expect(
      await File(result.completedPath!).readAsBytes(),
      orderedEquals(expected),
    );
  }

  test(
    'interrupted ETag download survives restart, resumes exactly and never persists URLs or sends credentials',
    () async {
      server.handler = (request, number) =>
          reply(request, audio, interrupt: number == 1);
      await interrupted(store());
      final metadata =
          (await directory
                      .list()
                      .where((f) => f.path.endsWith('.resume.json'))
                      .toList())
                  .single
              as File;
      final json = await metadata.readAsString();
      expect(json, isNot(contains('capability')));
      expect(json, isNot(contains('never-forward')));
      final restarted = store();
      final pending = await restarted.recover();
      expect(pending.single.bytes, cut);
      final result = await run(restarted);
      await complete(result, audio);
      expect(server.seen[1].range, 'bytes=$cut-');
      expect(server.seen[1].ifRange, '"v1"');
      expect(
        server.seen.every((r) => r.cookie == null && r.authorization == null),
        isTrue,
      );
      expect(
        (await restarted.recover()).single.completedPath,
        result.completedPath,
      );
      await restarted.acknowledge(track.id);
      expect(await restarted.recover(), isEmpty);
    },
  );

  test('Last-Modified is used when no strong ETag is available', () async {
    server.handler = (request, number) => reply(
      request,
      audio,
      interrupt: number == 1,
      etag: 'W/"weak"',
      lastModified: modified,
    );
    final downloader = store();
    await interrupted(downloader);
    await complete(await run(downloader), audio);
    expect(server.seen[1].ifRange, modified);
  });

  test(
    'a 200 response to Range truncates the old prefix and restarts safely',
    () async {
      server.handler = (request, number) => reply(
        request,
        audio,
        interrupt: number == 1,
        ignoreRange: number > 1,
        etag: number == 1 ? '"v1"' : '"v2"',
      );
      final downloader = store();
      await interrupted(downloader);
      await complete(await run(downloader), audio);
      expect(server.seen.length, 2);
      expect(server.seen.last.range, 'bytes=$cut-');
    },
  );

  test(
    'changed validator on 206 discards the prefix and makes one fresh request',
    () async {
      server.handler = (request, number) => reply(
        request,
        audio,
        interrupt: number == 1,
        etag: number == 1 ? '"v1"' : '"v2"',
      );
      final downloader = store();
      await interrupted(downloader);
      await complete(await run(downloader), audio);
      expect(server.seen.map((r) => r.range), [null, 'bytes=$cut-', null]);
    },
  );

  test(
    'changed authorized content identity starts fresh instead of appending old bytes',
    () async {
      server.handler = (request, number) =>
          reply(request, audio, interrupt: number == 1);
      final downloader = store();
      await interrupted(downloader);
      audio = ownedWav(7);
      await complete(await run(downloader), audio);
      expect(server.seen.last.range, isNull);
    },
  );

  for (final malformed in [
    'bytes 0-131115/131116',
    'bytes 32768-131115/999999',
    'not a range',
  ]) {
    test('rejects malformed Content-Range: $malformed', () async {
      server.handler = (request, number) => reply(
        request,
        audio,
        interrupt: number == 1,
        malformedRange: number > 1 ? malformed : null,
      );
      final downloader = store();
      await interrupted(downloader);
      await expectLater(
        run(downloader),
        throwsA(
          isA<DownloadTransferFailure>().having(
            (e) => e.resumable,
            'untrusted prefix discarded',
            isFalse,
          ),
        ),
      );
      expect(await directory.list().toList(), isEmpty);
    });
  }

  test(
    'cancellation preserves a validated prefix and a later attempt resumes it',
    () async {
      final release = Completer<void>();
      server.handler = (request, number) async {
        if (number != 1) {
          await reply(request, audio);
          return;
        }
        request.response.headers.set(HttpHeaders.etagHeader, '"v1"');
        request.response.contentLength = audio.length;
        request.response.add(audio.sublist(0, cut));
        await request.response.flush();
        await release.future;
        await request.response.close();
      };
      final downloader = store();
      final token = DownloadCancellation();
      final active = downloader.download(
        track,
        authorized(server.uri, audio),
        token,
        (bytes, _) {
          if (bytes > 0) token.cancel();
        },
      );
      await expectLater(run(downloader), throwsA(isA<AppFailure>()));
      final cancelled = await active;
      release.complete();
      expect(cancelled.completedPath, isNull);
      expect(cancelled.bytes, cut);
      expect((await downloader.recover()).single.bytes, cut);
      await complete(await run(downloader), audio);
      expect(server.seen.last.range, 'bytes=$cut-');
    },
  );

  test(
    'quota rejects before any request and streamed overflow cannot fill the disk',
    () async {
      server.handler = (request, _) => reply(request, audio, overflow: true);
      await expectLater(
        run(store(quota: audio.length - 1)),
        throwsA(isA<DownloadTransferFailure>()),
      );

      expect(server.seen, isEmpty);
      await expectLater(
        run(store()),
        throwsA(
          isA<DownloadTransferFailure>().having(
            (e) => e.resumable,
            'overflow discarded',
            isFalse,
          ),
        ),
      );
      expect(await directory.list().toList(), isEmpty);
    },
  );

  test(
    '416 resumes with one fresh full request instead of retrying the stale offset',
    () async {
      server.handler = (request, number) async {
        if (number == 2) {
          request.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          await request.response.close();
        } else {
          await reply(request, audio, interrupt: number == 1);
        }
      };
      final downloader = store();
      await interrupted(downloader);
      await complete(await run(downloader), audio);
      expect(server.seen.map((r) => r.range), [null, 'bytes=$cut-', null]);
    },
  );

  test(
    'interrupted responses without safe validators cannot expose Resume',
    () async {
      server.handler = (request, _) =>
          reply(request, audio, interrupt: true, etag: 'W/"weak-only"');
      await expectLater(
        run(store()),
        throwsA(
          isA<DownloadTransferFailure>().having(
            (e) => e.resumable,
            'not resumable without a validator',
            isFalse,
          ),
        ),
      );
      expect(await directory.list().toList(), isEmpty);
    },
  );

  test(
    'SHA-256 and container checks prevent publication of incorrect bytes',
    () async {
      final wrong = ownedWav(9);
      server.handler = (request, _) => reply(request, wrong);
      await expectLater(
        run(store()),
        throwsA(
          isA<DownloadTransferFailure>().having(
            (e) => e.message,
            'integrity failure',
            contains('integrity'),
          ),
        ),
      );
      expect(await directory.list().toList(), isEmpty);
      final notAudio = Uint8List.fromList(List.filled(100, 65));
      server.handler = (request, _) => reply(request, notAudio);
      await expectLater(
        run(store(), source: authorized(server.uri, notAudio)),
        throwsA(
          isA<DownloadTransferFailure>().having(
            (e) => e.message,
            'container failure',
            contains('container'),
          ),
        ),
      );
      expect(await directory.list().toList(), isEmpty);
    },
  );

  test(
    'remote rights are explicit, Bilibili without a representation grant stays blocked, and redirects are not followed',
    () async {
      final downloader = store();
      await expectLater(
        downloader.download(
          track,
          PlaybackSource(server.uri.toString()),
          DownloadCancellation(),
          (_, _) {},
        ),
        throwsA(isA<AppFailure>()),
      );
      const bilibili = Track(
        id: 'restricted',
        title: 'Restricted',
        kind: SourceKind.bilibili,
        source: 'BV1xx411c7mD',
      );
      await expectLater(
        downloader.download(
          bilibili,
          authorized(server.uri, audio),
          DownloadCancellation(),
          (_, _) {},
        ),
        throwsA(isA<AppFailure>()),
      );
      await expectLater(
        run(ResumableHttpDownloads(directory)),
        throwsA(isA<AppFailure>()),
      );
      expect(server.seen, isEmpty);
      server.handler = (request, _) async {
        request.response.statusCode = HttpStatus.found;
        request.response.headers.set(
          HttpHeaders.locationHeader,
          '/redirect-target',
        );
        await request.response.close();
      };
      await expectLater(
        run(downloader),
        throwsA(isA<DownloadTransferFailure>()),
      );
      expect(server.seen.length, 1);
    },
  );

  test(
    'controller restores Resume state, re-resolves authorization and commits offline reference',
    () async {
      server.handler = (request, number) =>
          reply(request, audio, interrupt: number == 1);
      final repository = MemoryLibrary();
      final resolver = SourceResolver(authorized(server.uri, audio));
      var controller = DownloadController(
        repository,
        resolver,
        directory,
        remoteStore: store(),
      );
      await controller.save(track);
      expect(controller.items[track.id]!.state, DownloadState.failed);
      expect(controller.items[track.id]!.resumable, isTrue);
      await controller.shutdown();
      controller.dispose();
      controller = DownloadController(
        repository,
        resolver,
        directory,
        remoteStore: store(),
      );
      await controller.restore([
        const Album(id: 'album', title: 'Owned audio', tracks: [track]),
      ]);
      expect(controller.items[track.id]!.state, DownloadState.paused);
      await controller.save(track);
      expect(resolver.resolutions, 2);
      expect(controller.items[track.id]!.state, DownloadState.ready);
      expect(
        await File((await repository.offlinePath(track.id))!).readAsBytes(),
        orderedEquals(audio),
      );
      expect(
        await directory
            .list()
            .where((f) => f.path.endsWith('.resume.json'))
            .toList(),
        isEmpty,
      );
      await controller.remove(track.id);
      expect(await directory.list().toList(), isEmpty);
      await controller.shutdown();
      controller.dispose();
    },
  );

  test(
    'recovery completes SQLite publication after a verified atomic rename',
    () async {
      server.handler = (request, _) => reply(request, audio);
      final downloaded = await run(store());
      final repository = MemoryLibrary();
      expect(await repository.offlinePath(track.id), isNull);
      final controller = DownloadController(
        repository,
        SourceResolver(authorized(server.uri, audio)),
        directory,
        remoteStore: store(),
      );
      await controller.restore([]);
      expect(controller.items[track.id]!.state, DownloadState.ready);
      expect(await repository.offlinePath(track.id), downloaded.completedPath);
      expect(
        await directory
            .list()
            .where((f) => f.path.endsWith('.resume.json'))
            .toList(),
        isEmpty,
      );
      await controller.shutdown();
      controller.dispose();
    },
  );

  test(
    'corrupt recovery metadata and orphan parts are removed without touching saved audio',
    () async {
      final key = sha256.convert(utf8.encode(track.id)).toString();
      await File(
        '${directory.path}/$key.resume.json',
      ).writeAsString('{"track":{"kind":"unknown"}}');
      await File('${directory.path}/$key.wav.part').writeAsString('incomplete');
      await File(
        '${directory.path}/$key.resume.json.new',
      ).writeAsString('unfinished update');
      final saved = File('${directory.path}/unrelated-local.wav');
      await saved.writeAsBytes(audio);
      expect(await store().recover(), isEmpty);
      expect(await saved.exists(), isTrue);
      expect(await directory.list().toList(), hasLength(1));
    },
  );
}
