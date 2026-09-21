import 'dart:convert';
import 'dart:typed_data';

import 'package:bplayer/core/backup.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/backup/cloud_auth.dart';
import 'package:bplayer/infrastructure/backup/cloud_transport.dart';
import 'package:bplayer/infrastructure/backup/drive_backup_provider.dart';
import 'package:bplayer/infrastructure/backup/baidu_backup_provider.dart';
import 'package:dio/dio.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

class _Auth implements CloudAuth {
  @override
  bool get configured => true;
  @override
  Future<bool> isConnected() async => true;
  @override
  Future<void> connect() async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<String> token({bool forceRefresh = false}) async => 'test-token';
  @override
  void cancel() {}
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handle);
  final ResponseBody Function(RequestOptions) handle;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => handle(options);
  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object value, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(value),
  status,
  headers: {
    'content-type': ['application/json'],
  },
);

void main() {
  BackupArtifact artifact() => BackupArtifact(
    'test.bplayer-backup',
    Uint8List.fromList([1, 2, 3]),
    BackupPreview(
      createdAt: DateTime.utc(2026),
      albums: 0,
      chapters: 0,
      localChapters: 0,
    ),
  );

  test(
    'Google upload creates a new multipart file in the chosen folder',
    () async {
      final http = CloudTransport(
        client: Dio()
          ..httpClientAdapter = _Adapter((r) {
            expect(r.method, 'POST');
            expect(r.uri.path, '/upload/drive/v3/files');
            expect(r.uri.queryParameters['uploadType'], 'multipart');
            expect(r.contentType, startsWith('multipart/related; boundary='));
            final body = utf8.decode(r.data as Uint8List);
            expect(body, contains('"parents":["chosen"]'));
            expect(body, contains('"name":"test.bplayer-backup"'));
            return _json({'id': 'created'});
          }),
      );
      final provider = DriveBackupProvider(CloudDrive.google, _Auth(), http);
      await provider.upload(const CloudFolder('chosen', 'Chosen'), artifact());
      provider.dispose();
    },
  );

  test(
    'OneDrive creates folders and uploads with fail-on-conflict semantics',
    () async {
      var calls = 0;
      final http = CloudTransport(
        client: Dio()
          ..httpClientAdapter = _Adapter((r) {
            calls++;
            if (calls == 1) {
              expect(r.uri.path, '/v1.0/me/drive/root/children');
              expect(
                (r.data as Map)['@microsoft.graph.conflictBehavior'],
                'fail',
              );
              return _json({'id': 'chosen', 'name': 'Backups'});
            }
            expect(r.method, 'PUT');
            expect(
              r.uri.path,
              '/v1.0/me/drive/items/chosen:/test.bplayer-backup:/content',
            );
            expect(
              r.uri.queryParameters['@microsoft.graph.conflictBehavior'],
              'fail',
            );
            return _json({'id': 'created'});
          }),
      );
      final provider = DriveBackupProvider(CloudDrive.oneDrive, _Auth(), http);
      final folder = await provider.createFolder(
        await provider.root(),
        'Backups',
      );
      await provider.upload(folder, artifact());
      expect(calls, 2);
      provider.dispose();
    },
  );

  test(
    'Baidu upload discovers host and validates each uploaded chunk before create',
    () async {
      final methods = <String>[];
      final digest = md5.convert([1, 2, 3]).toString();
      final http = CloudTransport(
        client: Dio()
          ..httpClientAdapter = _Adapter((r) {
            final method = r.uri.queryParameters['method']!;
            methods.add(method);
            return switch (method) {
              'precreate' => _json({
                'errno': 0,
                'uploadid': 'upload-1',
                'block_list': [0],
              }),
              'locateupload' => _json({
                'error_code': 0,
                'servers': [
                  {'server': 'https://test.pcs.baidu.com'},
                ],
              }),
              'upload' => _json({'md5': digest}),
              'create' => _json({
                'errno': 0,
                'path': '/apps/BPlayer/test.bplayer-backup',
                'size': 3,
              }),
              _ => throw StateError('Unexpected method'),
            };
          }),
      );
      final provider = BaiduBackupProvider(_Auth(), http, appName: 'BPlayer');
      await provider.upload(await provider.root(), artifact());
      expect(methods, ['precreate', 'locateupload', 'upload', 'create']);
      provider.dispose();
    },
  );

  test(
    'Baidu resolves fresh metadata for a bounded private backup download',
    () async {
      var calls = 0;
      final http = CloudTransport(
        client: Dio()
          ..httpClientAdapter = _Adapter((r) {
            calls++;
            if (calls == 1) {
              expect(r.uri.queryParameters['method'], 'filemetas');
              return _json({
                'errno': 0,
                'info': [
                  {
                    'path': '/apps/BPlayer/test.bplayer-backup',
                    'dlink': 'https://test.pcs.baidu.com/file?signature=test',
                  },
                ],
              });
            }
            if (calls == 2) {
              expect(r.uri.queryParameters['signature'], 'test');
              expect(r.uri.queryParameters['access_token'], 'test-token');
              return ResponseBody.fromBytes(
                [],
                302,
                headers: {
                  'location': ['https://download.pcs.baidu.com/signed'],
                },
              );
            }
            expect(r.uri.host, 'download.pcs.baidu.com');
            expect(r.uri.queryParameters['access_token'], isNull);
            expect(r.headers['Authorization'], isNull);
            expect(r.headers['User-Agent'], 'pan.baidu.com');
            return ResponseBody.fromBytes([1, 2, 3], 200);
          }),
      );
      final provider = BaiduBackupProvider(_Auth(), http, appName: 'BPlayer');
      expect(
        await provider.download(
          const CloudBackupFile(
            '/apps/BPlayer/test.bplayer-backup',
            'test.bplayer-backup',
            3,
          ),
        ),
        [1, 2, 3],
      );
      provider.dispose();
    },
  );
  test(
    'Baidu rejects duplicate upload chunks before sending file data',
    () async {
      var calls = 0;
      final http = CloudTransport(
        client: Dio()
          ..httpClientAdapter = _Adapter((r) {
            calls++;
            return _json({
              'errno': 0,
              'uploadid': 'upload-1',
              'block_list': [0, 0],
            });
          }),
      );
      final provider = BaiduBackupProvider(_Auth(), http, appName: 'BPlayer');
      await expectLater(
        provider.upload(await provider.root(), artifact()),
        throwsA(isA<AppFailure>()),
      );
      expect(calls, 1);
      provider.dispose();
    },
  );

  test('Allowed redirects strip bearer credentials', () async {
    var calls = 0;
    final http = CloudTransport(
      client: Dio()
        ..httpClientAdapter = _Adapter((r) {
          calls++;
          if (calls == 1) {
            expect(r.headers.containsKey('Authorization'), isTrue);
            return ResponseBody.fromBytes(
              [],
              302,
              headers: {
                'location': ['https://test.pcs.baidu.com/signed'],
              },
            );
          }
          expect(r.headers['Authorization'], isNull);
          return ResponseBody.fromBytes([1], 200);
        }),
    );
    expect(
      await http.bytes(
        Uri.https('pan.baidu.com', '/file'),
        headers: {'Authorization': 'Bearer fixture'},
        allowRedirect: (uri) => uri.host == 'test.pcs.baidu.com',
      ),
      [1],
    );
    expect(calls, 2);
    http.dispose();
  });

  test('Drive paginates app-created folders and backup files only', () async {
    final http = CloudTransport(
      client: Dio()
        ..httpClientAdapter = _Adapter((r) {
          expect(r.uri.host, 'www.googleapis.com');
          expect(r.headers['Authorization'], 'Bearer test-token');
          expect(r.uri.queryParameters['pageToken'], 'page-2');
          return _json({
            'nextPageToken': 'page-3',
            'files': [
              {
                'id': 'folder',
                'name': 'Folder',
                'mimeType': 'application/vnd.google-apps.folder',
              },
              {
                'id': 'backup',
                'name': 'a.bplayer-backup',
                'size': '5',
                'mimeType': 'application/octet-stream',
              },
              {'id': 'other', 'name': 'photo.jpg', 'size': '9'},
            ],
          });
        }),
    );
    final provider = DriveBackupProvider(CloudDrive.google, _Auth(), http);
    final result = await provider.list(
      const CloudFolder('root', ''),
      page: 'page-2',
    );
    expect(result.folders.single.id, 'folder');
    expect(result.backups.single.id, 'backup');
    expect(result.nextPage, 'page-3');
    provider.dispose();
  });

  test(
    'OneDrive rejects pagination and download URLs outside provider origins',
    () async {
      var calls = 0;
      final http = CloudTransport(
        client: Dio()
          ..httpClientAdapter = _Adapter((r) {
            calls++;
            return _json({
              '@microsoft.graph.downloadUrl': 'https://evil.example/file',
            });
          }),
      );
      final provider = DriveBackupProvider(CloudDrive.oneDrive, _Auth(), http);
      await expectLater(
        provider.list(
          const CloudFolder('root', ''),
          page: 'https://evil.example/?token=steal',
        ),
        throwsA(isA<AppFailure>()),
      );
      expect(calls, 0);
      await expectLater(
        provider.download(const CloudBackupFile('id', 'a.bplayer-backup', 5)),
        throwsA(isA<AppFailure>()),
      );
      expect(calls, 1);
      provider.dispose();
    },
  );

  test('OneDrive signed download never receives the bearer token', () async {
    var calls = 0;
    final http = CloudTransport(
      client: Dio()
        ..httpClientAdapter = _Adapter((r) {
          calls++;
          if (calls == 1) {
            expect(r.headers['Authorization'], 'Bearer test-token');
            return _json({
              '@microsoft.graph.downloadUrl':
                  'https://test.files.1drv.com/file',
            });
          }
          expect(r.headers['Authorization'], isNull);
          return ResponseBody.fromBytes([1, 2, 3], 200);
        }),
    );
    final provider = DriveBackupProvider(CloudDrive.oneDrive, _Auth(), http);
    expect(
      await provider.download(
        const CloudBackupFile('id', 'a.bplayer-backup', 3),
      ),
      [1, 2, 3],
    );
    provider.dispose();
  });

  test(
    'HTTP error, malformed JSON and oversized response are explicit failures',
    () async {
      for (final response in [
        _json({}, status: 401),
        ResponseBody.fromString('not JSON', 200),
        ResponseBody.fromBytes(
          [1],
          200,
          headers: {
            'content-length': ['999999999'],
          },
        ),
      ]) {
        final http = CloudTransport(
          client: Dio()..httpClientAdapter = _Adapter((_) => response),
        );
        await expectLater(
          http.json(Uri.https('graph.microsoft.com', '/v1.0/me/drive')),
          throwsA(isA<AppFailure>()),
        );
        http.dispose();
      }
    },
  );

  test(
    'Baidu validates sandbox, pagination and provider permission errors',
    () async {
      var calls = 0;
      final http = CloudTransport(
        client: Dio()
          ..httpClientAdapter = _Adapter((r) {
            calls++;
            expect(r.uri.queryParameters['access_token'], 'test-token');
            return _json({'errno': 20013});
          }),
      );
      final provider = BaiduBackupProvider(_Auth(), http, appName: 'BPlayer');
      await expectLater(
        provider.list(const CloudFolder('/apps/Other', 'Other')),
        throwsA(isA<AppFailure>()),
      );
      await expectLater(
        provider.createFolder(
          const CloudFolder('/apps/BPlayer', ''),
          '../other',
        ),
        throwsA(isA<AppFailure>()),
      );
      expect(calls, 0);
      await expectLater(
        provider.list(await provider.root()),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.presentation.key,
            'key',
            MessageKey.cloudPermission,
          ),
        ),
      );
      provider.dispose();
    },
  );
}
