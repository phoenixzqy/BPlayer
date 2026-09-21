import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../../core/backup.dart';
import '../../core/models.dart';
import 'cloud_auth.dart';
import 'cloud_transport.dart';

class BaiduBackupProvider implements CloudBackupProvider {
  BaiduBackupProvider(this.auth, this.http, {required this.appName});
  final CloudAuth auth;
  final CloudTransport http;
  final String appName;
  int _generation = 0;
  void _active(int generation) {
    if (generation != _generation) {
      throw const AppFailure.localized(MessageKey.backupCancelled);
    }
  }

  @override
  CloudDrive get drive => CloudDrive.baidu;
  @override
  bool get configured => auth.configured && appName.isNotEmpty;
  @override
  Future<bool> isConnected() => auth.isConnected();
  @override
  Future<void> connect() => auth.connect();
  @override
  Future<void> disconnect() {
    cancel();
    return auth.disconnect();
  }

  @override
  void cancel() {
    _generation++;
    http.cancel();
    auth.cancel();
  }

  @override
  void dispose() {
    cancel();
    http.dispose();
  }

  String get _root => '/apps/${folderName(appName)}';
  String _path(String value) {
    if ((value != _root && !value.startsWith('$_root/')) ||
        value.split('/').any((part) => part == '..' || part == '.') ||
        value.contains('\\') ||
        value.contains('\u0000')) {
      throw const AppFailure.localized(MessageKey.cloudPermission);
    }
    return value;
  }

  static bool _baiduHost(Uri uri) =>
      uri.host == 'baidu.com' ||
      uri.host.endsWith('.baidu.com') ||
      uri.host.endsWith('.baidupcs.com');

  Map<String, dynamic> _check(Map<String, dynamic> data) {
    final code = data['errno'] ?? data['error_code'];
    if (code != null && code != 0) {
      throw AppFailure.localized(switch (code) {
        110 || 111 || 31045 => MessageKey.cloudSessionExpired,
        20012 => MessageKey.cloudRateLimited,
        20011 || 20013 || 31024 => MessageKey.cloudPermission,
        -8 || 31061 => MessageKey.cloudConflict,
        _ => MessageKey.cloudRequestFailed,
      });
    }
    return data;
  }

  Future<Map<String, dynamic>> _api(
    int generation,
    String method, {
    Map<String, String> query = const {},
    Map<String, Object?>? body,
    String endpoint = 'file',
  }) async {
    _active(generation);
    final token = await auth.token();
    _active(generation);
    final result = _check(
      await http.json(
        Uri.https('pan.baidu.com', '/rest/2.0/xpan/$endpoint', {
          'method': method,
          'access_token': token,
          ...query,
        }),
        method: body == null ? 'GET' : 'POST',
        data: body,
        headers: const {'User-Agent': 'pan.baidu.com'},
        contentType: body == null ? null : 'application/x-www-form-urlencoded',
      ),
    );
    _active(generation);
    return result;
  }

  @override
  Future<CloudFolder> root() async => CloudFolder(_root, appName);
  @override
  Future<CloudListing> list(CloudFolder folder, {String? page}) async {
    http.begin();
    final offset = int.tryParse(page ?? '0');
    if (offset == null || offset < 0 || offset > 100000) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    final data = await _api(
      _generation,
      'list',
      query: {
        'dir': _path(folder.id),
        'start': '$offset',
        'limit': '100',
        'order': 'name',
      },
    );
    final rows = cloudRows(data, 'list');
    final folders = <CloudFolder>[];
    final backups = <CloudBackupFile>[];
    for (final row in rows) {
      final path = _path(cloudText(row, 'path'));
      final name = cloudText(row, 'server_filename');
      if (row['isdir'] == 1) {
        folders.add(CloudFolder(path, name));
      } else if (name.endsWith(backupExtension)) {
        final size = row['size'];
        if (size is! int || size < 0) {
          throw const AppFailure.localized(MessageKey.cloudProtocol);
        }
        backups.add(CloudBackupFile(path, name, size));
      }
    }
    return CloudListing(
      folders: folders,
      backups: backups,
      nextPage: rows.length == 100 ? '${offset + 100}' : null,
    );
  }

  @override
  Future<CloudFolder> createFolder(CloudFolder parent, String name) async {
    http.begin();
    name = folderName(name);
    final path = '${_path(parent.id)}/$name';
    final data = await _api(
      _generation,
      'create',
      body: {'path': path, 'isdir': 1, 'rtype': 0},
    );
    return CloudFolder(_path(cloudText(data, 'path')), name);
  }

  @override
  Future<void> upload(CloudFolder folder, BackupArtifact backup) async {
    final generation = _generation;
    http.begin();
    if (backup.bytes.length > maxBackupBytes) {
      throw const AppFailure.localized(MessageKey.backupTooLarge);
    }
    final path = '${_path(folder.id)}/${folderName(backup.name)}';
    final bytes = backup.bytes;
    final hashes = await Isolate.run(
      () => [
        for (var start = 0; start < bytes.length; start += 4 * 1024 * 1024)
          md5
              .convert(
                Uint8List.sublistView(
                  bytes,
                  start,
                  (start + 4 * 1024 * 1024).clamp(0, bytes.length),
                ),
              )
              .toString(),
      ],
    );
    final prepared = await _api(
      generation,
      'precreate',
      body: {
        'path': path,
        'size': bytes.length,
        'isdir': 0,
        'autoinit': 1,
        'rtype': 0,
        'block_list': jsonEncode(hashes),
      },
    );
    final uploadId = cloudText(prepared, 'uploadid');
    final requested = prepared['block_list'];
    if (requested is! List ||
        requested.length > hashes.length ||
        requested.toSet().length != requested.length ||
        requested.any((i) => i is! int || i < 0 || i >= hashes.length)) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    _active(generation);
    final token = await auth.token();
    _active(generation);
    final located = _check(
      await http.json(
        Uri.https('d.pcs.baidu.com', '/rest/2.0/pcs/file', {
          'method': 'locateupload',
          'appid': '250528',
          'access_token': token,
          'path': path,
          'uploadid': uploadId,
          'upload_version': '2.0',
        }),
        headers: const {'User-Agent': 'pan.baidu.com'},
      ),
    );
    _active(generation);
    final servers = cloudRows(located, 'servers');
    final hosts = servers
        .map((s) => Uri.parse(cloudText(s, 'server')))
        .where(
          (u) =>
              u.scheme == 'https' &&
              _baiduHost(u) &&
              u.userInfo.isEmpty &&
              u.port == 443,
        );
    if (hosts.isEmpty) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    for (final part in requested.cast<int>()) {
      final chunk = Uint8List.sublistView(
        bytes,
        part * 4 * 1024 * 1024,
        ((part + 1) * 4 * 1024 * 1024).clamp(0, bytes.length),
      );
      final uploaded = _check(
        await http.json(
          hosts.first.replace(
            path: '/rest/2.0/pcs/superfile2',
            queryParameters: {
              'method': 'upload',
              'access_token': token,
              'type': 'tmpfile',
              'path': path,
              'uploadid': uploadId,
              'partseq': '$part',
            },
          ),
          method: 'POST',
          headers: const {'User-Agent': 'pan.baidu.com'},
          data: FormData.fromMap({
            'file': MultipartFile.fromBytes(chunk, filename: 'chunk'),
          }),
        ),
      );
      _active(generation);
      if (uploaded['md5'] != hashes[part]) {
        throw const AppFailure.localized(MessageKey.backupInvalid);
      }
    }
    final result = await _api(
      generation,
      'create',
      body: {
        'path': path,
        'size': bytes.length,
        'isdir': 0,
        'rtype': 0,
        'uploadid': uploadId,
        'block_list': jsonEncode(hashes),
      },
    );
    if (result['path'] != path || result['size'] != bytes.length) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
  }

  @override
  Future<Uint8List> download(CloudBackupFile backup) async {
    final generation = _generation;
    http.begin();
    if (backup.size > maxBackupBytes) {
      throw const AppFailure.localized(MessageKey.backupTooLarge);
    }
    final path = _path(backup.id);
    final data = await _api(
      generation,
      'filemetas',
      body: {
        'target': jsonEncode([path]),
        'dlink': 1,
      },
    );
    final rows = cloudRows(data, 'info');
    if (rows.length != 1 || rows.single['path'] != path) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    final url = Uri.parse(cloudText(rows.single, 'dlink'));
    if (!_baiduHost(url)) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    _active(generation);
    final token = await auth.token();
    _active(generation);
    return http.bytes(
      url.replace(
        queryParameters: {...url.queryParameters, 'access_token': token},
      ),
      headers: const {'User-Agent': 'pan.baidu.com'},
      allowRedirect: _baiduHost,
    );
  }
}
