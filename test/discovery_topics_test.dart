import 'dart:io';

import 'package:bplayer/core/catalog.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/discovery/discovery_view.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_catalog.dart';
import 'package:bplayer/infrastructure/bilibili/wbi_signer.dart';
import 'package:bplayer/infrastructure/persistence/file_preferences.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'bilibili_contract_test.dart' show FixtureAdapter, navData, response, bv;
import 'support/fakes.dart';

void main() {
  late BilibiliCatalog catalog;
  final searches = <Map<String, String>>[];
  var trends = 0;
  setUp(() {
    searches.clear();
    trends = 0;
    final api = BilibiliApi(
      Dio()
        ..httpClientAdapter = FixtureAdapter((request) {
          final uri = request.uri;
          if (uri.path.endsWith('/nav')) return response(navData, code: -101);
          if (uri.path.endsWith('/rcmd')) return response({'item': []});
          if (uri.path.endsWith('/square')) {
            trends++;
            return response({
              'trending': {
                'list': [
                  {'keyword': 'Trending song'},
                ],
              },
            });
          }
          searches.add(uri.queryParameters);
          return response({
            'numPages': 2,
            'result': [
              {
                'bvid': bv,
                'title': uri.queryParameters['keyword'],
                'mid': 42,
                'author': 'Reader',
              },
            ],
          });
        }),
    );
    catalog = BilibiliCatalog(api, WbiSigner(api));
  });

  test(
    'categories isolate pages, free searches and account preferences',
    () async {
      final root = await Directory.systemTemp.createTemp('bplayer-topics');
      addTearDown(() => root.delete(recursive: true));
      FilePreferences store(int account) =>
          FilePreferences(File('${root.path}/$account/prefs'));
      final controller = DiscoveryController(live: catalog, store: store(1));
      addTearDown(controller.dispose);
      await controller.selectCategory(DiscoveryCategory.music);
      expect(controller.results.single.title, '音乐');
      expect(searches.single['tids'], '3');
      await controller.search('', more: true);
      expect(searches.last['page'], '2');
      expect(controller.hasMore, isFalse);
      await controller.selectCategory(DiscoveryCategory.novels);
      expect(controller.results.single.title, '有声小说');
      await controller.selectCategory(DiscoveryCategory.music);
      expect(searches, hasLength(3));
      await controller.submit('音乐');
      expect(searches.last.containsKey('tids'), isFalse);
      await controller.submit('');
      expect(controller.hasMore, isFalse);
      final restored = DiscoveryController(live: catalog, store: store(1));
      addTearDown(restored.dispose);
      await restored.activate();
      expect(restored.category, DiscoveryCategory.music);
      expect(await store(2).readCategory(), DiscoveryCategory.recommended);
      expect(trends, 0);
    },
  );

  testWidgets('chips give way to hot searches only on focus', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final controller = DiscoveryController(live: catalog);
    final library = LibraryController(MemoryLibrary());
    addTearDown(controller.dispose);
    addTearDown(library.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: DiscoveryView(
            discovery: controller,
            library: library,
            onImported: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(trends, 0);
    await tester.ensureVisible(find.text('Novels'));
    await tester.tap(find.text('Novels'));
    await tester.pumpAndSettle();
    expect(controller.category, DiscoveryCategory.novels);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);
    await tester.tap(find.text('Trending song'));
    await tester.pumpAndSettle();
    expect(controller.query, 'Trending song');
    expect(find.byType(ChoiceChip), findsNWidgets(10));
    expect(trends, 1);
    for (final size in [
      const Size(360, 800),
      const Size(700, 900),
      const Size(1280, 800),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
