import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import '../../core/models.dart';

Future<String> verifyAudioFile(
  File file,
  int bytes,
  String? digest,
  String extension,
) {
  final path = file.path;
  return Isolate.run(() => _verifyAudioFile(path, bytes, digest, extension));
}

Future<String> _verifyAudioFile(
  String path,
  int bytes,
  String? digest,
  String extension,
) async {
  final file = File(path);
  if (await file.length() != bytes) {
    throw const AppFailure.localized(MessageKey.integrityFailed);
  }
  final computed = (await sha256.bind(file.openRead()).first).toString();
  if (digest != null && computed != digest) {
    throw const AppFailure.localized(MessageKey.integrityFailed);
  }
  final header = await file
      .openRead(0, bytes.clamp(0, 64))
      .fold<List<int>>([], (a, b) => a..addAll(b));
  bool signature(int at, String value) =>
      header.length >= at + value.length &&
      ascii.decode(header.sublist(at, at + value.length), allowInvalid: true) ==
          value;
  final valid = switch (extension) {
    '.wav' => signature(0, 'RIFF') && signature(8, 'WAVE'),
    '.flac' => signature(0, 'fLaC'),
    '.ogg' || '.opus' => signature(0, 'OggS'),
    '.m4a' => signature(4, 'ftyp'),
    '.mp3' =>
      signature(0, 'ID3') ||
          (header.length >= 2 &&
              header[0] == 0xff &&
              (header[1] & 0xe0) == 0xe0),
    '.aac' =>
      header.length >= 2 && header[0] == 0xff && (header[1] & 0xf6) == 0xf0,
    _ => false,
  };
  if (!valid) {
    throw const AppFailure.localized(MessageKey.containerMismatch);
  }
  if (extension == '.m4a') await _verifyMp4Audio(file, bytes);
  return computed;
}

Future<void> _verifyMp4Audio(File file, int length) async {
  final input = await file.open();
  var offset = 0;
  var boxes = 0;
  var hasFtyp = false;
  var hasAudio = false;
  var hasData = false;
  try {
    while (offset < length) {
      if (++boxes > 4096 || length - offset < 8) _invalidMp4();
      await input.setPosition(offset);
      final header = await input.read(16);
      if (header.length < 8) _invalidMp4();
      final data = ByteData.sublistView(header);
      var size = data.getUint32(0);
      var prefix = 8;
      if (size == 1) {
        if (header.length < 16) _invalidMp4();
        size = data.getUint64(8);
        prefix = 16;
      } else if (size == 0) {
        size = length - offset;
      }
      if (size < prefix || size > length - offset) _invalidMp4();
      final type = ascii.decode(header.sublist(4, 8), allowInvalid: true);
      if (type == 'ftyp') {
        if (offset != 0 || size < 16 || size > 1024) _invalidMp4();
        hasFtyp = true;
      } else if (type == 'moov') {
        if (size > 2 * 1024 * 1024 || hasAudio) _invalidMp4();
        await input.setPosition(offset + prefix);
        final metadata = await input.read(size - prefix);
        if (metadata.length != size - prefix) _invalidMp4();
        hasAudio = _audioMetadata(metadata);
      } else if (type == 'mdat') {
        hasData = hasData || size > prefix;
      } else if (type == 'pssh') {
        _invalidMp4();
      }
      offset += size;
    }
  } finally {
    await input.close();
  }
  if (!hasFtyp || !hasAudio || !hasData) _invalidMp4();
}

Never _invalidMp4() =>
    throw const AppFailure.localized(MessageKey.containerMismatch);

bool _audioMetadata(Uint8List metadata) {
  var handlers = 0;
  var entries = 0;
  var boxCount = 0;
  void scan(int start, int end, int depth) {
    if (depth > 8) _invalidMp4();
    var at = start;
    while (at < end) {
      if (++boxCount > 4096 || end - at < 8) _invalidMp4();
      final data = ByteData.sublistView(metadata, at, end);
      final size = data.getUint32(0);
      if (size < 8 || size > end - at) _invalidMp4();
      final type = ascii.decode(
        metadata.sublist(at + 4, at + 8),
        allowInvalid: true,
      );
      final payload = at + 8;
      if ({'sinf', 'pssh', 'encv', 'enca', 'schm', 'tenc'}.contains(type)) {
        _invalidMp4();
      }
      if ({'trak', 'mdia', 'minf', 'stbl', 'mvex'}.contains(type)) {
        scan(payload, at + size, depth + 1);
      } else if (type == 'hdlr') {
        if (size < 20 ||
            ascii.decode(
                  metadata.sublist(payload + 8, payload + 12),
                  allowInvalid: true,
                ) !=
                'soun') {
          _invalidMp4();
        }
        handlers++;
      } else if (type == 'stsd') {
        if (size < 24 || data.getUint32(12) != 1) _invalidMp4();
        scan(payload + 8, at + size, depth + 1);
      } else if (type == 'mp4a') {
        if (size < 36) _invalidMp4();
        entries++;
        scan(payload + 28, at + size, depth + 1);
      }
      at += size;
    }
  }

  scan(0, metadata.length, 0);
  return handlers == 1 && entries == 1;
}
