import 'dart:async';

import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/core/backup.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/session.dart';
import 'package:bplayer/features/backup/backup_controller.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'responsive_widget_test.dart' show fixture;
import 'support/backup_fixture.dart';

class _Gateway implements SessionGateway {
  int checks = 0;
  bool cancelled = false;
  Object? failure;
  Completer<LoginState>? held;
  Completer<void>? heldLogout;
  @override
  Future<LoginState> maintain() async {
    checks++;
    if (failure != null) throw failure!;
    return held?.future ?? LoginState.signedIn;
  }

  @override
  Future<LoginState> restore() async => LoginState.signedIn;
  @override
  Future<void> logout() async => heldLogout?.future;
  @override
  void cancelMaintenance() => cancelled = true;
  @override
  Future<QrChallenge> generate() async =>
      const QrChallenge('https://account.bilibili.com/fixture', 'fixture');
  @override
  Future<LoginState> poll(String key) async => LoginState.waiting;
}

class _Cloud extends MemoryCloudBackup {
  _Cloud() : super(CloudDrive.oneDrive);
  int checks = 0;
  Object? sessionError;
  @override
  Future<bool> isConnected() async {
    checks++;
    if (sessionError != null) throw sessionError!;
    return connected;
  }
}

void main() {
  test(
    'automatic maintenance stays asleep until explicit logout completes',
    () async {
      final gateway = _Gateway()..heldLogout = Completer<void>();
      final controller = SessionController(gateway);
      addTearDown(controller.dispose);
      await controller.restore();
      final loggingOut = controller.logout();
      await controller.maintain();
      final checksDuringLogout = gateway.checks;
      gateway.heldLogout!.complete();
      await loggingOut;
      expect(checksDuringLogout, 0);
      expect(controller.state, LoginState.signedOut);
    },
  );

  testWidgets('startup and resume maintenance is nonblocking and throttled', (
    tester,
  ) async {
    var now = DateTime.utc(2026);
    final gateway = _Gateway()..held = Completer<LoginState>();
    final controller = SessionController(gateway, now: () => now);
    final services = fixture(session: controller);
    await tester.pumpWidget(BPlayerApp(services: services));
    await tester.pump();
    expect(find.text('A little space to listen.'), findsOneWidget);
    expect(gateway.checks, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(gateway.checks, 1);
    gateway.held!.complete(LoginState.signedIn);
    await tester.pumpAndSettle();
    gateway.held = null;
    now = now.add(const Duration(minutes: 15));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(gateway.checks, 2);
    expect(controller.signedIn, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
    expect(gateway.cancelled, isTrue);
  });

  test(
    'offline checks preserve signed-in state and expose a warning',
    () async {
      var now = DateTime.utc(2026);
      final gateway = _Gateway();
      final controller = SessionController(gateway, now: () => now);
      addTearDown(controller.dispose);
      await controller.maintain();
      final revision = controller.accountRevision;
      now = now.add(const Duration(minutes: 15));
      gateway.failure = const AppFailure.localized(MessageKey.networkFailed);
      await controller.maintain();
      expect(controller.signedIn, isTrue);
      expect(controller.accountRevision, revision);
      expect(controller.statusMessage!.key, MessageKey.networkFailed);
    },
  );

  test(
    'validated login remains usable if rotation fails on cold startup',
    () async {
      final gateway = _Gateway()
        ..failure = const SessionMaintenanceFailure(
          AppMessage(MessageKey.networkFailed),
        );
      final controller = SessionController(gateway);
      addTearDown(controller.dispose);
      await controller.maintain();
      expect(controller.signedIn, isTrue);
      expect(controller.statusMessage!.key, MessageKey.networkFailed);
    },
  );

  test('QR login and logout defeat stale maintenance completions', () async {
    final gateway = _Gateway()..held = Completer<LoginState>();
    final controller = SessionController(gateway);
    addTearDown(controller.dispose);
    final check = controller.maintain();
    await controller.logout();
    gateway.held!.complete(LoginState.signedIn);
    await check;
    expect(controller.state, LoginState.signedOut);
    await controller.begin();
    await controller.maintain();
    expect(gateway.checks, 1);
  });

  test(
    'cloud maintenance is bounded, never transfers files, preserves offline state',
    () async {
      var now = DateTime.utc(2026);
      final cloud = _Cloud()..connected = true;
      final controller = BackupController(
        store: MemoryBackupStore(),
        files: MemoryBackupFiles(),
        providers: [cloud],
        persistPlayback: () async {},
        now: () => now,
      );
      addTearDown(controller.dispose);
      await controller.select(cloud);
      controller.useFolder();
      final before = cloud.checks;
      await Future.wait([
        controller.maintainSessions(),
        controller.maintainSessions(),
      ]);
      await controller.maintainSessions();
      expect(cloud.checks, before + 1);
      expect(cloud.uploads, 0);
      cloud.sessionError = const AppFailure.localized(
        MessageKey.cloudRequestFailed,
      );
      now = now.add(const Duration(minutes: 15));
      await controller.maintainSessions();
      expect(controller.connected, isTrue);
      expect(controller.destination, isNotNull);
      expect(controller.message!.key, MessageKey.cloudRequestFailed);
      cloud.sessionError = const AppFailure.localized(
        MessageKey.cloudSessionExpired,
      );
      now = now.add(const Duration(minutes: 15));
      await controller.maintainSessions();
      expect(controller.connected, isFalse);
      expect(controller.destination, isNull);
      expect(controller.listing.backups, isEmpty);
    },
  );
}
