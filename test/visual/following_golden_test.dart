@Tags(['visual'])
@TestOn('windows')
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/following_fixture.dart';

void main() {
  setUpAll(() async {
    final font = await File('test/visual/fonts/NotoSansSC.ttf').readAsBytes();
    for (final family in ['Segoe UI', 'Roboto', 'Arial', 'Microsoft YaHei']) {
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(font)))).load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('successful unfollow supersedes read error $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = (await tester.runAsync(
        () => createFollowingFixture(
          surface: 'after-read-error',
          locale: 'zh',
          textScale: 2,
        ),
      ))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(fixture.close);
      });
      const surface = ValueKey('relation-recovery-golden');
      await tester.pumpWidget(
        RepaintBoundary(key: surface, child: fixture.widget),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        for (final element in find.byType(Image).evaluate()) {
          await precacheImage((element.widget as Image).image, element);
        }
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('follow-creator')), findsOneWidget);
      expect(fixture.controller.relationError, isNull);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byKey(surface),
        matchesGoldenFile(
          'goldens/following-recovered-zh-${size.width.toInt()}x${size.height.toInt()}.png',
        ),
      );
    });

    testWidgets('following quick actions $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = (await tester.runAsync(
        () => createFollowingFixture(locale: 'zh'),
      ))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(fixture.close);
      });
      const surface = ValueKey('following-golden');
      await tester.pumpWidget(
        RepaintBoundary(key: surface, child: fixture.widget),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        for (final element in find.byType(Image).evaluate()) {
          await precacheImage((element.widget as Image).image, element);
        }
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('unfollow-creator:1')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byKey(surface),
        matchesGoldenFile(
          'goldens/following-zh-${size.width.toInt()}x${size.height.toInt()}.png',
        ),
      );
    });
  }
}
