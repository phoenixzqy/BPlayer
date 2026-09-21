import 'dart:io';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import '../../core/contracts.dart';
import '../../core/models.dart';
import '../../core/media.dart';

class FileAudioPicker implements LocalAudioPicker {
  @override
  Future<List<Track>> pick() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: [
        'mp3',
        'm4a',
        'wav',
        'flac',
        'ogg',
        'aac',
        'opus',
        'mp4',
        'mkv',
        'webm',
        'mov',
        'avi',
        'm4v',
      ],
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
          ),
        )
        .toList();
  }
}

class LocalFirstResolver implements PlaybackResolver, ModePlaybackResolver {
  LocalFirstResolver(this.repository, this.remote, {this.demo});
  final LibraryRepository repository;
  final PlaybackResolver remote;
  final PlaybackResolver? demo;
  @override
  Future<PlaybackSource> resolve(Track track) =>
      resolveForMode(track, MediaMode.audio);

  @override
  Future<PlaybackSource> resolveForMode(Track track, MediaMode mode) async {
    // Saved Bilibili downloads are audio-only; video needs a fresh source.
    final offline = mode == MediaMode.video && track.kind == SourceKind.bilibili
        ? null
        : await repository.offlinePath(track.id);
    if (offline != null && await File(offline).exists()) {
      return PlaybackSource(p.normalize(p.absolute(offline)));
    }
    switch (track.kind) {
      case SourceKind.bilibili:
        final provider = remote;
        if (provider is ModePlaybackResolver) {
          return provider.resolveForMode(track, mode);
        }
        if (mode == MediaMode.video) {
          throw const AppFailure.localized(MessageKey.videoUnavailable);
        }
        return remote.resolve(track);
      case SourceKind.local:
        if (!await File(track.source).exists()) {
          throw const AppFailure.localized(MessageKey.localFileMissing);
        }
        return PlaybackSource(p.normalize(p.absolute(track.source)));
      case SourceKind.demo:
        final resolver = demo;
        if (resolver == null) {
          throw const AppFailure.localized(MessageKey.unknownDemo);
        }
        if (resolver is ModePlaybackResolver) {
          return resolver.resolveForMode(track, mode);
        }
        if (mode == MediaMode.video) {
          throw const AppFailure.localized(MessageKey.videoUnavailable);
        }
        return resolver.resolve(track);
    }
  }
}
