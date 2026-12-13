import 'dart:io';
import 'package:path/path.dart' as p;
import '../../core/contracts.dart';
import '../../core/models.dart';
import '../../core/media.dart';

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
