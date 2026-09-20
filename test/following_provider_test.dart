// Community relation.md, space.md, collection.md shapes verified 2026-09-20.
import 'dart:async';
import 'package:bplayer/core/following.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_catalog.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_creator_catalog.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_following_catalog.dart';
import 'package:bplayer/infrastructure/bilibili/wbi_signer.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'bilibili_contract_test.dart' show FixtureAdapter, response, navData, bv;

Matcher failure(MessageKey key) => isA<AppFailure>().having(
  (error) => error.presentation.key,
  'message key',
  key,
);

void main() {
  test(
    'rapid creator switches share one signing-key fetch and cancel obsolete video work',
    () async {
      final gate = Completer<void>();
      final paths = <String>[];
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            paths.add(options.uri.path);
            if (options.uri.path.endsWith('/nav')) {
              await gate.future;
              handler.resolve(
                Response(
                  requestOptions: options,
                  data: {'code': -101, 'data': navData},
                ),
              );
            } else {
              handler.resolve(
                Response(
                  requestOptions: options,
                  data: {
                    'code': 0,
                    'data': {
                      'page': {'pn': 1, 'ps': 30, 'count': 0},
                      'list': {'vlist': []},
                    },
                  },
                ),
              );
            }
          },
        ),
      );
      final api = BilibiliApi(dio);
      final catalog = BilibiliCreatorCatalog(api, WbiSigner(api));
      final abandoned = CatalogRequest();
      final old = expectLater(
        catalog.creatorVideos('42', request: abandoned),
        throwsA(isA<AppFailure>()),
      );
      final current = catalog.creatorVideos('43');
      abandoned.cancel();
      await Future<void>.delayed(Duration.zero);
      gate.complete();
      await old;
      expect((await current).videos, isEmpty);
      expect(paths.where((path) => path.endsWith('/nav')), hasLength(1));
      expect(paths.where((path) => path.endsWith('/arc/search')), hasLength(1));
      dio.close(force: true);
    },
  );

  test(
    'following derives current UID from nav and makes only bounded GET requests',
    () async {
      final adapter = FixtureAdapter((request) {
        if (request.uri.path.endsWith('/nav')) {
          return response({'isLogin': true, 'mid': 42});
        }
        return response({
          'total': 51,
          'list': [
            {
              'mid': 11,
              'uname': 'Original reader',
              'face': 'http://i0.hdslb.com/bfs/face/reader.jpg',
              'sign': 'Not retained',
            },
          ],
        });
      });
      final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
      final catalog = BilibiliFollowingCatalog(api);
      final first = await catalog.followings();
      expect(first.accountId, '42');
      expect(first.creators.single.id, '11');
      expect(first.creators.single.avatar!.uri.scheme, 'https');
      expect(first.hasMore, isTrue);
      final second = await catalog.followings(
        page: 2,
        expectedAccountId: first.accountId,
      );
      expect(second.hasMore, isFalse);
      expect(
        adapter.requests.every((request) => request.method == 'GET'),
        isTrue,
      );
      expect(adapter.requests[1].uri.queryParameters, {
        'vmid': '42',
        'pn': '1',
        'ps': '50',
        'order_type': '',
      });
      expect(adapter.requests[3].uri.queryParameters['pn'], '2');
      await expectLater(
        catalog.followings(expectedAccountId: '900'),
        throwsA(failure(MessageKey.followingAccountChanged)),
      );
      expect(adapter.requests.last.uri.path, '/x/web-interface/nav');
      expect(adapter.requests, hasLength(5));
    },
  );

  test(
    'signed-out nav is not used to fetch another user’s public following',
    () async {
      final adapter = FixtureAdapter(
        (_) => response({'isLogin': false}, code: -101),
      );
      final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
      await expectLater(
        BilibiliFollowingCatalog(api).followings(),
        throwsA(failure(MessageKey.loginRequired)),
      );
      expect(adapter.requests, hasLength(1));
    },
  );

  for (final entry in {
    -101: MessageKey.loginRequired,
    -352: MessageKey.riskRejected,
    22115: MessageKey.restrictedContent,
  }.entries) {
    test('relationship API failure ${entry.key} stays explicit', () async {
      final api = BilibiliApi(
        Dio()
          ..httpClientAdapter = FixtureAdapter(
            (request) => request.uri.path.endsWith('/nav')
                ? response({'isLogin': true, 'mid': 42})
                : response({}, code: entry.key),
          ),
      );
      await expectLater(
        BilibiliFollowingCatalog(api).followings(),
        throwsA(failure(entry.value)),
      );
    });
  }

  for (final data in [
    {'total': 4, 'list': <Object>[]},
    {'total': -1, 'list': <Object>[]},
    {'total': 0, 'list': null},
    {
      'total': 1,
      'list': [
        {'mid': 'not-an-id', 'uname': 'Reader'},
      ],
    },
  ]) {
    test('malformed following is not a successful empty sync: $data', () async {
      final api = BilibiliApi(
        Dio()
          ..httpClientAdapter = FixtureAdapter(
            (request) => request.uri.path.endsWith('/nav')
                ? response({'isLogin': true, 'mid': 42})
                : response(data),
          ),
      );
      await expectLater(
        BilibiliFollowingCatalog(api).followings(),
        throwsA(isA<AppFailure>()),
      );
    });
  }

  test('cancelled nav cannot continue into a relationship read', () async {
    final request = CatalogRequest();
    final adapter = FixtureAdapter((_) {
      request.cancel();
      return response({'isLogin': true, 'mid': 42});
    });
    final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
    await expectLater(
      BilibiliFollowingCatalog(api).followings(request: request),
      throwsA(isA<AppFailure>()),
    );
    expect(adapter.requests, hasLength(1));
  });

  test(
    'creator videos use signed WBI pagination and sanitized stable metadata',
    () async {
      final adapter = FixtureAdapter(
        (request) => request.uri.path.endsWith('/nav')
            ? response(navData, code: -101)
            : response({
                'page': {'pn': 2, 'ps': 30, 'count': 31},
                'list': {
                  'vlist': [
                    {
                      'bvid': bv,
                      'title': '<em>Chapter</em>',
                      'author': 'Reader',
                      'pic': '//i1.hdslb.com/bfs/archive/cover.jpg',
                      'length': '12:30',
                    },
                  ],
                },
                'is_risk': false,
                'gaia_res_type': 0,
              }),
      );
      final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
      final result = await BilibiliCreatorCatalog(
        api,
        WbiSigner(api),
      ).creatorVideos('42', page: 2);
      expect(result.hasMore, isFalse);
      expect(result.videos.single.title, 'Chapter');
      expect(result.videos.single.source, bv);
      expect(result.videos.single.cover!.uri.scheme, 'https');
      final query = adapter.requests.last.uri.queryParameters;
      expect(adapter.requests.last.uri.path, '/x/space/wbi/arc/search');
      expect(query['mid'], '42');
      expect(query['pn'], '2');
      expect(query['ps'], '30');
      expect(query['w_rid'], isNotEmpty);
      expect(query.containsKey('search_type'), isFalse);
    },
  );

  test('creator risk challenge is not an empty video list', () async {
    for (final challenge in [
      {'is_risk': true},
      {'gaia_res_type': 1},
    ]) {
      final api = BilibiliApi(
        Dio()
          ..httpClientAdapter = FixtureAdapter(
            (request) => request.uri.path.endsWith('/nav')
                ? response(navData, code: -101)
                : response({
                    ...challenge,
                    'page': {'pn': 1, 'ps': 30, 'count': 0},
                    'list': {'vlist': []},
                  }),
          ),
      );
      await expectLater(
        BilibiliCreatorCatalog(api, WbiSigner(api)).creatorVideos('42'),
        throwsA(failure(MessageKey.verificationRequired)),
      );
    }
  });

  test(
    'creator collections reuse catalog parsing without the old 25-page discovery cap',
    () async {
      final adapter = FixtureAdapter(
        (_) => response({
          'items_lists': {
            'page': {'page_num': 26, 'page_size': 20, 'total': 521},
            'seasons_list': [
              {
                'meta': {
                  'season_id': 520,
                  'name': 'Later collection',
                  'total': 2,
                },
              },
            ],
            'series_list': [],
          },
        }),
      );
      final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
      final signer = WbiSigner(api);
      final result = await BilibiliCreatorCatalog(
        api,
        signer,
      ).creatorCollections('42', page: 26);
      final shared = await BilibiliCatalog(
        api,
        signer,
      ).collections('42', page: 26);
      expect(result.hasMore, isTrue);
      expect(
        result.collections.single.source,
        shared.collections.single.source,
      );
      expect(adapter.requests.last.uri.queryParameters['page_num'], '26');
    },
  );
}
