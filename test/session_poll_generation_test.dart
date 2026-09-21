import 'dart:async';
import 'package:bplayer/core/session.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

class HeldSessionGateway implements SessionGateway {
  int generation = 0;
  final polls = <String>[];
  final oldPoll = Completer<LoginState>();
  final newPoll = Completer<LoginState>();
  @override
  Future<QrChallenge> generate() async {
    generation++;
    return QrChallenge(
      'https://passport.bilibili.com/scan/$generation',
      '$generation',
    );
  }

  @override
  Future<LoginState> poll(String key) async {
    polls.add(key);
    return key == '1' ? oldPoll.future : newPoll.future;
  }

  @override
  Future<LoginState> restore() async => LoginState.signedOut;
  @override
  Future<LoginState> maintain() => restore();
  @override
  void cancelMaintenance() {}
  @override
  Future<void> logout() async {}
}

void main() {
  testWidgets(
    'replacement QR polling progresses while an old request is held beyond its timer',
    (tester) async {
      final gateway = HeldSessionGateway();
      final session = SessionController(gateway);
      addTearDown(() {
        session.dispose();
        if (!gateway.oldPoll.isCompleted) {
          gateway.oldPoll.complete(LoginState.expired);
        }
        if (!gateway.newPoll.isCompleted) {
          gateway.newPoll.complete(LoginState.waiting);
        }
      });
      await session.begin();
      await tester.pump(const Duration(seconds: 3));
      expect(gateway.polls, ['1']);
      await session.begin();
      await tester.pump(const Duration(seconds: 4));
      expect(gateway.polls, ['1', '2']);
      gateway.oldPoll.complete(LoginState.expired);
      await tester.pump();
      expect(session.state, LoginState.waiting);
      await session.pollOnce();
      expect(gateway.polls, [
        '1',
        '2',
      ], reason: 'Old completion must not clear the new request ownership');
      gateway.newPoll.complete(LoginState.waiting);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(gateway.polls, ['1', '2', '2']);
      expect(session.qrUrl, endsWith('/2'));
      session.cancel();
      await tester.pump();
    },
  );
}
