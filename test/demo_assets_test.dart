import 'dart:convert';
import 'dart:typed_data';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'the public demo contains three valid narrated PCM chapters with accurate durations',
    () async {
      final tracks = await DemoCatalog().importSource('demo');
      expect(tracks.length, 3);
      for (final track in tracks) {
        final data = await rootBundle.load(
          DemoCatalog.assetFiles[track.source]!,
        );
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        expect(ascii.decode(bytes.sublist(0, 4)), 'RIFF');
        expect(ascii.decode(bytes.sublist(8, 12)), 'WAVE');
        int? byteRate;
        int? audioBytes;
        for (var offset = 12; offset + 8 <= bytes.length;) {
          final chunk = ascii.decode(bytes.sublist(offset, offset + 4));
          final length = data.getUint32(offset + 4, Endian.little);
          expect(offset + 8 + length, lessThanOrEqualTo(bytes.length));
          if (chunk == 'fmt ') {
            expect(data.getUint16(offset + 8, Endian.little), 1);
            expect(data.getUint16(offset + 10, Endian.little), 1);
            expect(data.getUint32(offset + 12, Endian.little), 22050);
            byteRate = data.getUint32(offset + 16, Endian.little);
          }
          if (chunk == 'data') audioBytes = length;
          offset += 8 + length + (length % 2);
        }
        expect(byteRate, isNotNull);
        expect(audioBytes, greaterThan(1000000));
        expect(
          track.duration.inMilliseconds,
          closeTo(audioBytes! * 1000 / byteRate!, 1),
        );
      }
    },
  );
}
