import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as paths;
import 'package:url_launcher/url_launcher.dart';

import '../core/app_update.dart';

class PublishedUpdates implements UpdateService {
  const PublishedUpdates();
  static final manifest = Uri.https(
    'phoenixzqy.github.io',
    '/releases/bplayer/latest/manifest.json',
  );
  static final downloads = Uri.https(
    'phoenixzqy.github.io',
    '/apps/releases/',
    {'id': 'bplayer'},
  );

  @override
  bool get portableInstall => Platform.isWindows;

  static List<int> _parts(String value) {
    if (!RegExp(r'^\d{1,9}\.\d{1,9}\.\d{1,9}\+\d{1,9}$').hasMatch(value)) {
      throw const FormatException();
    }
    return value.split(RegExp(r'[.+]')).map(int.parse).toList();
  }

  static AppUpdate? parse(
    String body,
    String installed, {
    required bool windows,
  }) {
    final root = jsonDecode(body) as Map<String, dynamic>;
    if (root['appId'] != 'bplayer' || root['schemaVersion'] != 1) {
      throw const FormatException();
    }
    final release = root['release'] as Map<String, dynamic>;
    final version = release['version'] as String;
    final current = _parts(installed);
    final latest = _parts(version);
    final different = List.generate(
      4,
      (index) => latest[index] - current[index],
    ).firstWhere((delta) => delta != 0, orElse: () => 0);
    if (different <= 0) return null;
    if (!windows) return AppUpdate(version, downloads, 0, '');
    final asset = (release['assets'] as List).singleWhere(
      (item) => item['platform'] == 'windows' && item['architecture'] == 'x64',
    );
    final file = 'BPlayer-$version-windows-x64-selfsigned.zip';
    final url =
        'https://github.com/phoenixzqy/phoenixzqy.github.io/releases/download/bplayer-v$version/$file';
    final size = asset['bytes'] as int;
    final digest = asset['sha256'] as String;
    if (asset['file'] != file ||
        asset['url'] != url ||
        asset['signing'] != 'self-signed' ||
        size <= 0 ||
        size > 150 * 1024 * 1024 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
      throw const FormatException();
    }
    return AppUpdate(version, Uri.parse(url), size, digest);
  }

  static Future<Uint8List> _fetch(Uri uri, int limit) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      var target = uri;
      for (var redirects = 0; redirects <= 2; redirects++) {
        final request = await client.getUrl(target);
        request.followRedirects = false;
        final response = await request.close().timeout(
          const Duration(seconds: 20),
        );
        if (response.isRedirect && uri.host == 'github.com') {
          target = Uri.parse(response.headers.value('location')!);
          if (target.scheme != 'https' ||
              target.host != 'release-assets.githubusercontent.com' ||
              target.userInfo.isNotEmpty ||
              target.hasPort) {
            throw const FormatException();
          }
          continue;
        }
        if (response.statusCode != 200 || response.contentLength > limit) {
          throw const FormatException();
        }
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.timeout(
          const Duration(seconds: 20),
        )) {
          if (bytes.length + chunk.length > limit) {
            throw const FormatException();
          }
          bytes.add(chunk);
        }
        return bytes.takeBytes();
      }
      throw const FormatException();
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<AppUpdate?> check() async {
    final info = await PackageInfo.fromPlatform();
    final installed =
        '${info.version}+${info.buildNumber.isEmpty ? '0' : info.buildNumber}';
    return parse(
      utf8.decode(await _fetch(manifest, 65536)),
      installed,
      windows: portableInstall,
    );
  }

  static void unpack(AppUpdate update, Uint8List bytes, Directory stage) {
    if (bytes.length != update.bytes ||
        sha256.convert(bytes).toString() != update.sha256) {
      throw const FormatException();
    }
    final files = ZipDecoder().decodeBytes(bytes, verify: true);
    var remaining = 512 * 1024 * 1024;
    if (files.length > 5000) throw const FormatException();
    for (final file in files) {
      final parts = file.name.replaceAll('\\', '/').split('/');
      if (file.isSymbolicLink ||
          parts.removeAt(0) != 'signed-windows' ||
          parts.any(
            (part) =>
                part.contains(':') || part.endsWith('.') || part.endsWith(' '),
          )) {
        throw const FormatException();
      }
      if (file.isDirectory) continue;
      remaining -= file.size;
      if (remaining < 0 || parts.isEmpty || parts.contains('')) {
        throw const FormatException();
      }
      final output = File(paths.joinAll([stage.path, ...parts]));
      if (!paths.isWithin(stage.path, output.path) || output.existsSync()) {
        throw const FormatException();
      }
      output.parent.createSync(recursive: true);
      final stream = OutputFileStream(output.path);
      try {
        file.writeContent(stream);
      } finally {
        stream.closeSync();
      }
    }
    for (final name in [
      'bplayer.exe',
      'flutter_windows.dll',
      'data/app.so',
      'data/icudtl.dat',
    ]) {
      if (!File(paths.join(stage.path, name)).existsSync()) {
        throw const FormatException();
      }
    }
  }

  @override
  Future<void> install(AppUpdate update) async {
    if (!portableInstall) {
      if (!await launchUrl(downloads, mode: LaunchMode.externalApplication)) {
        throw const FormatException();
      }
      return;
    }
    final root = Directory(
      paths.join(Platform.environment['LOCALAPPDATA']!, 'BPlayer', 'Releases'),
    );
    await root.create(recursive: true);
    final target = Directory(paths.join(root.path, update.version));
    if (!await target.exists()) {
      final stage = await root.createTemp('pending-');
      try {
        await Isolate.run(
          () async =>
              unpack(update, await _fetch(update.url, update.bytes), stage),
        );
        await stage.rename(target.path);
      } finally {
        if (await stage.exists()) await stage.delete(recursive: true);
      }
    }
    if (!await launchUrl(Uri.directory(target.path, windows: true))) {
      throw const FormatException();
    }
  }
}
