import 'package:bplayer/shared/widgets/artwork.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../tool/artwork_fixture.dart';

void main() {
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
          await tester.scrollUntilVisible(
            find.text('QUEUE · 58 chapters'),
            160,
            scrollable: find
                .descendant(
                  of: find.byType(PlayerView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(find.text('QUEUE · 58 chapters'), findsOneWidget);
        }
        expect(find.byType(Banner), findsOneWidget);
        expect(find.byType(AlbumArtwork), findsWidgets);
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
