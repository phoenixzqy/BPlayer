import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Original AAC audio in a virtual, globally indexed fragmented MP4. Only the
/// 5 KiB seed and 43 KiB index are retained; arbitrary ranges are generated
/// without materializing or downloading the 61-minute media.
class FragmentedTestAudio {
  FragmentedTestAudio() {
    final seed = gzip.decode(base64Decode(_seed));
    _fragment = Uint8List.fromList(seed.sublist(708));
    final index = ByteData(32 + _segments * 12)
      ..setUint32(0, 32 + _segments * 12)
      ..setUint32(4, 0x73696478) // sidx
      ..setUint32(12, 1)
      ..setUint32(16, _sampleRate)
      ..setUint16(30, _segments);
    for (var i = 0; i < _segments; i++) {
      index
        ..setUint32(32 + i * 12, _fragment.length)
        ..setUint32(36 + i * 12, _samplesPerSegment)
        ..setUint32(40 + i * 12, 0x90000000);
    }
    _header = Uint8List.fromList([
      ...seed.take(708),
      ...index.buffer.asUint8List(),
    ]);
  }

  static const _segments = 3600;
  static const _sampleRate = 16000;
  static const _samplesPerSegment = 16384;
  late final Uint8List _header;
  late final Uint8List _fragment;
  int get length => _header.length + _segments * _fragment.length;

  int byteOffset(Duration position) =>
      _header.length +
      (position.inMilliseconds * _sampleRate ~/ (1000 * _samplesPerSegment)) *
          _fragment.length;

  Uint8List read(int offset, int count) {
    RangeError.checkValidRange(offset, offset + count, length);
    final result = Uint8List(count);
    var written = 0;
    while (written < count) {
      final absolute = offset + written;
      if (absolute < _header.length) {
        final size = min(count - written, _header.length - absolute);
        result.setRange(written, written + size, _header, absolute);
        written += size;
      } else {
        final relative = absolute - _header.length;
        final sequence = relative ~/ _fragment.length;
        final within = relative % _fragment.length;
        final fragment = Uint8List.fromList(_fragment);
        ByteData.sublistView(fragment)
          ..setUint32(20, sequence + 1) // mfhd sequence_number
          ..setUint64(72, sequence * _samplesPerSegment); // tfdt decode time
        final size = min(count - written, fragment.length - within);
        result.setRange(written, written + size, fragment, within);
        written += size;
      }
    }
    return result;
  }
}

// Generated locally with FFmpeg 8.0.1 (no external media):
// -f lavfi -i sine=frequency=500:sample_rate=16000:duration=2 -ac 1
// -c:a aac -b:a 32k -frames:a 16 -movflags +empty_moov+default_base_moof
// -frag_duration 1024000 original.m4a
// Retain ftyp/moov and the first moof/mdat (5084 bytes), then gzip/base64.
// Seed SHA-256: 3cea66f4f5d987c7a525eb0dd982d078db119894fff03203b20beb9566db3810
const _seed =
    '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';
