import 'dart:async';

import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/bookmarks_sheet.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fixture.dart';
import 'support/fakes.dart';

const _note = Bookmark('track', Duration(seconds: 4), 'A note', id: 1);

Future<void> _sheet(
  WidgetTester tester, {
  List<Bookmark> bookmarks = const [_note],
  required Future<void> Function(Bookmark) onDelete,
  ValueChanged<Duration>? onSeek,
  String language = 'en',
  bool modal = false,
}) async {
  Widget sheet() => BookmarksSheet(
    bookmarks: bookmarks,
    onDelete: onDelete,
    onSeek: onSeek ?? (_) {},
  );
  await tester.pumpWidget(
    MaterialApp(
      locale: Locale(language),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: modal
            ? Builder(
                builder: (context) => TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => sheet(),
                  ),
                  child: const Text('Open bookmarks'),
                ),
              )
            : sheet(),
      ),
    ),
  );
  if (modal) {
    await tester.tap(find.text('Open bookmarks'));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('saved bookmarks can be deleted without seeking or pausing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final services = fixture();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    await services.player.start(DemoCatalog.decoderTracks, 0);
    await services.player.seek(const Duration(seconds: 4));
    await services.player.bookmark(label: 'A note');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: PlayerView(player: services.player)),
      ),
    );
    await tester.ensureVisible(find.byTooltip('Saved bookmarks'));
    await tester.tap(find.byTooltip('Saved bookmarks'));
    await tester.pumpAndSettle();
    expect(find.text('A note'), findsOneWidget);
    expect(find.byTooltip('Delete bookmark'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete bookmark'));
    await tester.pumpAndSettle();
    expect(find.text('A note'), findsNothing);
    expect(find.text('No bookmarks yet'), findsOneWidget);
    expect(
      await services.repository.bookmarks(services.player.current!.id),
      isEmpty,
    );
    expect(services.player.position.value, const Duration(seconds: 4));
    expect(services.player.isPlaying, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('duplicates are independent and tapping still seeks', (
    tester,
  ) async {
    final repository = MemoryLibrary();
    await repository.addBookmark(_note);
    await repository.addBookmark(_note);
    await repository.addBookmark(
      const Bookmark('other', Duration(seconds: 4), 'A note'),
    );
    final bookmarks = await repository.bookmarks('track');
    Duration? sought;
    await _sheet(
      tester,
      modal: true,
      bookmarks: bookmarks,
      onDelete: repository.deleteBookmark,
      onSeek: (position) => sought = position,
    );
    await tester.tap(find.byTooltip('Delete bookmark').first);
    await tester.pumpAndSettle();
    expect(find.text('A note'), findsOneWidget);
    expect((await repository.bookmarks('track')).single.id, bookmarks.last.id);
    expect(await repository.bookmarks('other'), hasLength(1));
    expect(sought, isNull);
    await tester.tap(find.text('A note'));
    expect(sought, _note.position);
  });

  testWidgets('pending deletion disables actions and commits only on success', (
    tester,
  ) async {
    final pending = Completer<void>();
    var calls = 0;
    await _sheet(
      tester,
      onDelete: (_) {
        calls++;
        return pending.future;
      },
    );
    await tester.tap(find.byTooltip('Delete bookmark'));
    await tester.tap(find.byTooltip('Delete bookmark'));
    await tester.pump();
    expect(find.text('A note'), findsOneWidget);
    expect(
      tester.widget<IconButton>(find.byType(IconButton)).onPressed,
      isNull,
    );
    expect(calls, 1);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('No bookmarks yet'), findsOneWidget);
  });

  testWidgets(
    'failed deletion keeps bookmark, reports error, and allows retry',
    (tester) async {
      var fail = true;
      final retry = Completer<void>();
      Duration? sought;
      await _sheet(
        tester,
        modal: true,
        onSeek: (position) => sought = position,
        onDelete: (_) async {
          if (fail) {
            throw const AppFailure.localized(MessageKey.operationFailed);
          }
          await retry.future;
        },
      );
      await tester.tap(find.byTooltip('Delete bookmark'));
      await tester.pumpAndSettle();
      expect(find.text('A note'), findsOneWidget);
      final error = find.descendant(
        of: find.byType(BookmarksSheet),
        matching: find.text('The operation failed. Please try again.'),
      );
      expect(error.hitTestable(), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(
        tester.widget<IconButton>(find.byType(IconButton)).onPressed,
        isNotNull,
      );
      fail = false;
      await tester.tap(find.byTooltip('Delete bookmark'));
      await tester.pump();
      expect(error, findsNothing);
      expect(find.text('A note'), findsOneWidget);
      expect(sought, isNull);
      retry.complete();
      await tester.pumpAndSettle();
      expect(find.text('A note'), findsNothing);
      expect(find.text('No bookmarks yet'), findsOneWidget);
      expect(error, findsNothing);
    },
  );

  for (final fails in [false, true]) {
    testWidgets('dismissal while deleting is safe, fails=$fails', (
      tester,
    ) async {
      final pending = Completer<void>();
      await _sheet(tester, modal: true, onDelete: (_) => pending.future);
      await tester.tap(find.byTooltip('Delete bookmark'));
      Navigator.of(tester.element(find.byType(BookmarksSheet))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(BookmarksSheet), findsNothing);
      if (fails) {
        pending.completeError(
          const AppFailure.localized(MessageKey.operationFailed),
        );
      } else {
        pending.complete();
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Open bookmarks'), findsOneWidget);
    });
  }

  testWidgets('delete action is reachable using keyboard navigation', (
    tester,
  ) async {
    await _sheet(tester, onDelete: (_) async {});
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('No bookmarks yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(390, 844),
    const Size(360, 800),
    const Size(700, 900),
    const Size(1280, 800),
  ]) {
    for (final language in ['en', 'zh']) {
      testWidgets('scrolled failure remains visible $size, $language, 200%', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final bookmarks = List.generate(
          100,
          (index) => Bookmark(
            'track',
            Duration(seconds: index),
            'Bookmark $index · 很长的书签标题 Long bookmark title '
                'with more text that must not clip the delete action',
            id: index + 1,
          ),
        );
        final retry = Completer<void>();
        var calls = 0;
        Duration? sought;
        await _sheet(
          tester,
          modal: true,
          language: language,
          bookmarks: bookmarks,
          onSeek: (position) => sought = position,
          onDelete: (bookmark) {
            expect(bookmark.id, 21);
            calls++;
            return calls == 1
                ? Future.error(
                    const AppFailure.localized(MessageKey.operationFailed),
                  )
                : retry.future;
          },
        );
        final list = find.descendant(
          of: find.byType(BookmarksSheet),
          matching: find.byType(Scrollable),
        );
        final row = find.byKey(const ValueKey<int?>(21));
        await tester.scrollUntilVisible(row, 200, scrollable: list);
        await tester.pumpAndSettle();
        final position = tester.state<ScrollableState>(list).position;
        expect(position.pixels, greaterThan(0));
        expect(find.byType(ListTile).evaluate().length, lessThan(100));
        final delete = find.descendant(
          of: row,
          matching: find.byType(IconButton),
        );
        await tester.tap(delete);
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(BookmarksSheet));
        final error = find.text(context.l10n.operationFailed);
        expect(error.hitTestable(), findsOneWidget);
        final bounds = tester.getRect(error);
        expect(bounds.top, greaterThanOrEqualTo(0));
        expect(bounds.bottom, lessThanOrEqualTo(size.height));
        expect(row, findsOneWidget);
        await tester.ensureVisible(delete);
        await tester.tap(delete);
        await tester.pump();
        expect(error, findsNothing);
        expect(row, findsOneWidget);
        expect(calls, 2);
        expect(sought, isNull);
        retry.complete();
        await tester.pumpAndSettle();
        expect(row, findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('bookmark controls fit $size, $language, 200% text', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final semantics = tester.ensureSemantics();
        var fail = true;
        await _sheet(
          tester,
          modal: true,
          language: language,
          bookmarks: const [
            Bookmark(
              'track',
              Duration(hours: 10),
              '很长的书签标题 Long bookmark title '
                  'with more text that must not clip the delete action',
              id: 1,
            ),
          ],
          onDelete: (_) async {
            if (fail) {
              throw const AppFailure.localized(MessageKey.operationFailed);
            }
          },
        );
        await tester.pumpAndSettle();
        final label = language == 'en' ? 'Delete bookmark' : '删除书签';
        expect(
          tester.getSemantics(find.byType(IconButton)),
          matchesSemantics(
            label: label,
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
            hasFocusAction: true,
            isFocusable: true,
          ),
        );
        final buttonSize = tester.getSize(find.byType(IconButton));
        expect(buttonSize.width, greaterThanOrEqualTo(48));
        expect(buttonSize.height, greaterThanOrEqualTo(48));
        await tester.tap(find.byTooltip(label));
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(BookmarksSheet));
        final error = find.descendant(
          of: find.byType(BookmarksSheet),
          matching: find.text(context.l10n.operationFailed),
        );
        expect(error.hitTestable(), findsOneWidget);
        expect(find.byTooltip(label).hitTestable(), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        fail = false;
        await tester.tap(find.byTooltip(label));
        await tester.pumpAndSettle();
        expect(error, findsNothing);
        expect(
          find.text(language == 'en' ? 'No bookmarks yet' : '暂无书签'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    }
  }
}
