import 'package:bplayer/shared/widgets/artwork.dart';
import 'package:bplayer/features/player/player_queue.dart';
import 'package:bplayer/shared/widgets/brand_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../tool/artwork_fixture.dart';

void main() {
  testWidgets('branding fixture exposes the selected marks with no playback', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = (await tester.runAsync(
      () => createArtworkFixture(surface: 'branding'),
    ))!;
    await tester.pumpWidget(fixture.widget);
    await tester.pumpAndSettle();
    expect(fixture.services.player.current, isNull);
    expect(
      tester
          .widgetList<BrandMark>(find.byType(BrandMark))
          .map((w) => w.variant),
      [BrandVariant.symbol],
    );
    expect(find.byType(Banner), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(fixture.services.close);
  });
  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    for (final surface in [
      'collections',
      'videos',
      'related',
      'library',
      'album',
      'player',
      'queue',
      'import',
    ]) {
      testWidgets('original artwork native fixture renders $surface at $size', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final fixture = (await tester.runAsync(
          () => createArtworkFixture(surface: surface),
        ))!;
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(fixture.services.close);
        });
        await tester.pumpWidget(fixture.widget);
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 40));
        });
        await tester.pumpAndSettle();
        if (surface == 'queue') {
          expect(fixture.services.player.queue, hasLength(58));
          expect(fixture.services.player.index, 29);
          expect(find.byType(PlayerQueue), findsOneWidget);
          expect(find.byType(Scrollable), findsOneWidget);
          expect(find.text('QUEUE · 58 chapters'), findsOneWidget);
        }
        expect(find.byType(Banner), findsOneWidget);
        if (surface == 'player' && size.width < 600) {
          expect(
            find.byKey(const ValueKey('immersive-source-cover')),
            findsOneWidget,
          );
        } else {
          expect(find.byType(AlbumArtwork), findsWidgets);
        }
        expect(
          tester
              .widgetList<RawImage>(find.byType(RawImage))
              .where((image) => image.image != null),
          isNotEmpty,
        );
        expect(find.bySemanticsLabel('Cover image unavailable'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
