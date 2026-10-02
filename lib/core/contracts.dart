import 'models.dart';

abstract interface class Catalog {
  Future<SearchPage> search(String query, {int page = 1});
  Future<List<Track>> importSource(String source);
}

abstract interface class PlaybackResolver {
  Future<PlaybackSource> resolve(Track track);
}

abstract interface class LibraryRepository {
  Future<List<Album>> loadAlbums();
  Future<void> saveAlbum(Album album);
  Future<void> deleteAlbum(String id);
  Future<Duration> loadPosition(String trackId);
  Future<void> savePosition(String trackId, Duration position);
  Future<void> saveLastTrack(String trackId);
  Future<String?> loadLastTrack();
  Future<void> addBookmark(Bookmark bookmark);
  Future<List<Bookmark>> bookmarks(String trackId);
  Future<void> deleteBookmark(Bookmark bookmark);
  Future<String?> offlinePath(String trackId);
  Future<void> setOfflinePath(String trackId, String? path);
  Future<Map<String, String>> offlineFiles();
  Future<void> close();
}

abstract interface class AudioEngine {
  Stream<Duration> get positions;
  Stream<Duration> get durations;
  Stream<bool> get playing;
  Stream<bool> get completed;
  Stream<bool> get buffering;
  Stream<String> get errors;

  /// Completes once the initial position is loaded, not when the load command
  /// is queued. This does not require downloading the remaining media.
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  });
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setRate(double rate);
  Future<void> dispose();
}

abstract interface class LocalAudioPicker {
  Future<List<Track>> pick();
}
