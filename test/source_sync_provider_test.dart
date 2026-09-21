// Sanitized existing community endpoint fixtures; snapshot safety reviewed 2026-09-21.
import 'package:bplayer/core/catalog_request.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_catalog.dart';
import 'package:bplayer/infrastructure/bilibili/wbi_signer.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'bilibili_contract_test.dart'
    show FixtureAdapter, response, videoData, bv;

void main() {
  late BilibiliCatalog catalog;
  late FixtureAdapter adapter;
  Map<String, dynamic> data = {};
  Map<String, dynamic> video = {};
  setUp(() {
    video = Map.from(videoData);
    data = {
      'meta': {'name': 'Real source album'},
      'archives': [
        {'bvid': bv, 'title': 'Video title'},
      ],
      'page': {'total': 1},
    };
    adapter = FixtureAdapter(
      (o) => response(o.uri.path == '/x/web-interface/view' ? video : data),
    );
    final api = BilibiliApi(Dio()..httpClientAdapter = adapter);
    catalog = BilibiliCatalog(api, WbiSigner(api));
  });

  test('cancelled preview never begins an HTTP request', () async {
    final request = CatalogRequest()..cancel();
    await expectLater(
      catalog.previewSource(bv, request: request),
      throwsA(isA<AppFailure>()),
    );
    expect(adapter.requests, isEmpty);
  });

  test(
    'changing totals across source pages invalidate the entire snapshot',
    () async {
      final api = BilibiliApi(
        Dio()
          ..httpClientAdapter = FixtureAdapter((options) {
            final page = int.parse(
              '${options.uri.queryParameters['page_num']}',
            );
            return response({
              'archives': List.generate(
                page == 1 ? 20 : 1,
                (i) => {
                  'bvid': 'BV${(page * 20 + i).toString().padLeft(10, '0')}',
                  'title': 'Chapter $i',
                },
              ),
              'page': {'total': page == 1 ? 21 : 22},
            });
          }),
      );
      final changing = BilibiliCatalog(api, WbiSigner(api));
      await expectLater(
        changing.previewSource(
          'https://space.bilibili.com/42/lists/12?type=season',
        ),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.presentation.key,
            'reason',
            MessageKey.sourceSyncIncomplete,
          ),
        ),
      );
    },
  );

  test(
    'multipart source uses album title, not first page title, in a single fetch',
    () async {
      final preview = await catalog.previewSource(
        '${'https://www.bilibili.com/video/$bv'}?token=do-not-persist&spm_id_from=tracking',
      );
      expect(preview.title, 'A book');
      expect(preview.tracks.first.title, 'Opening');
      expect(
        preview.source!.canonicalUrl,
        'https://www.bilibili.com/video/$bv',
      );
      expect(
        preview.provenance!.source.toJson().toString(),
        isNot(contains('token')),
      );
      expect(preview.isComplete, isTrue);
      expect(adapter.requests, hasLength(1));
    },
  );

  test(
    'page sources preserve exact stable page scope and reject invalid pages',
    () async {
      final preview = await catalog.previewSource(
        'https://www.bilibili.com/video/$bv?p=2',
      );
      expect(preview.tracks.single.cid, 102);
      expect(preview.title, 'A book');
      expect(preview.source!.page, 2);
      for (final page in ['0', '-1', 'invalid']) {
        await expectLater(
          catalog.previewSource('https://www.bilibili.com/video/$bv?p=$page'),
          throwsA(isA<AppFailure>()),
        );
      }
    },
  );

  test(
    'collection metadata and canonical source accompany complete expanded baseline',
    () async {
      final preview = await catalog.previewSource(
        'https://space.bilibili.com/42/lists/12?type=season&token=discard',
      );
      expect(preview.source!.kind, AlbumSourceKind.season);
      expect(
        preview.source!.canonicalUrl,
        'https://space.bilibili.com/42/lists/12?type=season',
      );
      expect(preview.title, 'Real source album');
      expect(preview.provenance!.tracks, hasLength(2));
    },
  );

  test(
    'truncated, malformed, unavailable and over-limit snapshots fail closed',
    () async {
      const url = 'https://space.bilibili.com/42/lists/12?type=season';
      for (final value in [
        {
          'archives': [],
          'page': {'total': 2},
        },
        {'archives': [], 'has_more': true},
        {
          'archives': [null],
        },
        {
          'page': {'total': 0},
        },
        {
          'archives': [
            {'bvid': bv},
          ],
          'page': {'total': 101},
        },
      ]) {
        data = Map<String, dynamic>.from(value);
        await expectLater(
          catalog.previewSource(url),
          throwsA(isA<AppFailure>()),
        );
      }
      video = {
        ...videoData,
        'pages': List.generate(
          501,
          (i) => {
            'cid': i + 1,
            'page': i + 1,
            'part': 'Chapter',
            'duration': 2,
          },
        ),
      };
      await expectLater(
        catalog.previewSource(bv),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.presentation.key,
            'limit',
            MessageKey.importLimit,
          ),
        ),
      );
      video = {
        ...videoData,
        'pages': [null],
      };
      await expectLater(catalog.previewSource(bv), throwsA(isA<AppFailure>()));
    },
  );

  test(
    'authoritatively empty source can preview removals, ambiguous empty cannot',
    () async {
      const url = 'https://space.bilibili.com/42/lists/12?type=season';
      data = {
        'meta': {'name': 'Empty source'},
        'archives': [],
        'page': {'total': 0},
      };
      final preview = await catalog.previewSource(url);
      expect(preview.isComplete, isTrue);
      expect(preview.provenance!.tracks, isEmpty);
      data = {'archives': []};
      await expectLater(catalog.previewSource(url), throwsA(isA<AppFailure>()));
    },
  );
}
