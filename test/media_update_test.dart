import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:bplayer/core/app_update.dart';
import 'package:bplayer/core/preferences.dart';
import 'package:bplayer/features/settings/update_button.dart';
import 'package:bplayer/infrastructure/app_updates.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:bplayer/shared/widgets/media_tiles.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Updates implements UpdateService {
  @override
  bool get portableInstall => true;
  int installs = 0;
  @override
  Future<AppUpdate?> check() async =>
      AppUpdate('1.2.3+4', PublishedUpdates.downloads, 0, '');
  @override
  Future<void> install(AppUpdate update) async {
    installs++;
  }
}

void main() {
  testWidgets('gallery matches heights and bottom-aligns actions in each row', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: MediaLayoutScope(
            layout: MediaLayout.gallery,
            child: CustomScrollView(
              slivers: [
                MediaRows(
                  count: 3,
                  itemBuilder: (context, index) => MediaTile(
                    title: index == 0
                        ? 'Liked'
                        : 'A very long title that wraps to another line',
                    subtitle: Text(index == 1 ? 'One\nTwo\nThree' : 'Short'),
                    actions: [
                      IconButton(
                        onPressed: () {},
                        icon: const Icon(Icons.headphones),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tiles = find.byType(MediaTile);
    final buttons = find.byIcon(Icons.headphones);
    expect(tiles, findsNWidgets(3));
    for (var index = 0; index < 3; index++) {
      expect(tester.getSize(tiles.at(index)), tester.getSize(tiles.first));
      expect(
        tester.getCenter(buttons.at(index)).dy,
        tester.getCenter(buttons.first).dy,
      );
      expect(
        tester.getRect(tiles.at(index)).right -
            tester.getCenter(buttons.at(index)).dx,
        lessThan(32),
      );
    }
  });
  testWidgets(
    'installation needs confirmation and cancellation does not install',
    (tester) async {
      final service = _Updates();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: UpdateButton(service: service)),
        ),
      );
      await tester.pumpAndSettle();
      for (final action in ['Cancel', 'Download and install']) {
        await tester.tap(find.text('Check for updates'));
        await tester.pumpAndSettle();
        expect(service.installs, 0);
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
      }
      expect(service.installs, 1);
      expect(find.textContaining('Installed.'), findsOneWidget);
    },
  );
  test('version and build number comparisons and package identity', () {
    const version = '0.7.17+24';
    const file = 'BPlayer-$version-windows-x64-selfsigned.zip';
    final asset = {
      'file': file,
      'platform': 'windows',
      'architecture': 'x64',
      'signing': 'self-signed',
      'bytes': 100,
      'sha256': 'a' * 64,
      'url':
          'https://github.com/phoenixzqy/phoenixzqy.github.io/releases/download/bplayer-v$version/$file',
    };
    AppUpdate? check(String installed) => PublishedUpdates.parse(
      jsonEncode({
        'schemaVersion': 1,
        'appId': 'bplayer',
        'release': {
          'version': version,
          'assets': [asset],
        },
      }),
      installed,
      windows: true,
    );
    expect(check('0.7.9+22')?.version, version);
    expect(check('0.7.17+23')?.version, version);
    expect(check(version), isNull);
    expect(check('0.8.0+1'), isNull);
    asset['url'] = 'https://example.com/$file';
    expect(() => check('0.7.4+11'), throwsFormatException);
  });
  test('portable package requires checksum and complete runner files', () {
    final archive = Archive();
    for (final name in [
      'bplayer.exe',
      'flutter_windows.dll',
      'data/app.so',
      'data/icudtl.dat',
    ]) {
      archive.addFile(ArchiveFile.string('signed-windows/$name', 'fixture'));
    }
    final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
    final folder = Directory.systemTemp.createTempSync('bplayer-package-');
    addTearDown(() => folder.deleteSync(recursive: true));
    void extract(String hash) => PublishedUpdates.unpack(
      AppUpdate('1.0.0+1', PublishedUpdates.downloads, bytes.length, hash),
      bytes,
      folder,
    );
    expect(() => extract('invalid'), throwsFormatException);
    expect(folder.listSync(), isEmpty);
    extract(sha256.convert(bytes).toString());
    expect(File('${folder.path}/bplayer.exe').readAsStringSync(), 'fixture');
  });
}
