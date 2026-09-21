import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'original split fixture has matched 24-second nonempty video and audio',
    () async {
      final video = await File(
        'assets/video/original-colour.y4m',
      ).readAsBytes();
      const header = 'YUV4MPEG2 W96 H54 F6:1 Ip A1:1 C420jpeg\n';
      expect(ascii.decode(video.sublist(0, header.length)), header);
      const frameLength = 6 + 96 * 54 * 3 ~/ 2;
      expect(video.length, header.length + 24 * 6 * frameLength);
      for (var frame = 0; frame < 24 * 6; frame++) {
        final offset = header.length + frame * frameLength;
        expect(ascii.decode(video.sublist(offset, offset + 6)), 'FRAME\n');
      }
      final audio = await File('assets/video/original-tone.wav').readAsBytes();
      final data = ByteData.sublistView(audio);
      expect(ascii.decode(audio.sublist(0, 4)), 'RIFF');
      expect(data.getUint32(24, Endian.little), 16000);
      expect(data.getUint16(22, Endian.little), 1);
      expect(audio.length, 44 + 24 * 16000 * 2);
      expect(audio.skip(44).any((value) => value != 0), isTrue);
      for (final filename in ['original-colour.mp4', 'original-tone.m4a']) {
        final encoded = await File('assets/video/$filename').readAsBytes();
        final boxes = <String>[];
        final view = ByteData.sublistView(encoded);
        var offset = 0;
        while (offset < encoded.length) {
          final size = view.getUint32(offset, Endian.big);
          expect(size, greaterThanOrEqualTo(8));
          expect(offset + size, lessThanOrEqualTo(encoded.length));
          boxes.add(ascii.decode(encoded.sublist(offset + 4, offset + 8)));
          offset += size;
        }
        expect(boxes.first, 'ftyp');
        expect(boxes, containsAll(['moov', 'moof', 'mdat']));
      }
    },
  );
}
