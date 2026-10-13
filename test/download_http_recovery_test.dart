import 'dart:io';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/downloads/download_schedule.dart';
import 'support/fakes.dart';

import 'package:bplayer/core/downloads.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/storage/resumable_http_downloads.dart';
import 'package:flutter_test/flutter_test.dart';

import 'authorized_audio_download_test.dart'
    show permittedAudio, probe, structuralM4a;
import 'bilibili_media_download_test.dart' show permittedTrack;
import 'resumable_http_downloads_test.dart' show OwnedServer, reply, cut;

void main() {
  late Directory directory;
  late OwnedServer primary;
  final audio = structuralM4a();
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('bplayer-cdn-recovery-');
    primary = await OwnedServer.open();
  });
  tearDown(() async {
    await primary.close();
    await directory.delete(recursive: true);
  });
  ResumableHttpDownloads store() => ResumableHttpDownloads(
    directory,
    allowLoopbackHttp: true,
    providerSegmentBytes: cut,
    timeout: const Duration(seconds: 3),
  );
  Future<void> seedPartial() async {
    primary.handler = (request, _) async {
      if (request.headers.value('range') == 'bytes=0-0') {
        return probe(request, audio);
      }
      await reply(request, audio);
    };
    final cancellation = DownloadCancellation();
    final result = await store().download(
      permittedTrack,
      permittedAudio(primary.uri),
      cancellation,
      (bytes, _) {
        if (bytes >= cut) cancellation.cancel();
      },
    );
    expect(result.bytes, cut);
    expect(result.completedPath, isNull);
  }

  test(
    'controller automatically retries a real HTTP rejection at the saved range',
    () async {
      await seedPartial();
      var rejected = false;
      primary.handler = (request, _) async {
        if (request.headers.value('range') == 'bytes=0-0') {
          return probe(request, audio);
        }
        if (!rejected) {
          rejected = true;
          request.response.statusCode = 503;
          await request.response.close();
          return;
        }
        await reply(request, audio);
      };
      final resolver = _RecoveryResolver(permittedAudio(primary.uri));
      final controller = DownloadController(
        MemoryLibrary(),
        FakeResolver(),
        directory,
        remoteStore: store(),
        downloadResolver: resolver,
        schedule: _NoWallClockWait(),
      );
      addTearDown(controller.dispose);
      await controller.restore([]);
      expect(controller.items[permittedTrack.id]!.bytes, cut);
      final before = primary.seen.length;
      await controller.save(permittedTrack);
      expect(controller.items[permittedTrack.id]!.state, DownloadState.ready);
      expect(resolver.calls, 2);
      expect(
        primary.seen
            .skip(before)
            .where((request) => request.range == 'bytes=$cut-${2 * cut - 1}'),
        hasLength(2),
      );
      final saved = await controller.repository.offlinePath(permittedTrack.id);
      expect(await File(saved!).readAsBytes(), audio);
    },
  );

  for (final status in [401, 403, 404, 410, 412, 429, 500, 502, 503, 504]) {
    test(
      'HTTP $status on a resumed probe retains the validated prefix',
      () async {
        await seedPartial();
        primary.handler = (request, _) async {
          request.response.statusCode = status;
          await request.response.close();
        };
        await expectLater(
          store().download(
            permittedTrack,
            permittedAudio(primary.uri),
            DownloadCancellation(),
            (_, _) {},
          ),
          throwsA(
            isA<DownloadTransferFailure>()
                .having((e) => e.resumable, 'resumable', isTrue)
                .having((e) => e.bytes, 'saved bytes', cut)
                .having(
                  (e) => e.presentation.key,
                  'message',
                  isNot(MessageKey.invalidRange),
                ),
          ),
        );
        final recovered = await store().recover();
        expect(recovered.single.bytes, cut);
        primary.handler = (request, _) async {
          if (request.headers.value('range') == 'bytes=0-0') {
            return probe(request, audio);
          }
          await reply(request, audio);
        };
        final before = primary.seen.length;
        final result = await store().download(
          permittedTrack,
          permittedAudio(primary.uri),
          DownloadCancellation(),
          (_, _) {},
        );
        expect(primary.seen[before + 1].range, 'bytes=$cut-${2 * cut - 1}');
        expect(primary.seen[before + 1].ifRange, '"v1"');
        expect(await File(result.completedPath!).readAsBytes(), audio);
      },
    );
  }

  for (final status in [403, 404, 410, 502, 503]) {
    test('HTTP $status probe fails over to an authorized backup', () async {
      final backup = await OwnedServer.open();
      addTearDown(backup.close);
      primary.handler = (request, _) async {
        request.response.statusCode = status;
        await request.response.close();
      };
      backup.handler = (request, _) async {
        if (request.headers.value('range') == 'bytes=0-0') {
          return probe(request, audio);
        }
        await reply(request, audio);
      };
      final result = await store().download(
        permittedTrack,
        permittedAudio(primary.uri, alternateUris: [backup.uri.toString()]),
        DownloadCancellation(),
        (_, _) {},
      );
      expect(await File(result.completedPath!).readAsBytes(), audio);
      expect(primary.seen, hasLength(1));
    });

    test(
      'HTTP $status mid-transfer uses backup without downloading the prefix',
      () async {
        final backup = await OwnedServer.open();
        addTearDown(backup.close);
        primary.handler = (request, number) async {
          if (request.headers.value('range') == 'bytes=0-0') {
            return probe(request, audio);
          }
          if (number == 2) return reply(request, audio, etag: '"transfer-v2"');
          request.response.statusCode = status;
          await request.response.close();
        };
        backup.handler = (request, _) =>
            reply(request, audio, etag: '"transfer-v2"');
        final result = await store().download(
          permittedTrack,
          permittedAudio(primary.uri, alternateUris: [backup.uri.toString()]),
          DownloadCancellation(),
          (_, _) {},
        );
        expect(backup.seen.first.range, 'bytes=$cut-${2 * cut - 1}');
        expect(backup.seen.first.ifRange, '"transfer-v2"');
        expect(await File(result.completedPath!).readAsBytes(), audio);
      },
    );
  }

  for (final status in [403, 404, 410]) {
    test(
      'HTTP $status refresh resumes the latest saved offset and validator',
      () async {
        var refreshes = 0;
        primary.handler = (request, number) async {
          if (request.headers.value('range') == 'bytes=0-0') {
            return probe(
              request,
              audio,
              etag: number == 1 ? '"probe"' : '"transfer"',
            );
          }
          if (number == 3) {
            request.response.statusCode = status;
            return request.response.close();
          }
          await reply(request, audio, etag: '"transfer"');
        };
        final result = await store().download(
          permittedTrack,
          permittedAudio(primary.uri),
          DownloadCancellation(),
          (_, _) {},
          refreshSource: () async {
            refreshes++;
            return permittedAudio(primary.uri);
          },
        );
        expect(refreshes, 1);
        expect(primary.seen[4].range, 'bytes=$cut-${2 * cut - 1}');
        expect(primary.seen[4].ifRange, '"transfer"');
        expect(
          primary.seen.where(
            (request) => request.range == 'bytes=0-${cut - 1}',
          ),
          hasLength(1),
        );
        expect(await File(result.completedPath!).readAsBytes(), audio);
      },
    );
  }
}

class _RecoveryResolver implements AuthorizedAudioDownloadResolver {
  _RecoveryResolver(this.source);
  final PlaybackSource source;
  int calls = 0;
  @override
  bool supportsAudioDownload(Track track) => true;
  @override
  Future<PlaybackSource> resolveAudioDownload(
    Track track, {
    DownloadCancellation? cancellation,
  }) async {
    calls++;
    return source;
  }
}

class _NoWallClockWait extends DownloadSchedule {
  _NoWallClockWait()
    : super(minimumGap: Duration.zero, bucketDuration: Duration.zero);
  @override
  Future<bool> wait(Duration delay, DownloadCancellation cancellation) async =>
      !cancellation.cancelled;
}
