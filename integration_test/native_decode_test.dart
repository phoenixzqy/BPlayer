import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bplayer/infrastructure/playback/media_kit_engine.dart';
import 'package:bplayer/core/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('real native decoder writes non-silent PCM without speakers', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final directory = await Directory.systemTemp.createTemp('bplayer-decode-');
    final engine = MediaKitEngine();
    final errors = <String>[];
    final subscription = engine.errors.listen(errors.add);
    final output = File(p.join(directory.path, 'decoded.wav'));
    var disposed = false;
    try {
      final bytes = await rootBundle.load('assets/demo/demo-chapter-1.wav');
      final input = File(p.join(directory.path, 'source.wav'));
      await input.writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      final native = engine.player.platform;
      expect(native, isA<NativePlayer>());
      if (native is! NativePlayer) {
        throw StateError('A native libmpv backend is required.');
      }
      await native.setProperty('ao', 'pcm');
      await native.setProperty('ao-pcm-file', output.path);
      await native.setProperty('ao-pcm-waveheader', 'yes');
      await native.setProperty('audio-format', 's16');
      await engine.open(PlaybackSource(input.path));
      expect(await native.getProperty('options/cache'), 'yes');
      expect(await native.getProperty('options/cache-on-disk'), 'no');
      expect(
        num.parse(await native.getProperty('options/demuxer-max-bytes')),
        33554432,
      );
      expect(
        num.parse(await native.getProperty('options/demuxer-max-back-bytes')),
        4194304,
      );
      expect(num.parse(await native.getProperty('options/cache-secs')), 300);
      expect(engine.videoController.value, isNull);
      final completed = engine.completed.firstWhere((value) => value);
      await engine.play();
      await completed.timeout(const Duration(seconds: 90));
      expect(errors, isEmpty);
      await engine.dispose();
      disposed = true;
      final decoded = await output.readAsBytes();
      expect(ascii.decode(decoded.sublist(0, 4)), 'RIFF');
      expect(ascii.decode(decoded.sublist(8, 12)), 'WAVE');
      final data = ByteData.sublistView(decoded);
      var offset = 12;
      var nonSilent = false;
      var sampleBytes = 0;
      while (offset + 8 <= decoded.length) {
        final chunk = ascii.decode(decoded.sublist(offset, offset + 4));
        final length = data.getUint32(offset + 4, Endian.little);
        final end = offset + 8 + length;
        expect(end, lessThanOrEqualTo(decoded.length));
        if (chunk == 'data') {
          sampleBytes = length;
          nonSilent = decoded.sublist(offset + 8, end).any((byte) => byte != 0);
          break;
        }
        offset = end + (length.isOdd ? 1 : 0);
      }
      expect(sampleBytes, greaterThan(1000000));
      expect(
        nonSilent,
        isTrue,
        reason: 'A silent/null sink is not decode proof.',
      );
    } finally {
      await subscription.cancel();
      if (!disposed) await engine.dispose();
      await directory.delete(recursive: true);
    }
  });
}
