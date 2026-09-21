// Community video/info.md and videostream_url.md inspected 2026-09-21.
// Synthetic responses; no live account or media requests.
import 'package:bplayer/core/downloads.dart';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_catalog.dart';
import 'package:bplayer/infrastructure/bilibili/wbi_signer.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'bilibili_contract_test.dart' show FixtureAdapter, response, bv, navData;

const permittedTrack = Track(
  id: 'bilibili:$bv:101',
  title: 'Original audio',
  kind: SourceKind.bilibili,
  source: bv,
  cid: 101,
);
Map<String, dynamic> permittedView() => {
  'bvid': bv,
  'state': 0,
  'no_cache': false,
  'rights': {
    'download': 1,
    'pay': 0,
    'ugc_pay': 0,
    'ugc_pay_preview': 0,
    'arc_pay': 0,
    'movie': 0,
  },
  'is_chargeable_season': false,
  'is_upower_exclusive': false,
  'is_upower_preview': false,
  'pages': [
    {'cid': 101, 'page': 1, 'from': 'vupload'},
  ],
};
Map<String, dynamic> dashAudio({int id = 30216, int bandwidth = 64000}) => {
  'id': id,
  'bandwidth': bandwidth,
  'codecs': 'mp4a.40.2',
  'mimeType': 'audio/mp4',
  'baseUrl':
      'https://upos-fixture.bilivideo.com/audio-$id.m4s?deadline=ephemeral',
};
Map<String, dynamic> dashVideo(
  String label, {
  int width = 1280,
  int height = 720,
  int codec = 7,
  String codecs = 'avc1.42001f',
  String fps = '30',
}) => {
  'id': 64,
  'codecid': codec,
  'codecs': codecs,
  'mimeType': 'video/mp4',
  'width': width,
  'height': height,
  'frameRate': fps,
  'bandwidth': 700000,
  'base_url':
      'https://upos-fixture.bilivideo.com/$label.m4s?deadline=ephemeral',
};
Map<String, dynamic> permittedPlay() => {
  'dash': {
    'audio': [dashAudio(id: 30280, bandwidth: 192000), dashAudio()],
    'video': [dashVideo('720p')],
  },
};

void main() {
  late Map<String, dynamic> view;
  late Map<String, dynamic> play;
  late FixtureAdapter adapter;
  late BilibiliCatalog catalog;
  setUp(() {
    view = permittedView();
    play = permittedPlay();
    adapter = FixtureAdapter(
      (options) => switch (options.uri.path) {
        '/x/web-interface/view' => response(view),
        '/x/web-interface/nav' => response(navData, code: -101),
        _ => response(play),
      },
    );
    final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
    api.restoreCookies([
      'SESSDATA=synthetic; Domain=.bilibili.com; Path=/; Secure',
    ]);
    catalog = BilibiliCatalog(api, WbiSigner(api));
  });

  test(
    'audio stays default; video binds compatible returned streams in one response',
    () async {
      (play['dash'] as Map)['video'] = [
        dashVideo('1080p', width: 1920, height: 1080),
        dashVideo('hevc', codec: 12, codecs: 'hev1.1.6.L93'),
        dashVideo('60fps', fps: '60'),
        dashVideo('360p', width: 640, height: 360),
        dashVideo('720p', fps: '30000/1001'),
      ];
      final audio = await catalog.resolve(permittedTrack);
      expect(audio.uri, contains('audio-30216'));
      expect(audio.externalAudioUri, isNull);
      expect(audio.downloadGrant, isNull);
      final video = await catalog.resolveForMode(
        permittedTrack,
        MediaMode.video,
      );
      expect(video.uri, contains('/720p.m4s'));
      expect(video.externalAudioUri, audio.uri);
      expect(video.downloadGrant, isNull);
      expect(video.headers.keys.toSet(), {'Referer', 'User-Agent'});
      final requests = adapter.requests.where(
        (r) => r.uri.path.endsWith('/playurl'),
      );
      expect(requests, hasLength(2));
      for (final request in requests) {
        expect(request.uri.queryParameters['fnval'], '16');
        expect(request.uri.queryParameters['fourk'], '0');
        expect(request.uri.queryParameters.containsKey('try_look'), isFalse);
        expect(request.uri.queryParameters.containsKey('platform'), isFalse);
      }
    },
  );

  test(
    'fresh permission produces audio-only grant, not an invented hash or length',
    () async {
      final source = await catalog.resolveAudioDownload(permittedTrack);
      expect(source.externalAudioUri, isNull);
      expect(source.uri, contains('audio-30216'));
      expect(source.downloadGrant!.sha256, isNull);
      expect(source.downloadGrant!.bytes, isNull);
      expect(source.downloadGrant!.extension, '.m4a');
      expect(
        source.downloadGrant!.representation,
        '$bv:101:audio:30216:mp4a.40.2:64000',
      );
      expect(source.downloadGrant!.representation, isNot(contains('deadline')));
      expect(source.headers.keys.toSet(), {'Referer', 'User-Agent'});
      await catalog.resolveAudioDownload(permittedTrack);
      expect(
        adapter.requests.where((r) => r.uri.path.endsWith('/view')),
        hasLength(2),
      );
      view['rights']['download'] = 0;
      await expectLater(
        catalog.resolveAudioDownload(permittedTrack),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.presentation.key,
            'permission',
            MessageKey.bilibiliDownloadNotPermitted,
          ),
        ),
      );
      expect(
        adapter.requests.where((r) => r.uri.path.endsWith('/playurl')),
        hasLength(2),
      );
    },
  );

  test('download prefers direct backup mirrors over an mcdn primary', () async {
    final audio = dashAudio()
      ..['baseUrl'] =
          'https://audio.mcdn.bilivideo.com/audio.m4s?deadline=ephemeral'
      ..['backupUrl'] = [
        'https://upos-backup.bilivideo.com/audio.m4s?deadline=ephemeral',
        'https://upos-second.bilivideo.com/audio.m4s?deadline=ephemeral',
        'http://unsafe.example/audio.m4s',
      ];
    (play['dash'] as Map)['audio'] = [audio];

    final source = await catalog.resolveAudioDownload(permittedTrack);

    expect(source.uri, contains('upos-backup.bilivideo.com'));
    expect(source.downloadGrant!.alternateUris, hasLength(1));
    expect(
      source.downloadGrant!.alternateUris.single,
      contains('upos-second.bilivideo.com'),
    );
  });

  for (final entry in <String, Object?>{
    'state': -4,
    'no_cache': true,
    'is_chargeable_season': true,
    'is_upower_exclusive': true,
    'is_upower_play': true,
    'is_upower_preview': true,
    'redirect_url': 'https://www.bilibili.com/bangumi/play/ep1',
    'is_drm': true,
    'drm_tech_type': 1,
    'ugc_season': {'is_pay_season': true},
  }.entries) {
    test('download denies ${entry.key}=${entry.value}', () async {
      view[entry.key] = entry.value;
      await expectLater(
        catalog.resolveAudioDownload(permittedTrack),
        throwsA(isA<AppFailure>()),
      );
      expect(adapter.requests, hasLength(1));
    });
  }
  test(
    'playback cache restrictions and unknown AAC representations fail closed',
    () async {
      play['no_cache'] = true;
      await expectLater(
        catalog.resolveAudioDownload(permittedTrack),
        throwsA(isA<AppFailure>()),
      );
      play = permittedPlay();
      (play['dash'] as Map)['audio'] = [dashAudio(id: 99999)];
      await expectLater(
        catalog.resolveAudioDownload(permittedTrack),
        throwsA(isA<AppFailure>()),
      );
    },
  );
  for (final field in [
    'download',
    'pay',
    'ugc_pay',
    'ugc_pay_preview',
    'arc_pay',
    'movie',
  ]) {
    test(
      'missing or restricted rights.$field cannot authorize download',
      () async {
        (view['rights'] as Map).remove(field);
        await expectLater(
          catalog.resolveAudioDownload(permittedTrack),
          throwsA(isA<AppFailure>()),
        );
        view = permittedView();
        view['rights'][field] = field == 'download' ? 0 : 1;
        await expectLater(
          catalog.resolveAudioDownload(permittedTrack),
          throwsA(isA<AppFailure>()),
        );
      },
    );
  }
  for (final field in [
    'state',
    'no_cache',
    'is_chargeable_season',
    'is_upower_exclusive',
  ]) {
    test('missing $field fails closed', () async {
      view.remove(field);
      await expectLater(
        catalog.resolveAudioDownload(permittedTrack),
        throwsA(isA<AppFailure>()),
      );
    });
  }

  test(
    'foreign/missing chapters and mismatched video identities are denied',
    () async {
      view['pages'][0]['from'] = 'hunan';
      await expectLater(
        catalog.resolveAudioDownload(permittedTrack),
        throwsA(isA<AppFailure>()),
      );
      view = permittedView()..['pages'] = [];
      await expectLater(
        catalog.resolveAudioDownload(permittedTrack),
        throwsA(isA<AppFailure>()),
      );
      view = permittedView()..['bvid'] = 'BV0000000000';
      await expectLater(
        catalog.resolveAudioDownload(permittedTrack),
        throwsA(isA<AppFailure>()),
      );
    },
  );

  test(
    'DRM/protected stream data cannot become a download or video fallback',
    () async {
      play['drm_tech_type'] = 1;
      await expectLater(
        catalog.resolveAudioDownload(permittedTrack),
        throwsA(isA<AppFailure>()),
      );
      await expectLater(
        catalog.resolveForMode(permittedTrack, MediaMode.video),
        throwsA(isA<AppFailure>()),
      );
      play = permittedPlay();
      play['dash']['audio'][1]['contentProtection'] = {
        'schemeIdUri': 'urn:drm',
      };
      play['dash']['audio'][0]['drm'] = true;
      await expectLater(
        catalog.resolveAudioDownload(permittedTrack),
        throwsA(isA<AppFailure>()),
      );
    },
  );

  test('only explicit safe CDN addresses are accepted', () async {
    for (final url in [
      'http://upos-fixture.bilivideo.com/a',
      'https://127.0.0.1/a',
      'https://media.example/a',
      'https://upos-fixture.bilivideo.com.evil.invalid/a',
      'https://user:secret@upos-fixture.bilivideo.com/a',
      'https://upos-fixture.bilivideo.com:8443/a',
    ]) {
      play['dash']['audio'][1]['baseUrl'] = url;
      await expectLater(
        catalog.resolve(permittedTrack),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.presentation.key,
            'boundary',
            MessageKey.unsafeMedia,
          ),
        ),
      );
    }
  });

  test(
    'no compatible video is an explicit failure, never audio disguised as video',
    () async {
      play['dash']['video'] = [dashVideo('4k', width: 3840, height: 2160)];
      await expectLater(
        catalog.resolveForMode(permittedTrack, MediaMode.video),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.presentation.key,
            'video',
            MessageKey.bilibiliVideoUnavailable,
          ),
        ),
      );
      expect((await catalog.resolve(permittedTrack)).externalAudioUri, isNull);
    },
  );

  test('cancelled authorization never starts metadata access', () async {
    final cancellation = DownloadCancellation()..cancel();
    await expectLater(
      catalog.resolveAudioDownload(permittedTrack, cancellation: cancellation),
      throwsA(isA<AppFailure>()),
    );
    expect(adapter.requests, isEmpty);
  });
}
