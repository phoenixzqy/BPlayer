import 'dart:async';

import 'package:bplayer/core/following.dart';
import 'package:bplayer/core/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/following_fixture.dart';

void main() {
  Future<FollowingFixture> mount(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    String locale = 'en',
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = (await tester.runAsync(
      () => createFollowingFixture(locale: locale, textScale: textScale),
    ))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
    });
    await tester.pumpWidget(fixture.widget);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('unfollow-creator:1')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    return fixture;
  }

  for (final size in [
    const Size(360, 800),
    const Size(390, 844),
    const Size(700, 900),
    const Size(1280, 800),
  ]) {
    for (final locale in ['en', 'zh']) {
      testWidgets('successful write clears obsolete error $size $locale', (
        tester,
      ) async {
        final fixture = await mount(
          tester,
          size: size,
          locale: locale,
          textScale: 2,
        );
        final creator = fixture.controller.followed.first;
        fixture.catalog.delayedRelationWrite = Completer<void>();
        final pending = fixture.controller.unfollowCreator(
          creator,
          expectedScopeRevision: fixture.controller.scopeRevision,
        );
        fixture.catalog.relationFailure = const AppFailure.localized(
          MessageKey.networkFailed,
        );
        await fixture.controller.openCreator(creator);
        await tester.pump();
        final error = find.text(
          locale == 'en'
              ? 'Bilibili network request failed. Check your connection and try again.'
              : '哔哩哔哩网络请求失败，请检查网络后重试。',
        );
        expect(error, findsOneWidget);
        fixture.catalog.delayedRelationWrite!.complete();
        await pending;
        await tester.pumpAndSettle();
        final action = find.byKey(const ValueKey('follow-creator'));
        await tester.scrollUntilVisible(
          action,
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tester.widget<FilledButton>(action).onPressed, isNotNull);
        expect(error, findsNothing);
        expect(fixture.controller.selected, creator);
        expect(fixture.controller.relation, CreatorRelation.notFollowing);
        expect(fixture.catalog.relationReads, [creator.id]);
        expect(fixture.catalog.relationWrites, [(creator.id, false)]);
        expect(tester.takeException(), isNull);
      });

      testWidgets('creator status survives a pending write $size $locale', (
        tester,
      ) async {
        final fixture = await mount(
          tester,
          size: size,
          locale: locale,
          textScale: 2,
        );
        final first = fixture.controller.followed[0];
        final second = fixture.controller.followed[1];
        fixture.catalog.relation = CreatorRelation.following;
        fixture.catalog.delayedRelationWrite = Completer<void>();
        final pending = fixture.controller.unfollowCreator(
          first,
          expectedScopeRevision: fixture.controller.scopeRevision,
        );
        await fixture.controller.openCreator(second);
        await tester.pump();
        expect(fixture.catalog.relationReads, [second.id]);
        expect(fixture.controller.changingRelation, isTrue);
        expect(find.byKey(const ValueKey('unfollow-creator')), findsNothing);
        fixture.catalog.delayedRelationWrite!.complete();
        await pending;
        await tester.pumpAndSettle();
        final action = find.byKey(const ValueKey('unfollow-creator'));
        await tester.scrollUntilVisible(
          action,
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(action, findsOneWidget);
        expect(fixture.controller.selected, second);
        expect(fixture.controller.relation, CreatorRelation.following);
        expect(tester.widget<OutlinedButton>(action).onPressed, isNotNull);
        expect(
          find.text(locale == 'en' ? 'Retry follow status' : '重试关注状态'),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('quick unfollow confirms without navigation $size $locale', (
        tester,
      ) async {
        final fixture = await mount(
          tester,
          size: size,
          locale: locale,
          textScale: 2,
        );
        final action = find.byKey(const ValueKey('unfollow-creator:1'));
        expect(tester.getSize(action).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(find.text(fixture.controller.followed.first.name), findsWidgets);
        expect(fixture.catalog.relationWrites, isEmpty);
        await tester.tap(
          find.widgetWithText(
            FilledButton,
            locale == 'en' ? 'Unfollow' : '取消关注',
          ),
        );
        await tester.pumpAndSettle();
        expect(fixture.catalog.relationWrites, [('1', false)]);
        expect(fixture.controller.selected, isNull);
        expect(fixture.controller.followed, hasLength(49));
        expect(fixture.controller.followingTotal, 52);
        expect(fixture.catalog.relationReads, isEmpty);
        expect(fixture.catalog.videoPages, isEmpty);
        expect(fixture.catalog.followingPages, [1]);
        expect(action, findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('canceling quick unfollow leaves the account untouched', (
    tester,
  ) async {
    final fixture = await mount(tester);
    await tester.tap(find.byKey(const ValueKey('unfollow-creator:1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fixture.catalog.relationWrites, isEmpty);
    expect(fixture.controller.followed, hasLength(50));
  });

  testWidgets('quick unfollow is labeled and keyboard reachable', (
    tester,
  ) async {
    final fixture = await mount(tester, size: const Size(1280, 800));
    final semantics = tester.ensureSemantics();
    try {
      await tester.pump();
      final action = find.byKey(const ValueKey('unfollow-creator:1'));
      expect(find.bySemanticsLabel('Unfollow'), findsWidgets);
      final icon = find.descendant(of: action, matching: find.byType(Icon));
      Focus.of(tester.element(icon)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Unfollow this creator?'), findsOneWidget);
      expect(fixture.catalog.relationWrites, isEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('local favorites keep stars but do not show list unfollow', (
    tester,
  ) async {
    final fixture = await mount(tester);
    final creator = fixture.controller.followed.first;
    await fixture.controller.toggleFavorite(creator);
    await fixture.controller.showFavorites(true);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(creator.name),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('unfollow-creator:1')), findsNothing);
    expect(find.byTooltip('Remove local favorite'), findsOneWidget);
    expect(fixture.catalog.relationWrites, isEmpty);
  });

  testWidgets('all row mutations disable while a write is pending', (
    tester,
  ) async {
    final fixture = await mount(tester);
    fixture.catalog.delayedRelationWrite = Completer<void>();
    await tester.tap(find.byKey(const ValueKey('unfollow-creator:1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Unfollow'));
    await tester.pump();
    for (final button in tester.widgetList<IconButton>(
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'Unfollow',
      ),
    )) {
      expect(button.onPressed, isNull);
    }
    await fixture.controller.loadFollowing(page: 2);
    expect(fixture.catalog.followingPages, [1]);
    fixture.catalog.delayedRelationWrite!.complete();
    await tester.pumpAndSettle();
    expect(fixture.controller.followed, hasLength(49));
  });

  testWidgets('failed quick unfollow retains row and exposes error', (
    tester,
  ) async {
    final fixture = await mount(tester);
    fixture.catalog.relationFailure = const AppFailure.localized(
      MessageKey.riskRejected,
    );
    await tester.tap(find.byKey(const ValueKey('unfollow-creator:1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Unfollow'));
    await tester.pumpAndSettle();
    expect(fixture.controller.followed, hasLength(50));
    expect(fixture.controller.followingTotal, 53);
    expect(fixture.controller.relationError?.key, MessageKey.riskRejected);
    await tester.scrollUntilVisible(
      find.text('Bilibili risk control rejected this request. Try later.'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('account changes invalidate an open unfollow confirmation', (
    tester,
  ) async {
    final fixture = await mount(tester);
    await tester.tap(find.byKey(const ValueKey('unfollow-creator:1')));
    await tester.pumpAndSettle();
    fixture.account.change(true);
    await fixture.controller.loadFollowing();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Unfollow'));
    await tester.pumpAndSettle();
    expect(fixture.catalog.relationWrites, isEmpty);
    expect(fixture.controller.followed, hasLength(50));
  });

  testWidgets('a following refresh disables quick unfollow', (tester) async {
    final fixture = await mount(tester);
    final pending = Completer<FollowingPage>();
    fixture.catalog.delayedFollowing = (_) => pending.future;
    final refresh = fixture.controller.loadFollowing();
    await tester.pump();
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('unfollow-creator:1')))
          .onPressed,
      isNull,
    );
    pending.complete(
      FollowingPage(
        fixture.controller.followed,
        accountId: '900',
        page: 1,
        total: 53,
      ),
    );
    await refresh;
    await tester.pumpAndSettle();
  });
}
