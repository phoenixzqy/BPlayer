import 'dart:convert';
import 'dart:io';

import 'package:bplayer/app/account_runtime.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/features/session/session_controller.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:bplayer/infrastructure/persistence/account_directory.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

import '../test/support/fakes.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('native account workspaces persist separately across A B A', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final root = await Directory.systemTemp.createTemp(
      'bplayer-accounts-native-',
    );
    final vault = MemoryVault();
    final credentials = jsonEncode({
      'cookies': ['SESSDATA=fixture; Domain=.bilibili.com; Path=/; Secure'],
    });
    var mid = 123;
    final http = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) => handler.resolve(
            Response(
              requestOptions: request,
              data: {
                'code': 0,
                'data': {'isLogin': true, 'mid': mid},
              },
            ),
          ),
        ),
      );
    final session = SessionController(
      BilibiliSession(BilibiliApi(http), vault),
    );
    final runtime = AccountRuntime(
      session: session,
      open: (_) =>
          AppServices.create(dataDirectory: root, accountSession: session),
    );
    addTearDown(() async {
      await runtime.close();
      runtime.dispose();
      http.close(force: true);
      await root.delete(recursive: true);
    });
    await runtime.start();
    expect(runtime.services, isNull);
    expect(await root.list().isEmpty, isTrue);

    Future<AppServices> login(int owner) async {
      mid = owner;
      await vault.write(credentials);
      await session.restore();
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (runtime.services == null &&
          !runtime.failed &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(runtime.failed, isFalse);
      return runtime.services!;
    }

    final a = await login(123);
    await a.library.create('Account A');
    await a.settings.setLanguage('zh');
    final saved = File(
      p.join(accountDirectory(root, '123').path, 'offline', 'saved.m4a'),
    );
    await saved.writeAsBytes([1, 2, 3, 4]);
    await a.repository.setOfflinePath('local-a', saved.path);
    await session.logout();
    expect(runtime.services, isNull);
    final b = await login(456);
    expect(b.library.albums, isEmpty);
    expect(b.settings.locale.languageCode, 'en');
    expect(b.downloads.items, isEmpty);
    expect(await b.repository.offlinePath('local-a'), isNull);
    await b.library.create('Account B');
    await session.logout();
    final returning = await login(123);
    expect(returning.library.albums.single.title, 'Account A');
    expect(returning.settings.locale.languageCode, 'zh');
    expect(await returning.repository.offlinePath('local-a'), saved.path);
    expect(await saved.readAsBytes(), [1, 2, 3, 4]);
    expect(returning.player.current, isNull);
    expect(await File(p.join(root.path, 'bplayer.sqlite')).exists(), isFalse);
  });
}
