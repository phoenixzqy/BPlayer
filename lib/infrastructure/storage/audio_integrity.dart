import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import '../../core/models.dart';

Future<void> verifyAudioFile(
  File file,
  int bytes,
  String digest,
  String extension,
) async {
  if (await file.length() != bytes ||
      (await sha256.bind(file.openRead()).first).toString() != digest) {
    throw const AppFailure(
      'Downloaded audio failed its size or SHA-256 integrity check.',
    );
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
    throw const AppFailure(
      'Downloaded bytes do not match the authorized audio container.',
    );
  }
}
