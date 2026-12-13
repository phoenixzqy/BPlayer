import 'package:bplayer/shared/widgets/tide_navigation_rail.dart';
import 'package:bplayer/shared/widgets/tide_bottom_navigation.dart';

import 'dart:async';

import 'package:bplayer/app/account_app.dart';
import 'package:bplayer/app/account_runtime.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/core/session.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fixture.dart';
import 'support/fakes.dart';
import '../tool/account_fixture.dart' as capture;

class AccountGateway implements IdentifiedSessionGateway {
  @override
  String? accountId;
  Completer<LoginState>? validation;
  @override
  Future<LoginState> restore() async =>
      validation?.future ??
      (accountId == null ? LoginState.signedOut : LoginState.signedIn);
  @override
  Future<LoginState> maintain() => restore();
  @override
  Future<void> logout() async => accountId = null;
  @override
  void cancelMaintenance() {}
  @override
  Future<QrChallenge> generate() async =>
      const QrChallenge('https://account.bilibili.com/fixture', 'fixture');
  @override
  Future<LoginState> poll(String key) => restore();
}

class HeldCloseLibrary extends MemoryLibrary {
  final closing = Completer<void>();
  final release = Completer<void>();
  @override
  Future<void> close() async {
    closing.complete();
    await release.future;
  }
}

class HeldResolver extends FakeResolver {
  bool hold = false;
  final entered = Completer<void>();
  final release = Completer<PlaybackSource>();
  @override
  Future<PlaybackSource> resolve(Track track) {
    if (!hold) return super.resolve(track);
    entered.complete();
    return release.future;
  }
}

class AccountEngine extends FakeEngine {
  @override
  Future<void> dispose() async {
    active = false;
    await super.dispose();
  }
}

Future<void> settleRuntime() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('confirmed session expiry unloads the active workspace', () async {
    var now = DateTime.utc(2026);
    final gateway = AccountGateway()..accountId = '1';
    final session = SessionController(gateway, now: () => now);
    final runtime = AccountRuntime(
      session: session,
      open: (_) async => fixture(session: session, ownsSession: false),
    );
    await runtime.start();
    expect(runtime.services, isNotNull);
    now = now.add(const Duration(minutes: 16));
    gateway.validation = Completer<LoginState>();
    final maintenance = session.maintain();
    gateway.validation!.complete(LoginState.expired);
    await maintenance;
    expect(runtime.services, isNull);
    await settleRuntime();
    expect(runtime.failed, isFalse);
    await runtime.close();
    runtime.dispose();
  });

  testWidgets('native screenshot fixture renders the production login gate', (
    tester,
  ) async {
    capture.main();
    await tester.pumpAndSettle();
    expect(find.text('Sign in to BPlayer'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final runtime = tester.widget<AccountApp>(find.byType(AccountApp)).runtime;
    await tester.pumpWidget(const SizedBox.shrink());
    final closing = runtime.close();
    await tester.pump();
    await closing;
    runtime.dispose();
  });

  test(
    'switch stops audio and drains a cancelled download before opening B',
    () async {
      final gateway = AccountGateway()..accountId = '1';
      final session = SessionController(gateway);
      final resolver = HeldResolver();
      final engine = AccountEngine();
      final owners = <String>[];
      final runtime = AccountRuntime(
        session: session,
        open: (id) async {
          owners.add(id);
          return fixture(
            session: session,
            ownsSession: false,
            engine: id == '1' ? engine : null,
            playbackResolver: id == '1' ? resolver : null,
          );
        },
      );
      await runtime.start();
      final first = runtime.services!;
      const track = Track(
        id: 'shared-track',
        title: 'Private chapter',
        kind: SourceKind.local,
        source: 'fixture.m4a',
      );
      await first.player.start([track], 0);
      expect(engine.active, isTrue);
      resolver.hold = true;
      final downloading = first.downloads.save(track);
      await resolver.entered.future;
      await session.logout();
      gateway.accountId = '2';
      await session.restore();
      await settleRuntime();
      expect(engine.active, isFalse);
      expect(owners, ['1']);
      expect(runtime.services, isNull);
      resolver.release.complete(const PlaybackSource('fixture.m4a'));
      await downloading;
      await settleRuntime();
      expect(first.downloads.items[track.id]!.state, DownloadState.cancelled);
      expect(owners, ['1', '2']);
      expect(runtime.services!.player.current, isNull);
      expect(runtime.services!.downloads.items, isEmpty);
      await runtime.close();
      runtime.dispose();
    },
  );

  test(
    'opens no workspace before verified login; A -> B -> A drains owners',
    () async {
      final gateway = AccountGateway();
      final session = SessionController(gateway);
      final opened = <String>[];
      final oldRepository = HeldCloseLibrary();
      final runtime = AccountRuntime(
        session: session,
        open: (id) async {
          opened.add(id);
          return fixture(
            session: session,
            ownsSession: false,
            repository: opened.length == 1 ? oldRepository : null,
          );
        },
      );
      await runtime.start();
      expect(opened, isEmpty);
      gateway.accountId = '1';
      await session.restore();
      await settleRuntime();
      final first = runtime.services!;
      expect(opened, ['1']);
      await session.logout();
      expect(runtime.services, isNull);
      await oldRepository.closing.future;
      gateway.accountId = '2';
      await session.restore();
      expect(opened, ['1'], reason: 'New owner waits for old storage to close');
      oldRepository.release.complete();
      await settleRuntime();
      expect(opened, ['1', '2']);
      expect(runtime.services, isNot(same(first)));
      await session.logout();
      gateway.accountId = '1';
      await session.restore();
      await settleRuntime();
      expect(opened, ['1', '2', '1']);
      await runtime.close();
      runtime.dispose();
    },
  );

  test(
    'logout during initialization closes stale workspace without publishing',
    () async {
      final gateway = AccountGateway()..accountId = '1';
      final session = SessionController(gateway);
      final pending = Completer<AppServices>();
      final runtime = AccountRuntime(
        session: session,
        open: (_) => pending.future,
      );
      final starting = runtime.start();
      await settleRuntime();
      await session.logout();
      final repo = HeldCloseLibrary();
      pending.complete(
        fixture(session: session, ownsSession: false, repository: repo),
      );
      await repo.closing.future;
      expect(runtime.services, isNull);
      repo.release.complete();
      await starting;
      expect(runtime.services, isNull);
      await runtime.close();
      runtime.dispose();
    },
  );

  test(
    'failed open is visible and retry never substitutes another account',
    () async {
      final gateway = AccountGateway()..accountId = '1';
      final session = SessionController(gateway);
      var fail = true;
      final runtime = AccountRuntime(
        session: session,
        open: (id) async {
          expect(id, '1');
          if (fail) throw StateError('Fixture storage failure');
          return fixture(session: session, ownsSession: false);
        },
      );
      await runtime.start();
      expect(runtime.failed, isTrue);
      expect(runtime.services, isNull);
      fail = false;
      runtime.retry();
      await settleRuntime();
      expect(runtime.failed, isFalse);
      expect(runtime.services, isNotNull);
      await runtime.close();
      runtime.dispose();
    },
  );

  for (final size in [
    const Size(390, 844),
    const Size(360, 800),
    const Size(700, 900),
    const Size(1280, 800),
  ]) {
    testWidgets('login gate replaces navigation and pushed routes at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final gateway = AccountGateway()..validation = Completer<LoginState>();
      final session = SessionController(gateway);
      var opens = 0;
      final workspace = Completer<AppServices>();
      final runtime = AccountRuntime(
        session: session,
        open: (_) async {
          opens++;
          return workspace.future;
        },
      );
      await tester.pumpWidget(AccountApp(runtime: runtime));
      await tester.pump();
      expect(opens, 0);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Sign in to BPlayer'), findsNothing);
      expect(find.text('Library'), findsNothing);
      expect(find.byType(TideNavigationRail), findsNothing);
      expect(find.byType(TideBottomNavigation), findsNothing);
      gateway.accountId = '1';
      gateway.validation!.complete(LoginState.signedIn);
      gateway.validation = null;
      await tester.pump();
      expect(opens, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Sign in to BPlayer'), findsNothing);
      workspace.complete(fixture(session: session, ownsSession: false));
      await tester.pumpAndSettle();
      expect(find.text('New album'), findsOneWidget);
      final context = tester.element(find.byType(Scaffold).first);
      unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Private account route')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Private account route'), findsOneWidget);
      await tester.runAsync(session.logout);
      await tester.pumpAndSettle();
      expect(find.text('Private account route'), findsNothing);
      expect(find.text('Sign in to BPlayer'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Private account route'), findsNothing);
      expect(find.byType(TideBottomNavigation), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(runtime.close);
      runtime.dispose();
    });
  }

  for (final outcome in ['signed out', 'expired', 'transport failure']) {
    testWidgets('startup $outcome settles to the login gate', (tester) async {
      final gateway = AccountGateway()..validation = Completer<LoginState>();
      final runtime = AccountRuntime(
        session: SessionController(gateway),
        open: (_) => throw StateError('No unverified workspace'),
      );
      await tester.pumpWidget(AccountApp(runtime: runtime));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Sign in to BPlayer'), findsNothing);
      if (outcome == 'transport failure') {
        gateway.validation!.completeError(
          const AppFailure.localized(MessageKey.sessionRestoreFailed),
        );
      } else {
        gateway.validation!.complete(
          outcome == 'expired' ? LoginState.expired : LoginState.signedOut,
        );
      }
      await tester.pumpAndSettle();
      expect(runtime.loading, isFalse);
      expect(runtime.services, isNull);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Sign in to BPlayer'), findsOneWidget);
      if (outcome == 'transport failure') {
        expect(runtime.session.state, LoginState.error);
        expect(
          runtime.session.statusMessage?.key,
          MessageKey.sessionRestoreFailed,
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(runtime.close);
      runtime.dispose();
    });
  }

  test('sign-out after a failed open restores the login gate', () async {
    final gateway = AccountGateway()..accountId = '1';
    final session = SessionController(gateway);
    final runtime = AccountRuntime(
      session: session,
      open: (_) async => throw StateError('Fixture storage failure'),
    );
    await runtime.start();
    expect(runtime.failed, isTrue);
    await session.logout();
    await settleRuntime();
    expect(runtime.failed, isFalse, reason: 'Signed out shows the login gate');
    expect(runtime.loading, isFalse);
    expect(runtime.services, isNull);
    await runtime.close();
    runtime.dispose();
  });

  testWidgets('expiry after a failed open shows the login gate', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = AccountGateway()..accountId = '1';
    final session = SessionController(gateway);
    final runtime = AccountRuntime(
      session: session,
      open: (_) async => throw StateError('Fixture storage failure'),
    );
    await tester.pumpWidget(AccountApp(runtime: runtime));
    await tester.runAsync(settleRuntime);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
    await tester.runAsync(session.logout);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Retry'), findsNothing);
    expect(find.text('Sign in to BPlayer'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(runtime.close);
    runtime.dispose();
  });

  testWidgets('signed-out gate follows the platform locale', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.localesTestValue = const [
      Locale('zh', 'CN'),
      Locale('en'),
    ];
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    final runtime = AccountRuntime(
      session: SessionController(AccountGateway()),
      open: (_) => throw StateError('No signed-out workspace'),
    );
    await tester.pumpWidget(AccountApp(runtime: runtime));
    await tester.pumpAndSettle();
    expect(find.text('登录 BPlayer'), findsOneWidget);
    expect(find.text('Sign in to BPlayer'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    final closing = runtime.close();
    await tester.pump();
    await closing;
    runtime.dispose();
  });

  testWidgets('unsupported platform locale falls back to English', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('fr', 'FR')];
    tester.platformDispatcher.localeTestValue = const Locale('fr', 'FR');
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    final runtime = AccountRuntime(
      session: SessionController(AccountGateway()),
      open: (_) => throw StateError('No signed-out workspace'),
    );
    await tester.pumpWidget(AccountApp(runtime: runtime));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to BPlayer'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    final closing = runtime.close();
    await tester.pump();
    await closing;
    runtime.dispose();
  });

  testWidgets('signed-out gate remains usable at 200 percent text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final runtime = AccountRuntime(
      session: SessionController(AccountGateway()),
      open: (_) => throw StateError('No signed-out workspace'),
    );
    await tester.pumpWidget(AccountApp(runtime: runtime));
    await tester.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, 'New login QR');
    await tester.scrollUntilVisible(button, 200);
    expect(button, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    final closing = runtime.close();
    await tester.pump();
    await closing;
    runtime.dispose();
  });
}
