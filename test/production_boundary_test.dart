import 'dart:io';

import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/infrastructure/storage/local_audio.dart';
import 'package:bplayer/core/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('production import graph excludes demo and test implementations', () {
    final pending = <String>['lib/main.dart'];
    final seen = <String>{};
    final imports = RegExp(
      r'''^(?:import|export)\s+['"]([^'"]+)['"]''',
      multiLine: true,
    );
    while (pending.isNotEmpty) {
      final file = p.normalize(pending.removeLast());
      if (!seen.add(file)) continue;
      expect(file, isNot(contains('infrastructure${p.separator}demo')));
      expect(file, startsWith('lib${p.separator}'));
      for (final match in imports.allMatches(File(file).readAsStringSync())) {
        final uri = match[1]!;
        if (uri.startsWith('package:bplayer/')) {
          pending.add(p.join('lib', uri.substring('package:bplayer/'.length)));
        } else if (!uri.contains(':')) {
          pending.add(p.join(p.dirname(file), uri));
        }
      }
    }
  });

  test(
    'asset manifest bundles originals only for the explicit demo flavor',
    () async {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      expect(
        manifest.listAssets().where(
          (path) => path.startsWith('assets/branding/'),
        ),
        unorderedEquals([
          'assets/branding/undertow-symbol-light.png',
          'assets/branding/undertow-symbol-dark.png',
          'assets/branding/undertow-lockup-light.png',
          'assets/branding/undertow-lockup-dark.png',
        ]),
      );
      final demos = manifest.listAssets().where(
        (path) =>
            path.startsWith('assets/demo/') ||
            path.startsWith('assets/audio/') ||
            path.startsWith('assets/video/'),
      );
      expect(demos.isNotEmpty, appFlavor == 'demo');
    },
  );

  test(
    'production composition cannot import or resolve bundled demos',
    () async {
      final repository = MemoryLibrary();
      final library = LibraryController(repository, FakePicker());
      final resolver = LocalFirstResolver(repository, FakeResolver());
      expect(library.canUseDemo, isFalse);
      await expectLater(library.openDemo(), throwsA(isA<AppFailure>()));
      await expectLater(
        resolver.resolve(
          const Track(
            id: 'legacy-demo',
            title: 'Legacy demo',
            kind: SourceKind.demo,
            source: 'demo-chapter-1.wav',
          ),
        ),
        throwsA(isA<AppFailure>()),
      );
      library.dispose();
    },
  );
}
