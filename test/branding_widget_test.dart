import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/app/player_theme.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:bplayer/shared/widgets/brand_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fixture.dart';

void main() {
  for (final language in ['en', 'zh']) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'brand artwork is bounded and labeled: $language $brightness',
        (tester) async {
          tester.view.devicePixelRatio = 3;
          tester.view.physicalSize = const Size(1080, 2400);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          final semantics = tester.ensureSemantics();
          try {
            await tester.pumpWidget(
              MaterialApp(
                locale: Locale(language),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                theme: playerTheme(brightness),
                home: Scaffold(
                  body: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final variant in BrandVariant.values)
                          BrandMark(variant: variant, width: 160),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.bySemanticsLabel('BPlayer'), findsNWidgets(2));
            final tone = brightness == Brightness.dark ? 'dark' : 'light';
            for (final image in tester.widgetList<Image>(find.byType(Image))) {
              final provider = image.image as ResizeImage;
              expect(provider.width, lessThanOrEqualTo(512));
              expect(
                (provider.imageProvider as AssetImage).assetName,
                endsWith('-$tone.png'),
              );
              expect(image.fit, BoxFit.contain);
            }
            expect(tester.takeException(), isNull);
          } finally {
            semantics.dispose();
          }
        },
      );
    }
  }

  testWidgets('all selected marks have responsive application placements', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final services = fixture();
    await tester.pumpWidget(
      BPlayerApp(
        services: services,
        initialDestination: AppDestination.settings,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<BrandMark>(find.byType(BrandMark))
          .map((w) => w.variant),
      containsAll([BrandVariant.symbol, BrandVariant.lockup]),
    );
    for (final size in [
      const Size(700, 900),
      const Size(390, 844),
      const Size(360, 800),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(
      tester
          .widgetList<BrandMark>(find.byType(BrandMark))
          .map((w) => w.variant),
      containsAll([BrandVariant.symbol, BrandVariant.lockup]),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
}
