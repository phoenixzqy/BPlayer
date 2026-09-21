import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_queue.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final tracks = List.generate(
    500,
    (index) => Track(
      id: '$index',
      title: 'Chapter $index - A long chapter title',
      kind: SourceKind.local,
      source: '$index.wav',
    ),
  );
  for (final language in ['en', 'zh']) {
    testWidgets('empty queue explains how to start in $language', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      Widget fixture(List<Track> items) => MaterialApp(
        locale: Locale(language),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: PlayerQueue(
            tracks: items,
            currentIndex: items.isEmpty ? 0 : 250,
            onSelect: (_) {},
          ),
        ),
      );
      await tester.pumpWidget(fixture(const []));
      await tester.pumpAndSettle();
      final message = tester
          .element(find.byType(PlayerQueue))
          .l10n
          .chooseChapter;
      expect(find.text(message), findsOneWidget);
      expect(find.byTooltip('Show current chapter'), findsNothing);
      await tester.pumpWidget(fixture(tracks));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('queue-250')), findsOneWidget);
      await tester.pumpWidget(fixture(const []));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'queue relocates after chapter changes and disables busy selection',
    (tester) async {
      var selected = false;
      Widget fixture(int index, bool enabled) => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: PlayerQueue(
            tracks: tracks,
            currentIndex: index,
            enabled: enabled,
            onSelect: (_) => selected = true,
          ),
        ),
      );
      await tester.pumpWidget(fixture(250, true));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('queue-250')), findsOneWidget);
      await tester.pumpWidget(fixture(499, false));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('queue-250')), findsNothing);
      final last = find.byKey(const ValueKey('queue-499'));
      expect(tester.widget<ListTile>(last).selected, isTrue);
      await tester.tap(last);
      expect(selected, isFalse);
      await tester.pumpWidget(fixture(0, true));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('queue-0')));
      expect(selected, isTrue);
    },
  );
  for (final size in [
    const Size(360, 800),
    const Size(390, 844),
    const Size(700, 900),
    const Size(1280, 800),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'full lazy queue locates current and reaches both ends at $size/$scale',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          int? selected;
          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: PlayerQueue(
                  tracks: tracks,
                  currentIndex: 250,
                  onSelect: (value) => selected = value,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final list = tester.widget<ListView>(
            find.byKey(const ValueKey('full-player-queue')),
          );
          final controller = list.controller!;
          final title = find.descendant(
            of: find.byKey(const ValueKey('queue-250')),
            matching: find.byType(Text),
          );
          final rowCenter =
              tester
                  .getRect(find.byKey(const ValueKey('full-player-queue')))
                  .top +
              250 * list.itemExtent! -
              controller.offset +
              list.itemExtent! / 2;
          expect(
            tester.getCenter(title).dy,
            closeTo(rowCenter, 1),
            reason:
                'Title must be centered in its allocated row, not top-aligned',
          );
          expect(
            tester
                .widget<ListTile>(find.byKey(const ValueKey('queue-250')))
                .selected,
            isTrue,
          );
          expect(find.byType(ListTile).evaluate().length, lessThan(20));
          controller.jumpTo(0);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('queue-0')));
          expect(selected, 0);
          controller.jumpTo(controller.position.maxScrollExtent);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('queue-499')));
          expect(selected, 499);
          await tester.tap(find.byTooltip('Show current chapter'));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('queue-250')), findsOneWidget);
          expect(find.byType(ListTile).evaluate().length, lessThan(20));
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
