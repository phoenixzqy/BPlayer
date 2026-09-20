import 'dart:io';

import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/infrastructure/storage/local_audio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/fakes.dart';

void main() {
  test(
    'relative local files resolve to normalized absolute native paths',
    () async {
      final directory = await Directory.systemTemp.createTemp('bplayer-paths-');
      try {
        final file = File(p.join(directory.path, 'a file.wav'));
        await file.writeAsBytes([1, 2, 3]);
        final relative = p.relative(file.path, from: Directory.current.path);
        final resolver = LocalFirstResolver(
          MemoryLibrary(),
          FakeResolver(),
          directory,
        );
        final source = await resolver.resolve(
          Track(
            id: 'relative',
            title: 'Relative file',
            kind: SourceKind.local,
            source: relative,
          ),
        );
        expect(p.isAbsolute(source.uri), isTrue);
        expect(source.uri, p.normalize(file.absolute.path));
        expect(await File(source.uri).exists(), isTrue);
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'missing audio endpoint is not disguised as a media decoding error',
    () async {
      final engine = FakeEngine();
      final player = PlayerController(engine, FakeResolver(), MemoryLibrary());
      try {
        engine.errorController.add(
          'Could not open/initialize audio device -> no sound.',
        );
        await Future<void>.delayed(Duration.zero);
        expect(player.error, contains('No audio output device'));
        expect(player.error, contains('remote desktop'));
      } finally {
        await player.shutdown();
        player.dispose();
      }
    },
  );
}
