import 'dart:io';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../../core/contracts.dart';
import '../../core/models.dart';
import '../demo/demo_catalog.dart';

class FileAudioPicker implements LocalAudioPicker {
  @override
  Future<List<Track>> pick() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp3', 'm4a', 'wav', 'flac', 'ogg', 'aac', 'opus'],
    );
    return result
        .where((f) => f.path != null)
        .take(500)
        .map(
          (file) => Track(
            id: 'local:${sha256.convert(utf8.encode(file.path!))}',
            title: p.basenameWithoutExtension(file.name),
            kind: SourceKind.local,
            source: file.path!,
            author: 'Local audio · selected by you',
          ),
        )
        .toList();
  }
}

class LocalFirstResolver implements PlaybackResolver {
  LocalFirstResolver(this.repository, this.remote, this.directory);
  final LibraryRepository repository;
  final PlaybackResolver remote;
  final Directory directory;
  @override
  Future<PlaybackSource> resolve(Track track) async {
    final offline = await repository.offlinePath(track.id);
    if (offline != null && await File(offline).exists()) {
      return PlaybackSource(p.normalize(p.absolute(offline)));
    }
    switch (track.kind) {
      case SourceKind.bilibili:
        return remote.resolve(track);
      case SourceKind.local:
        if (!await File(track.source).exists()) {
          throw const AppFailure(
            'This local file has moved or is unavailable. Import it again.',
          );
        }
        return PlaybackSource(p.normalize(p.absolute(track.source)));
      case SourceKind.demo:
        final asset = DemoCatalog.assetFiles[track.source];
        if (asset == null) {
          throw const AppFailure('Unknown demo chapter.');
        }
        final file = File(p.join(directory.path, track.source));
        if (!await file.exists()) {
          await directory.create(recursive: true);
          final bytes = await rootBundle.load(asset);
          await file.writeAsBytes(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
            flush: true,
          );
        }
        return PlaybackSource(p.normalize(p.absolute(file.path)));
    }
  }
}
