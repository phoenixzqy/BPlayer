import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import '../../core/backup.dart';
import '../../core/models.dart';
import 'browser_oauth.dart';
import 'cloud_auth.dart';
import 'cloud_transport.dart';

Future<Uint8List> _multipartBackup(
  Uint8List bytes,
  String boundary,
  String name,
  String parent,
) => Isolate.run(() {
  final body = BytesBuilder(copy: false)
    ..add(
      utf8.encode(
        '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n'
        '${jsonEncode({
          'name': name,
          'parents': [parent],
        })}\r\n'
        '--$boundary\r\nContent-Type: application/octet-stream\r\n\r\n',
      ),
    )
    ..add(bytes)
    ..add(utf8.encode('\r\n--$boundary--\r\n'));
  return body.takeBytes();
});

class DriveBackupProvider implements CloudBackupProvider {
  DriveBackupProvider(this.drive, this.auth, this.http)
    : assert(drive != CloudDrive.baidu);
  @override
  final CloudDrive drive;
  final CloudAuth auth;
  final CloudTransport http;
  bool get _google => drive == CloudDrive.google;
  @override
  bool get configured => auth.configured;
  @override
  Future<bool> isConnected() => auth.isConnected();
  @override
  Future<void> connect() => auth.connect();
  @override
  Future<void> disconnect() => auth.disconnect();
  @override
  void cancel() {
    http.cancel();
    auth.cancel();
  }

  @override
  void dispose() {
    auth.cancel();
    http.dispose();
  }

  Future<Map<String, String>> _headers() async {
    http.begin();
    return {'Authorization': 'Bearer ${await auth.token()}'};
  }

  Future<T> _read<T>(Future<T> Function(Map<String, String>) request) async {
    final headers = await _headers();
    try {
      return await request(headers);
    } on AppFailure catch (error) {
      if (error.presentation.key != MessageKey.cloudSessionExpired) rethrow;
      final token = await auth.token(forceRefresh: true);
      return request({'Authorization': 'Bearer $token'});
    }
  }

  Uri _uri(String path, [Map<String, String>? query]) => Uri.https(
    _google ? 'www.googleapis.com' : 'graph.microsoft.com',
    '${_google ? '/drive/v3' : '/v1.0/me/drive'}$path',
    query,
  );

  String _id(String id) {
    if (!RegExp(r'^[a-zA-Z0-9_!-]+$').hasMatch(id)) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    return id;
  }

  String _item(String id) => id == 'root' ? '/root' : '/items/${_id(id)}';

  @override
  Future<CloudFolder> root() async => const CloudFolder('root', '');

  @override
  Future<CloudListing> list(CloudFolder folder, {String? page}) async {
    final id = _id(folder.id);
    final uri = _google
        ? _uri('/files', {
            'q': "'$id' in parents and trashed = false",
            'fields': 'nextPageToken,files(id,name,mimeType,size)',
            'pageSize': '100',
            'orderBy': 'folder,name',
            'pageToken': ?page,
          })
        : page == null
        ? _uri('${_item(id)}/children', {
            r'$top': '100',
            r'$select': 'id,name,folder,size',
          })
        : Uri.parse(page);
    if (!_google &&
        (uri.scheme != 'https' ||
            uri.host != 'graph.microsoft.com' ||
            uri.userInfo.isNotEmpty ||
            uri.port != 443 ||
            uri.path != '/v1.0/me/drive${_item(id)}/children')) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    final data = await _read((headers) => http.json(uri, headers: headers));
    final rows = cloudRows(data, _google ? 'files' : 'value');
    final folders = <CloudFolder>[];
    final backups = <CloudBackupFile>[];
    for (final row in rows) {
      final name = cloudText(row, 'name');
      final id = _id(cloudText(row, 'id'));
      final folder = _google
          ? row['mimeType'] == 'application/vnd.google-apps.folder'
          : row['folder'] is Map;
      if (folder) {
        folders.add(CloudFolder(id, name));
      } else if (name.endsWith(backupExtension)) {
        final size = int.tryParse('${row['size']}');
        if (size == null || size < 0) {
          throw const AppFailure.localized(MessageKey.cloudProtocol);
        }
        backups.add(CloudBackupFile(id, name, size));
      }
    }
    final next = data[_google ? 'nextPageToken' : '@odata.nextLink'];
    if (next != null && next is! String) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    return CloudListing(
      folders: folders,
      backups: backups,
      nextPage: next as String?,
    );
  }

  @override
  Future<CloudFolder> createFolder(CloudFolder parent, String name) async {
    name = folderName(name);
    final row = await http.json(
      _uri(_google ? '/files' : '${_item(parent.id)}/children'),
      method: 'POST',
      headers: await _headers(),
      data: {
        'name': name,
        if (_google) ...{
          'mimeType': 'application/vnd.google-apps.folder',
          'parents': [_id(parent.id)],
        } else ...{
          'folder': <String, Object?>{},
          '@microsoft.graph.conflictBehavior': 'fail',
        },
      },
    );
    return CloudFolder(cloudText(row, 'id'), cloudText(row, 'name'));
  }

  @override
  Future<void> upload(CloudFolder folder, BackupArtifact backup) async {
    if (backup.bytes.length > maxBackupBytes) {
      throw const AppFailure.localized(MessageKey.backupTooLarge);
    }
    final headers = await _headers();
    final id = _id(folder.id);
    final name = folderName(backup.name);
    final Map<String, dynamic> result;
    if (_google) {
      final boundary = 'bplayer_${oauthRandom()}';
      final body = await _multipartBackup(backup.bytes, boundary, name, id);
      result = await http.json(
        Uri.https('www.googleapis.com', '/upload/drive/v3/files', {
          'uploadType': 'multipart',
        }),
        method: 'POST',
        headers: headers,
        data: body,
        contentType: 'multipart/related; boundary=$boundary',
      );
    } else {
      result = await http.json(
        _uri('${_item(id)}:/$name:/content', {
          '@microsoft.graph.conflictBehavior': 'fail',
        }),
        method: 'PUT',
        headers: headers,
        data: backup.bytes,
        contentType: 'application/octet-stream',
      );
    }
    cloudText(result, 'id');
  }

  static bool microsoftDownloadHost(Uri uri) => [
    '1drv.com',
    'storage.live.com',
    'sharepoint.com',
  ].any((domain) => uri.host == domain || uri.host.endsWith('.$domain'));

  @override
  Future<Uint8List> download(CloudBackupFile backup) async {
    if (backup.size > maxBackupBytes) {
      throw const AppFailure.localized(MessageKey.backupTooLarge);
    }
    final id = _id(backup.id);
    if (_google) {
      return _read(
        (headers) =>
            http.bytes(_uri('/files/$id', {'alt': 'media'}), headers: headers),
      );
    }
    final metadata = await _read(
      (headers) => http.json(
        _uri('/items/$id', {
          r'$select': 'id,size,@microsoft.graph.downloadUrl',
        }),
        headers: headers,
      ),
    );
    final url = Uri.parse(cloudText(metadata, '@microsoft.graph.downloadUrl'));
    if (!microsoftDownloadHost(url)) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    return http.bytes(url, allowRedirect: microsoftDownloadHost);
  }
}
