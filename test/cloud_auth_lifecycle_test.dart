import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bplayer/core/backup.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/backup/baidu_backup_provider.dart';
import 'package:bplayer/infrastructure/backup/cloud_auth.dart';
import 'package:bplayer/infrastructure/backup/cloud_transport.dart';
import 'package:bplayer/infrastructure/backup/drive_backup_provider.dart';
import 'package:bplayer/infrastructure/backup/google_cloud_authorization.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handle);
  final FutureOr<ResponseBody> Function(RequestOptions) handle;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async => handle(options);
  @override
  void close({bool force = false}) {}
}

class _Google implements NativeGoogleAuthorization {
  String? value = 'sdk-fresh';
  int silent = 0;
  int interactive = 0;
  final signingOut = Completer<void>();
  Completer<void>? releaseSignOut;
  final invalidated = <String>[];
  @override
  Future<String?> token({bool interactive = false}) async {
    if (interactive) {
      this.interactive++;
      value = 'sdk-connected';
    } else {
      silent++;
    }
    return value;
  }

  @override
  Future<void> invalidate(String token) async => invalidated.add(token);
  @override
  Future<void> signOut() async {
    signingOut.complete();
    await releaseSignOut?.future;
    value = null;
  }
}

class _HeldClearVault extends MemoryVault {
  final clearing = Completer<void>();
  final release = Completer<void>();
  @override
  Future<void> clear() async {
    clearing.complete();
    await release.future;
    await super.clear();
  }
}

ResponseBody _json(Object data, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(data),
  status,
  headers: {
    'content-type': ['application/json'],
  },
);

void main() {
  late DateTime now;
  late MemoryVault vault;
  late CloudTransport transport;
  late OAuthCloudAuth auth;
  late int calls;
  setUp(() {
    now = DateTime.utc(2026, 9, 21);
    calls = 0;
    vault = MemoryVault()
      ..value = jsonEncode({
        'access_token': 'fixture-old',
        'refresh_token': 'fixture-refresh',
        'expires_at': now
            .subtract(const Duration(seconds: 1))
            .millisecondsSinceEpoch,
      });
    transport = CloudTransport(
      client: Dio()
        ..httpClientAdapter = _Adapter((r) {
          calls++;
          expect((r.data as Map)['refresh_token'], 'fixture-refresh');
          return _json({
            'access_token': 'fixture-new',
            'refresh_token': 'rotated',
            'expires_in': 3600,
          });
        }),
    );
    auth = OAuthCloudAuth(
      drive: CloudDrive.oneDrive,
      clientId: 'fixture-client',
      transport: transport,
      completedText: () => 'Done',
      vault: vault,
      now: () => now,
    );
  });
  tearDown(() => transport.dispose());

  for (final heldStage in ['sdk', 'vault']) {
    test('new Google login waits for old $heldStage logout cleanup', () async {
      final heldVault = _HeldClearVault()..value = vault.value;
      final google = _Google();
      if (heldStage == 'sdk') google.releaseSignOut = Completer<void>();
      final native = OAuthCloudAuth(
        drive: CloudDrive.google,
        clientId: 'fixture',
        transport: transport,
        completedText: () => 'Done',
        vault: heldStage == 'vault' ? heldVault : vault,
        nativeGoogle: google,
        now: () => now,
      );
      final disconnecting = native.disconnect();
      await (heldStage == 'sdk'
          ? google.signingOut.future
          : heldVault.clearing.future);
      final connecting = native.connect();
      await Future<void>.delayed(Duration.zero);
      final prematureLogins = google.interactive;
      if (heldStage == 'sdk') {
        google.releaseSignOut!.complete();
      } else {
        heldVault.release.complete();
      }
      await Future.wait([disconnecting, connecting]);
      expect(prematureLogins, 0);
      expect(google.value, 'sdk-connected');
      expect(
        jsonDecode(
          (heldStage == 'vault' ? heldVault : vault).value!,
        )['access_token'],
        'sdk-connected',
      );
    });
  }

  test(
    'Baidu cancellation during hashing never starts a network upload',
    () async {
      vault.value = jsonEncode({
        'access_token': 'fixture-baidu',
        'expires_at': now.add(const Duration(days: 1)).millisecondsSinceEpoch,
      });
      transport.client.httpClientAdapter = _Adapter((r) {
        calls++;
        return _json(switch (r.uri.queryParameters['method']) {
          'precreate' => {'uploadid': 'fixture', 'block_list': []},
          'locateupload' => {
            'servers': [
              {'server': 'https://pcs.baidu.com'},
            ],
          },
          'create' => {'path': '/apps/BPlayer/test.bplayer-backup', 'size': 3},
          _ => {},
        });
      });
      final baidu = BaiduBackupProvider(
        OAuthCloudAuth(
          drive: CloudDrive.baidu,
          clientId: 'fixture',
          transport: transport,
          completedText: () => 'Done',
          vault: vault,
          now: () => now,
        ),
        transport,
        appName: 'BPlayer',
      );
      final pending = expectLater(
        baidu.upload(
          await baidu.root(),
          BackupArtifact(
            'test.bplayer-backup',
            Uint8List.fromList([1, 2, 3]),
            BackupPreview(
              createdAt: now,
              albums: 0,
              chapters: 0,
              localChapters: 0,
            ),
          ),
        ),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.presentation.key,
            'message',
            MessageKey.backupCancelled,
          ),
        ),
      );
      baidu.cancel();
      await pending;
      expect(calls, 0);
    },
  );

  test(
    'forced refresh cannot be satisfied by a concurrent cached-token read',
    () async {
      vault.value = jsonEncode({
        'access_token': 'fixture-old',
        'refresh_token': 'fixture-refresh',
        'expires_at': now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
      });
      expect(
        await Future.wait([auth.token(), auth.token(forceRefresh: true)]),
        ['fixture-old', 'fixture-new'],
      );
      expect(calls, 1);
    },
  );

  test(
    'concurrent expiry checks rotate once and persist replacement tokens',
    () async {
      expect(await Future.wait([auth.token(), auth.token(), auth.token()]), [
        'fixture-new',
        'fixture-new',
        'fixture-new',
      ]);
      expect(calls, 1);
      expect(await auth.isConnected(), isTrue);
      expect(calls, 1);
      final saved = jsonDecode(vault.value!) as Map;
      expect(saved['refresh_token'], 'rotated');
      expect(
        saved['expires_at'],
        now.add(const Duration(seconds: 3540)).millisecondsSinceEpoch,
      );
    },
  );

  test('restarted app refreshes with the rotated credential', () async {
    await auth.token();
    now = now.add(const Duration(hours: 2));
    transport.client.httpClientAdapter = _Adapter((r) {
      expect((r.data as Map)['refresh_token'], 'rotated');
      return _json({'access_token': 'after-restart', 'expires_in': 3600});
    });
    final restarted = OAuthCloudAuth(
      drive: CloudDrive.oneDrive,
      clientId: 'fixture-client',
      transport: transport,
      completedText: () => 'Done',
      vault: vault,
      now: () => now,
    );
    expect(await restarted.token(), 'after-restart');
    expect((jsonDecode(vault.value!) as Map)['refresh_token'], 'rotated');
  });

  test('invalid_grant is explicit, retains vault and does not loop', () async {
    final original = vault.value;
    transport.client.httpClientAdapter = _Adapter((r) {
      calls++;
      return _json({'error': 'invalid_grant'}, 400);
    });
    for (var i = 0; i < 2; i++) {
      await expectLater(
        auth.isConnected(),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.presentation.key,
            'message',
            MessageKey.cloudSessionExpired,
          ),
        ),
      );
    }
    expect(calls, 1);
    expect(vault.value, original);
  });

  test(
    'transient failure preserves credentials and permits later retry',
    () async {
      final original = vault.value;
      transport.client.httpClientAdapter = _Adapter((r) {
        calls++;
        return calls == 1
            ? _json({}, 503)
            : _json({'access_token': 'recovered', 'expires_in': 3600});
      });
      await expectLater(auth.token(), throwsA(isA<AppFailure>()));
      expect(vault.value, original);
      expect(await auth.token(), 'recovered');
      expect(calls, 2);
    },
  );

  test(
    'missing credentials and expired Baidu never attempt network renewal',
    () async {
      final baidu = OAuthCloudAuth(
        drive: CloudDrive.baidu,
        clientId: 'fixture',
        transport: transport,
        completedText: () => 'Done',
        vault: vault,
        now: () => now,
      );
      await expectLater(
        baidu.isConnected(),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.presentation.key,
            'message',
            MessageKey.cloudSessionExpired,
          ),
        ),
      );
      expect(calls, 0);
      await vault.clear();
      expect(await auth.isConnected(), isFalse);
      expect(calls, 0);
    },
  );

  test(
    'native Google delegates validity to SDK and invalidates rejected tokens',
    () async {
      final google = _Google();
      final native = OAuthCloudAuth(
        drive: CloudDrive.google,
        clientId: 'fixture',
        transport: transport,
        completedText: () => 'Done',
        vault: vault,
        nativeGoogle: google,
        now: () => now,
      );
      expect(await native.token(), 'sdk-fresh');
      google.value = 'sdk-renewed';
      expect(await native.token(forceRefresh: true), 'sdk-renewed');
      expect(google.invalidated, ['sdk-fresh']);
      expect(google.silent, 2);
      expect(calls, 0);
      google.value = null;
      await expectLater(
        native.isConnected(),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.presentation.key,
            'message',
            MessageKey.cloudSessionExpired,
          ),
        ),
      );
    },
  );

  test(
    'disconnect during refresh cannot resurrect saved credentials',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      transport.client.httpClientAdapter = _Adapter((r) async {
        entered.complete();
        await release.future;
        return _json({'access_token': 'too-late', 'expires_in': 3600});
      });
      final pending = expectLater(auth.token(), throwsA(isA<AppFailure>()));
      await entered.future;
      await auth.disconnect();
      release.complete();
      await pending;
      expect(vault.value, isNull);
    },
  );

  test('safe read recovers from early server rejection exactly once', () async {
    vault.value = jsonEncode({
      'access_token': 'fixture-old',
      'refresh_token': 'fixture-refresh',
      'expires_at': now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
    });
    var reads = 0;
    transport.client.httpClientAdapter = _Adapter((r) {
      if (r.uri.host == 'login.microsoftonline.com') {
        calls++;
        return _json({'access_token': 'fresh', 'expires_in': 3600});
      }
      reads++;
      return reads == 1 ? _json({}, 401) : _json({'value': []});
    });
    final provider = DriveBackupProvider(CloudDrive.oneDrive, auth, transport);
    expect((await provider.list(await provider.root())).backups, isEmpty);
    expect(reads, 2);
    expect(calls, 1);
  });

  test('repeated unauthorized read stops after one recovery attempt', () async {
    var reads = 0;
    transport.client.httpClientAdapter = _Adapter((r) {
      if (r.uri.host == 'login.microsoftonline.com') {
        calls++;
        return _json({'access_token': 'fresh', 'expires_in': 3600});
      }
      reads++;
      return _json({}, 401);
    });
    final provider = DriveBackupProvider(CloudDrive.oneDrive, auth, transport);
    await expectLater(
      provider.list(await provider.root()),
      throwsA(isA<AppFailure>()),
    );
    expect(reads, 2);
    expect(
      calls,
      2,
      reason: 'One initial expiry refresh, then one forced recovery',
    );
  });

  test(
    'folder creation is never replayed after an authorization failure',
    () async {
      vault.value = jsonEncode({
        'access_token': 'fixture-old',
        'refresh_token': 'fixture-refresh',
        'expires_at': now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
      });
      transport.client.httpClientAdapter = _Adapter((r) {
        calls++;
        expect(r.method, 'POST');
        expect(r.uri.host, 'graph.microsoft.com');
        return _json({}, 401);
      });
      final provider = DriveBackupProvider(
        CloudDrive.oneDrive,
        auth,
        transport,
      );
      await expectLater(
        provider.createFolder(await provider.root(), 'Backups'),
        throwsA(isA<AppFailure>()),
      );
      expect(calls, 1);
    },
  );
}
