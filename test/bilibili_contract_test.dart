// Community protocol documentation reviewed 2026-09-20. Fixtures do not prove live login.
import 'dart:convert';
import 'dart:typed_data';

import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_catalog.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:bplayer/infrastructure/bilibili/wbi_signer.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

class FixtureAdapter implements HttpClientAdapter {
  FixtureAdapter(this.handler);
  final ResponseBody Function(RequestOptions) handler;
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody response(
  Map<String, dynamic> data, {
  int code = 0,
  Map<String, List<String>> headers = const {},
}) => ResponseBody.fromString(
  jsonEncode({'code': code, 'data': data}),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
    ...headers,
  },
);
const bv = 'BV1xx411c7mD';
final videoData = {
  'title': 'A book',
  'owner': {'mid': 42, 'name': 'Reader'},
  'pages': [
    {'cid': 101, 'page': 1, 'part': 'Opening', 'duration': 30},
    {'cid': 102, 'page': 2, 'part': 'Ending', 'duration': 45},
  ],
};
final navData = {
  'isLogin': false,
  'wbi_img': {
    'img_url':
        'https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png',
    'sub_url':
        'https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png',
  },
};
void main() {
  test(
    'video search excludes classroom cards but rejects malformed videos',
    () async {
      var malformedVideo = false;
      final api = BilibiliApi(
        Dio()
          ..httpClientAdapter = FixtureAdapter(
            (options) => options.uri.path.endsWith('/nav')
                ? response(navData, code: -101)
                : response({
                    'numPages': 2,
                    'result': [
                      {
                        'type': 'video',
                        'bvid': bv,
                        'mid': 42,
                        'title': 'A public video',
                        'author': 'Reader',
                        'duration': '1:02:03',
                        'play': 1234567,
                        'favorites': '4321',
                        'video_review': 321,
                        'review': 45,
                      },
                      {
                        'type': malformedVideo ? 'video' : 'ketang',
                        'bvid': '',
                        'aid': 0,
                      },
                    ],
                  }),
          ),
      );
      final catalog = BilibiliCatalog(api, WbiSigner(api));
      final page = await catalog.search('audio');
      final result = page.tracks.single;
      expect(result.source, bv);
      expect(result.duration, const Duration(hours: 1, minutes: 2, seconds: 3));
      expect(result.popularity?.plays, 1234567);
      expect(result.popularity?.favorites, 4321);
      expect(result.popularity?.danmaku, 321);
      expect(result.popularity?.comments, 45);
      expect(result.creatorId, '42');
      expect(page.hasMore, isTrue);
      malformedVideo = true;
      await expectLater(catalog.search('audio'), throwsA(isA<AppFailure>()));
    },
  );
  test(
    'video search reports malformed pagination as a protocol failure',
    () async {
      var payload = <String, dynamic>{'result': <Object>[], 'numPages': 1};
      final api = BilibiliApi(
        Dio()
          ..httpClientAdapter = FixtureAdapter(
            (options) => options.uri.path.endsWith('/nav')
                ? response(navData, code: -101)
                : response(payload),
          ),
      );
      final catalog = BilibiliCatalog(api, WbiSigner(api));

      for (final invalid in [
        {'result': <String, dynamic>{}, 'numPages': 1},
        {'result': <Object>[], 'numPages': 'two'},
        {'result': <Object>[], 'numPages': -1},
        {'result': <Object>[], 'numPages': 1.5},
        {'numPages': 1},
        {'result': <Object>[]},
      ]) {
        payload = invalid;
        await expectLater(
          catalog.search('audio'),
          throwsA(
            isA<AppFailure>().having(
              (failure) => failure.presentation.key,
              'message key',
              MessageKey.unexpectedResponse,
            ),
          ),
        );
      }
    },
  );
  for (final host in ['passport.bilibili.com', 'account.bilibili.com']) {
    test('QR generation accepts the verified $host login origin', () async {
      final api = BilibiliApi(
        Dio()
          ..httpClientAdapter = FixtureAdapter(
            (_) => response({
              'url':
                  'https://$host/h5/account-h5/auth/scan-web?qrcode_key=fixture',
              'qrcode_key': 'fixture',
            }),
          ),
      );
      final session = SessionController(BilibiliSession(api, MemoryVault()));
      addTearDown(session.dispose);
      await session.begin();
      expect(session.state, LoginState.waiting);
      expect(Uri.parse(session.qrUrl!).host, host);
      expect(api.cookieHeader(Uri.https('account.bilibili.com', '/')), isEmpty);
    });
  }
  for (final url in [
    'http://account.bilibili.com/scan',
    'https://account.bilibili.com.evil.invalid/scan',
    'https://evil.invalid/scan',
    'https://user@account.bilibili.com/scan',
    'https://account.bilibili.com:8443/scan',
  ]) {
    test('QR generation rejects untrusted login origin $url', () async {
      final api = BilibiliApi(
        Dio()
          ..httpClientAdapter = FixtureAdapter(
            (_) => response({'url': url, 'qrcode_key': 'fixture'}),
          ),
      );
      await expectLater(
        BilibiliSession(api, MemoryVault()).generate(),
        throwsA(isA<AppFailure>()),
      );
    });
  }
  test(
    'QR errors retain the safe provider cause rather than blaming network',
    () async {
      final api = BilibiliApi(
        Dio()
          ..httpClientAdapter = FixtureAdapter((_) => response({}, code: -352)),
      );
      final session = SessionController(BilibiliSession(api, MemoryVault()));
      addTearDown(session.dispose);
      await session.begin();
      expect(session.state, LoginState.error);
      expect(session.message, contains('risk control'));
      expect(session.qrUrl, isNull);
    },
  );
  test(
    'cookie scope respects path boundaries, expiry and rejects foreign domains',
    () {
      final api = BilibiliApi(Dio());
      api.restoreCookies([
        'scoped=fixture; Domain=.bilibili.com; Path=/x/private; Secure',
        'expired=fixture; Domain=.bilibili.com; Path=/; Max-Age=0',
        'foreign=fixture; Domain=example.com; Path=/',
      ]);
      expect(
        api.cookieHeader(Uri.https('api.bilibili.com', '/x/private/item')),
        'scoped=fixture',
      );
      expect(
        api.cookieHeader(Uri.https('api.bilibili.com', '/x/private-other')),
        isEmpty,
      );
      expect(api.cookieHeader(Uri.https('example.com', '/')), isEmpty);
    },
  );
  test('WBI matches documented vector including canonical ordering', () {
    final key = WbiSigner.mixin(
      '7cd084941338484aae1ad9425b84077c',
      '4932caff0ff746eab6f01bf08b70ac45',
    );
    expect(key, 'ea1db124af3c7062474693fa704f4ff8');
    final signed = WbiSigner.signWithKey(
      {'foo': '114', 'bar': '514', 'zab': 1919810},
      key,
      1702204169,
    );
    expect(signed['w_rid'], '8f6f2b5b3d485fe1886cec6a0be8c5d4');
    expect(
      WbiSigner.signWithKey({'q': "one !'()* two"}, key, 1)['q'],
      'one  two',
    );
  });
  test(
    'search is signed, keys cached, multipart/page import uses stable identities',
    () async {
      final adapter = FixtureAdapter(
        (o) => switch (o.uri.path) {
          '/x/web-interface/nav' => response(navData, code: -101),
          '/x/web-interface/wbi/search/type' => response({
            'result': [
              {'bvid': bv, 'title': '<em>A</em> book', 'author': 'Reader'},
            ],
            'numPages': 2,
          }),
          '/x/web-interface/view' => response(videoData),
          _ => throw StateError('Unexpected endpoint'),
        },
      );
      final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
      final catalog = BilibiliCatalog(api, WbiSigner(api));
      final page = await catalog.search('book');
      expect(page.tracks.single.title, 'A book');
      expect(page.hasMore, isTrue);
      await catalog.search('book', page: 2);
      expect(adapter.requests.where((r) => r.path.contains('/nav')).length, 1);
      expect(adapter.requests[1].uri.queryParameters['w_rid'], isNotEmpty);
      final tracks = await catalog.importSource(bv);
      expect(tracks.map((t) => t.cid), [101, 102]);
      expect(tracks.first.source, bv);
      final selected = await catalog.importSource(
        'https://www.bilibili.com/video/$bv?p=2',
      );
      expect(selected.single.cid, 102);
      await expectLater(
        catalog.importSource('https://www.bilibili.com.evil.invalid/video/$bv'),
        throwsA(isA<AppFailure>()),
      );
      await expectLater(
        catalog.importSource('http://www.bilibili.com/video/$bv'),
        throwsA(isA<AppFailure>()),
      );
    },
  );
  for (final kind in ['favorites', 'season', 'series']) {
    test(
      '$kind collection expands videos into editable chapter snapshots',
      () async {
        final adapter = FixtureAdapter((o) {
          if (o.uri.path == '/x/web-interface/view') return response(videoData);
          if (o.uri.path == '/x/series/series') {
            return response({
              'meta': {'series_id': 1, 'name': 'Book series'},
            });
          }
          return response({
            kind == 'favorites' ? 'medias' : 'archives': [
              {'bvid': bv, 'title': 'Book'},
            ],
            'has_more': false,
          });
        });
        final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
        final catalog = BilibiliCatalog(api, WbiSigner(api));
        final query = switch (kind) {
          'favorites' => 'fid=1',
          'season' => 'season_id=1',
          _ => 'series_id=1',
        };
        final tracks = await catalog.importSource(
          'https://space.bilibili.com/42/lists?$query',
        );
        expect(tracks.length, 2);
        expect(tracks[1].id, 'bilibili:$bv:102');
        if (kind != 'favorites') {
          final modern = await catalog.importSource(
            'https://space.bilibili.com/42/lists/1?type=$kind',
          );
          expect(modern.map((t) => t.id), tracks.map((t) => t.id));
        }
      },
    );
  }
  test(
    'resolver selects only returned audio and never gives CDN session cookies',
    () async {
      final adapter = FixtureAdapter((o) {
        if (o.uri.path.endsWith('/nav')) return response(navData, code: -101);
        return response({
          'dash': {
            'audio': [
              {
                'bandwidth': 200000,
                'baseUrl': 'https://upos-fixture.bilivideo.com/audio-high.m4s',
              },
              {
                'bandwidth': 64000,
                'base_url': 'https://upos-fixture.bilivideo.com/audio-low.m4s',
                'backup_url': [
                  'https://mirror1.bilivideo.com/audio-low.m4s',
                  'https://upos-fixture.bilivideo.com/audio-low.m4s',
                  'https://not-a-cdn.example/audio-low.m4s',
                  'https://mirror2.bilivideo.cn/audio-low.m4s',
                ],
              },
            ],
          },
        });
      });
      final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
      api.restoreCookies([
        'SESSDATA=fixture-only; Domain=.bilibili.com; Path=/; Secure',
      ]);
      final catalog = BilibiliCatalog(api, WbiSigner(api));
      final source = await catalog.resolve(
        const Track(
          id: 'x',
          title: 'Book',
          kind: SourceKind.bilibili,
          source: bv,
          cid: 101,
        ),
      );
      expect(source.uri, contains('audio-low'));
      expect(source.streamMirrors?.primary, [
        'https://mirror1.bilivideo.com/audio-low.m4s',
        'https://mirror2.bilivideo.cn/audio-low.m4s',
      ]);
      expect(source.headers.containsKey('Cookie'), isFalse);
      expect(
        api.cookieHeader(Uri.parse('https://upos-fixture.bilivideo.com/audio')),
        isEmpty,
      );
      expect(
        api.cookieHeader(Uri.parse('https://bilibili.com.evil.invalid/')),
        isEmpty,
      );
      expect(api.cookieHeader(Uri.parse('http://api.bilibili.com/')), isEmpty);
      expect(
        adapter.requests.first.headers['Cookie'],
        contains('fixture-only'),
      );
      expect(adapter.requests.first.followRedirects, isFalse);
    },
  );
  test('risk controls and access failures are explicit, never demo', () async {
    final api = BilibiliApi(
      Dio()
        ..httpClientAdapter = FixtureAdapter((_) => response({}, code: -352)),
    );
    final catalog = BilibiliCatalog(api, WbiSigner(api));
    await expectLater(
      catalog.importSource(bv),
      throwsA(
        isA<AppFailure>().having(
          (e) => e.message,
          'message',
          contains('risk control'),
        ),
      ),
    );
  });
  test(
    'QR waiting/scanned/confirmed persists secure cookie jar and logout clears it',
    () async {
      var pollCode = 86101;
      final adapter = FixtureAdapter((o) {
        if (o.uri.path.endsWith('/nav')) {
          return response({'isLogin': true, 'mid': 123});
        }
        if (o.uri.path.endsWith('/generate')) {
          return response({
            'url':
                'https://passport.bilibili.com/h5-app/passport/login/scan?qrcode_key=fixture',
            'qrcode_key': 'fixture',
          });
        }
        return response(
          {'code': pollCode, 'refresh_token': 'fixture-refresh'},
          headers: pollCode == 0
              ? {
                  'set-cookie': [
                    'SESSDATA=fixture; Domain=.bilibili.com; Path=/; Secure',
                    'bili_jct=fixture; Domain=.bilibili.com; Path=/; Secure',
                  ],
                }
              : {},
        );
      });
      final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
      final vault = MemoryVault();
      final session = SessionController(BilibiliSession(api, vault));
      await session.begin();
      expect(session.state, LoginState.waiting);
      await session.pollOnce();
      expect(session.state, LoginState.waiting);
      pollCode = 86090;
      await session.pollOnce();
      expect(session.state, LoginState.scanned);
      pollCode = 0;
      await session.pollOnce();
      expect(session.state, LoginState.signedIn);
      expect(session.accountId, '123');
      expect(vault.value, contains('refresh_token'));
      expect(
        api.cookieHeader(Uri.https('api.bilibili.com', '/')),
        contains('SESSDATA=fixture'),
      );
      await session.logout();
      expect(vault.value, isNull);
      expect(api.cookieHeader(Uri.https('api.bilibili.com', '/')), isEmpty);
      session.dispose();
    },
  );
  test('expired QR cannot produce a signed-in state', () async {
    final api = BilibiliApi(
      Dio()
        ..httpClientAdapter = FixtureAdapter(
          (o) => o.uri.path.endsWith('/generate')
              ? response({
                  'url': 'https://passport.bilibili.com/scan',
                  'qrcode_key': 'fixture',
                })
              : response({'code': 86038}),
        ),
    );
    final session = SessionController(BilibiliSession(api, MemoryVault()));
    await session.begin();
    await session.pollOnce();
    expect(session.state, LoginState.expired);
    expect(session.qrUrl, isNull);
    session.dispose();
  });
}
