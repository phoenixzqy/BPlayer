import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/bookmarks_sheet.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/bookmarks_fixture.dart' as capture;

void main() {
  testWidgets('capture reports a missing enabled delete action', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (value) {
            context = value;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(
      () => capture.pressVisibleBookmarkDelete(context),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Bookmark fixture has no visible enabled delete action.',
        ),
      ),
    );
  });

  for (final size in [
    const Size(390, 844),
    const Size(360, 800),
    const Size(700, 900),
    const Size(1280, 800),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('capture deletes a visible scrolled row $size, $scale', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        Bookmark? deleted;
        var seeks = 0;
        late BuildContext captureContext;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => Builder(
                      builder: (context) {
                        captureContext = context;
                        return BookmarksSheet(
                          bookmarks: List.generate(
                            100,
                            (index) => Bookmark(
                              'track',
                              Duration(seconds: index),
                              'Bookmark $index Long bookmark title',
                              id: index + 1,
                            ),
                          ),
                          onDelete: (bookmark) async {
                            deleted = bookmark;
                            throw const AppFailure.localized(
                              MessageKey.operationFailed,
                            );
                          },
                          onSeek: (_) => seeks++,
                        );
                      },
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final scrollable = find.descendant(
          of: find.byType(BookmarksSheet),
          matching: find.byType(Scrollable),
        );
        final position = tester.state<ScrollableState>(scrollable).position;
        position.jumpTo(1600);
        await tester.pumpAndSettle();
        final deletes = find.byType(IconButton);
        final viewportTop = tester.getRect(scrollable).top;
        final visibleCenter = tester.getCenter(deletes.hitTestable().first);
        position.jumpTo(position.pixels + visibleCenter.dy - viewportTop + 20);
        await tester.pumpAndSettle();
        final sheetBounds = tester.getRect(find.byType(BookmarksSheet));
        final cached = deletes.evaluate().where(
          (element) => sheetBounds.contains(
            tester.getCenter(find.byWidget(element.widget)),
          ),
        );
        expect(cached, isNotEmpty);
        final clipped = find.byWidget(cached.first.widget);
        expect(clipped.hitTestable(), findsNothing);
        final visible = deletes.hitTestable().first;
        final visibleRow = find.ancestor(
          of: visible,
          matching: find.byType(ListTile),
        );
        final expectedId =
            (tester.widget<ListTile>(visibleRow).key! as ValueKey<int?>).value;

        capture.pressVisibleBookmarkDelete(captureContext);
        await tester.pumpAndSettle();

        expect(deleted?.id, expectedId);
        expect(find.byKey(ValueKey(expectedId)), findsOneWidget);
        expect(
          find.text('The operation failed. Please try again.').hitTestable(),
          findsOneWidget,
        );
        expect(seeks, 0);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
